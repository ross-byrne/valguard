//// Experimental: parse and validate untrusted input in one pass.
////
//// A `Parser(t)` turns raw input (JSON as `Dynamic`, or form values) into a
//// typed value, or into every field error it found. Small parsers are piped
//// together, and `field` combines them into records:
////
//// ```gleam
//// import valguard/experimental as v
//// import valguard/experimental/validate as is
////
//// fn signup_parser() -> v.Parser(Signup) {
////   use email <- v.field(
////     "email",
////     v.string()
////       |> v.trim
////       |> v.check(is.email_is_valid("Email is not valid"))
////       |> v.required("Email is required"),
////   )
////   use age <- v.field(
////     "age",
////     v.int("Age must be a whole number") |> v.optional,
////   )
////   v.success(Signup(email:, age:))
//// }
////
//// v.parse_form(signup_parser(), form.values, [])
//// ```
////
//// Each field reports its first error only, but every field is reported.
//// Errors inside nested objects and lists have dotted keys, such as
//// `address.city` or `tags.1`.
////
//// Parsers that only fail on input a form cannot produce (`string`,
//// `checkbox`, `list`, objects) have a fixed error message. The others take
//// the message to show to the user.
////
//// This module is experimental: the API may change before it is promoted into
//// the main `valguard` module.

import gleam/dict.{type Dict}
import gleam/dynamic.{type Dynamic}
import gleam/dynamic/decode.{type Decoder}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import valguard.{type ValidationError, ValidationError}

/// Turns raw input into a `t`, or into a list of errors.
pub opaque type Parser(t) {
  Parser(
    // Stands in for a value that could not be parsed, so that the remaining
    // fields can still be checked. Never returned to the caller of `parse`.
    placeholder: fn() -> t,
    // Whether the input counts as "not filled in" for `required`/`optional`.
    is_absent: fn(Input) -> Bool,
    // The value must only be trusted when the error list is empty.
    run: fn(Input) -> #(t, List(FieldError)),
  )
}

/// A check on a single value. Returns `Ok(Nil)` if the value passes, or
/// `Error(message)` with the message to report for the field.
pub type Predicate(t) =
  fn(t) -> Result(Nil, String)

/// A check on the whole parsed value, for rules that involve several fields.
/// Built with `validate`.
pub type Validation(t) =
  fn(t) -> Result(Nil, ValidationError)

type Input {
  Absent
  Value(Dynamic)
  Form(Dict(String, List(String)))
  /// Every value submitted under one form key. Never empty.
  FormValues(first: String, rest: List(String))
}

type FieldError {
  FieldError(path: List(String), message: String)
}

// ================== Entry points ===================

/// Parse `Dynamic` input, such as a decoded JSON body.
///
/// `validations` run only once every field has passed. Pass `[]` if there are
/// none.
pub fn parse(
  parser parser: Parser(t),
  data data: Dynamic,
  validations validations: List(Validation(t)),
) -> Result(t, List(ValidationError)) {
  run(parser, Value(data), validations)
}

/// Parse form key/value pairs, such as Wisp's `FormData.values`.
///
/// When a key is repeated, `list` receives all of its values and every other
/// parser receives the last one. Blank values are ignored if the same key also
/// has a non-blank value.
///
/// `validations` run only once every field has passed. Pass `[]` if there are
/// none.
pub fn parse_form(
  parser parser: Parser(t),
  values values: List(#(String, String)),
  validations validations: List(Validation(t)),
) -> Result(t, List(ValidationError)) {
  let form =
    values
    |> list.group(by: fn(pair) { pair.0 })
    |> dict.map_values(fn(_, pairs) {
      // `list.group` returns each group in reverse order
      list.reverse(pairs) |> list.map(fn(pair) { pair.1 })
    })
  run(parser, Form(form), validations)
}

/// Build a check on the whole parsed value. Its error is reported under
/// `field_name`.
///
/// ```gleam
/// v.parse(parser, data, [
///   v.validate("confirm_password", fn(params: Params) {
///     case params.password == params.confirm_password {
///       True -> Ok(Nil)
///       False -> Error("Passwords must match")
///     }
///   }),
/// ])
/// ```
pub fn validate(
  field_name field_name: String,
  check check: fn(t) -> Result(Nil, String),
) -> Validation(t) {
  fn(value) {
    check(value)
    |> result.map_error(ValidationError(key: field_name, value: _))
  }
}

// ================== Objects ===================

/// Parse one field of an object, then continue with the next.
///
/// If the field fails, `next` is still called so that later fields are checked
/// too. It then receives either the value that failed a check or a placeholder
/// such as `""`, so do not branch on the value or compare it with other
/// fields: use `field_then` to branch and `validate` to compare.
pub fn field(
  name: String,
  parser: Parser(a),
  next: fn(a) -> Parser(b),
) -> Parser(b) {
  use input, value, errors <- object_field(name, parser, next)
  let #(final, later_errors) = next(value).run(input)
  #(final, list.append(errors, later_errors))
}

/// Like `field`, but stops at this field if it fails, so later fields are not
/// checked. Use it when what comes next depends on the value:
///
/// ```gleam
/// use kind <- v.field_then("kind", v.string() |> v.required("Pick one"))
/// case kind {
///   "company" -> company_parser()
///   _ -> person_parser()
/// }
/// ```
///
/// On failure `next` is still called with a placeholder to work out the return
/// type, but the parser it returns is not run.
pub fn field_then(
  name: String,
  parser: Parser(a),
  next: fn(a) -> Parser(b),
) -> Parser(b) {
  use input, value, errors <- object_field(name, parser, next)
  case errors {
    [] -> next(value).run(input)
    _ -> #(next(value).placeholder(), errors)
  }
}

/// Finish a parser with its final value.
pub fn success(value: t) -> Parser(t) {
  Parser(placeholder: fn() { value }, is_absent: is_blank, run: fn(_) {
    #(value, [])
  })
}

// ================== Values ===================

/// Parse a string. An empty string is accepted unless `required` is added.
pub fn string() -> Parser(String) {
  from_decoder(decode.string, "", "Must be a string")
}

/// Parse a whole number, from either a number or text such as `"42"`.
/// Whitespace around text is ignored.
pub fn int(message: String) -> Parser(Int) {
  decode.one_of(decode.int, [text_decoder(0, int.parse)])
  |> from_decoder(0, message)
  |> blank_when_trimmed
}

/// Parse a number, from either a number or text such as `"3.14"` or `"3"`.
/// Whitespace around text is ignored.
pub fn float(message: String) -> Parser(Float) {
  let parse_text = fn(text) {
    use _ <- result.try_recover(float.parse(text))
    int.parse(text) |> result.map(int.to_float)
  }
  decode.one_of(decode.float, [
    decode.map(decode.int, int.to_float),
    text_decoder(0.0, parse_text),
  ])
  |> from_decoder(0.0, message)
  |> blank_when_trimmed
}

/// Parse a bool, from either a bool or the text `"true"`/`"false"`,
/// `"on"`/`"off"` or `"1"`/`"0"`.
///
/// For an HTML checkbox use `checkbox`, as an unticked one is not submitted.
pub fn bool(message: String) -> Parser(Bool) {
  let parse_text = fn(text) {
    case text {
      "true" | "on" | "1" -> Ok(True)
      "false" | "off" | "0" -> Ok(False)
      _ -> Error(Nil)
    }
  }
  decode.one_of(decode.bool, [text_decoder(False, parse_text)])
  |> from_decoder(False, message)
  |> blank_when_trimmed
}

/// Parse an HTML checkbox. Like `bool`, except that missing input is `False`,
/// because browsers do not submit unticked checkboxes.
///
/// To insist that it is ticked, add a check for `True` instead of `required`.
pub fn checkbox() -> Parser(Bool) {
  let parser = bool("Must be true or false")
  Parser(..parser, run: fn(input) {
    case parser.is_absent(input) {
      True -> #(False, [])
      False -> parser.run(input)
    }
  })
}

/// Parse a list, applying `parser` to each item.
///
/// Missing input is an empty list, because browsers do not submit a
/// multi-select with nothing selected. Add `required` to reject that. Note that
/// `required` still accepts an empty JSON list.
pub fn list(of parser: Parser(t)) -> Parser(List(t)) {
  Parser(placeholder: fn() { [] }, is_absent: is_blank, run: fn(input) {
    case is_blank(input), input {
      True, _ -> #([], [])
      _, FormValues(first, rest) ->
        parse_items([first, ..rest], parser, FormValues(_, []))
      _, _ ->
        case decode.run(to_dynamic(input), decode.list(decode.dynamic)) {
          Ok(items) -> parse_items(items, parser, Value)
          Error(_) -> #([], [FieldError([], "Must be a list")])
        }
    }
  })
}

/// Use a `gleam/dynamic/decode` decoder as a parser. Any failure is reported
/// as `message`.
///
/// `placeholder` is any value of the right type. It is used only to keep
/// checking later fields after a failure, and `parse` never returns it.
pub fn from_decoder(
  decoder: Decoder(t),
  placeholder: t,
  message: String,
) -> Parser(t) {
  Parser(placeholder: fn() { placeholder }, is_absent: is_blank, run: fn(input) {
    case decode.run(to_dynamic(input), decoder) {
      Ok(value) -> #(value, [])
      Error(_) -> #(placeholder, [FieldError([], message)])
    }
  })
}

// ================== Modifiers ===================

/// Reject input that is missing, null or an empty string, reporting `message`.
pub fn required(parser: Parser(t), message: String) -> Parser(t) {
  Parser(..parser, run: fn(input) {
    case parser.is_absent(input) {
      True -> #(parser.placeholder(), [FieldError([], message)])
      False -> parser.run(input)
    }
  })
}

/// Turn input that is missing, null or an empty string into `None`. Anything
/// else must be valid, and becomes `Some`.
pub fn optional(parser: Parser(t)) -> Parser(Option(t)) {
  Parser(
    placeholder: fn() { None },
    is_absent: parser.is_absent,
    run: fn(input) {
      case parser.is_absent(input) {
        True -> #(None, [])
        False -> {
          let #(value, errors) = parser.run(input)
          #(Some(value), errors)
        }
      }
    },
  )
}

/// Add a check. It runs only if the value has parsed and passed every earlier
/// check, so it never sees a placeholder.
pub fn check(parser: Parser(t), predicate: Predicate(t)) -> Parser(t) {
  Parser(..parser, run: fn(input) {
    let #(value, errors) = parser.run(input)
    case errors {
      [] ->
        case predicate(value) {
          Ok(Nil) -> #(value, [])
          Error(message) -> #(value, [FieldError([], message)])
        }
      _ -> #(value, errors)
    }
  })
}

/// Remove whitespace from both ends of a string. `required` and `optional`
/// then treat a string of only whitespace as empty.
///
/// Put this straight after `string`, so that checks see the trimmed value.
pub fn trim(parser: Parser(String)) -> Parser(String) {
  Parser(..parser, run: fn(input) {
    let #(value, errors) = parser.run(input)
    #(string.trim(value), errors)
  })
  |> blank_when_trimmed
}

// ================== Internals ===================

fn run(
  parser: Parser(t),
  input: Input,
  validations: List(Validation(t)),
) -> Result(t, List(ValidationError)) {
  case parser.run(input) {
    #(value, []) ->
      case valguard.collect_errors(list.map(validations, fn(v) { v(value) })) {
        [] -> Ok(value)
        errors -> Error(errors)
      }
    #(_, errors) ->
      Error(
        list.map(errors, fn(error) {
          ValidationError(
            key: string.join(error.path, "."),
            value: error.message,
          )
        }),
      )
  }
}

/// Shared by `field` and `field_then`. Input that is not an object is reported
/// here, once, without going on to the remaining fields.
fn object_field(
  name: String,
  parser: Parser(a),
  next: fn(a) -> Parser(b),
  continue: fn(Input, a, List(FieldError)) -> #(b, List(FieldError)),
) -> Parser(b) {
  let placeholder = fn() { next(parser.placeholder()).placeholder() }
  Parser(placeholder:, is_absent: is_blank, run: fn(input) {
    case get_field(input, name) {
      Ok(field_input) -> {
        let #(value, errors) = parser.run(field_input)
        continue(input, value, add_to_path(errors, name))
      }
      Error(Nil) -> #(placeholder(), [FieldError([], "Must be an object")])
    }
  })
}

/// Returns an error if the input is not an object.
fn get_field(input: Input, name: String) -> Result(Input, Nil) {
  case input {
    Absent | FormValues(..) -> Error(Nil)
    Form(values) ->
      case dict.get(values, name) {
        Error(Nil) | Ok([]) -> Ok(Absent)
        Ok([first, ..rest]) ->
          case list.filter([first, ..rest], fn(value) { value != "" }) {
            [] -> Ok(FormValues("", []))
            [first, ..rest] -> Ok(FormValues(first, rest))
          }
      }
    Value(data) ->
      case dynamic.classify(data) {
        // JavaScript objects are classified as "Object"
        "Dict" | "Object" ->
          decode.optionally_at(
            [name],
            Absent,
            decode.map(decode.dynamic, Value),
          )
          |> decode.run(data, _)
          |> result.replace_error(Nil)
        _ -> Error(Nil)
      }
  }
}

fn parse_items(
  items: List(item),
  parser: Parser(t),
  to_input: fn(item) -> Input,
) -> #(List(t), List(FieldError)) {
  let #(values, errors) =
    items
    |> list.index_map(fn(item, index) {
      let #(value, errors) = parser.run(to_input(item))
      #(value, add_to_path(errors, int.to_string(index)))
    })
    |> list.unzip
  #(values, list.flatten(errors))
}

fn add_to_path(errors: List(FieldError), segment: String) -> List(FieldError) {
  list.map(errors, fn(error) {
    FieldError(..error, path: [segment, ..error.path])
  })
}

fn to_dynamic(input: Input) -> Dynamic {
  case input {
    Absent -> dynamic.nil()
    Value(data) -> data
    FormValues(first, rest) ->
      dynamic.string(list.last(rest) |> result.unwrap(first))
    Form(values) ->
      dict.to_list(values)
      |> list.map(fn(entry) {
        let value = list.last(entry.1) |> result.unwrap("")
        #(dynamic.string(entry.0), dynamic.string(value))
      })
      |> dynamic.properties
  }
}

/// Missing, null or an empty string. HTML forms submit an empty string for
/// inputs that were left blank.
fn is_blank(input: Input) -> Bool {
  case input {
    Absent -> True
    Form(_) -> False
    FormValues(..) | Value(_) -> {
      let data = to_dynamic(input)
      dynamic.classify(data) == "Nil"
      || decode.run(data, decode.string) == Ok("")
    }
  }
}

/// Also treat a string of only whitespace as absent.
fn blank_when_trimmed(parser: Parser(t)) -> Parser(t) {
  Parser(..parser, is_absent: fn(input) {
    is_blank(input)
    || case input {
      FormValues(..) | Value(_) ->
        decode.run(to_dynamic(input), decode.string)
        |> result.map(string.trim)
        == Ok("")
      Absent | Form(_) -> False
    }
  })
}

fn text_decoder(
  placeholder: t,
  parse_text: fn(String) -> Result(t, Nil),
) -> Decoder(t) {
  use text <- decode.then(decode.string)
  case parse_text(string.trim(text)) {
    Ok(value) -> decode.success(value)
    Error(Nil) -> decode.failure(placeholder, "")
  }
}
