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
//// v.parse_form(signup_parser(), form.values)
//// ```
////
//// Each field reports its first error only, but later fields are still checked
//// after a failure. The exceptions are:
////
//// - `field_then` stops at a failure, because the later fields depend on it.
//// - `check_field` runs only once its object has passed, so a failed one hides
////   any added after it. To report several rules at once, give each its own
////   `group` and field name.
//// - Some recursive or very large objects stop the check early, as described
////   on `field`.
//// - Input nested too deeply stops the parse, as described on `parse`.
////
//// A missing nested object is one error, not one for each of its fields. Errors
//// inside nested objects and lists have dotted keys, such as `address.city` or
//// `tags.1`.
////
//// `string`, `checkbox`, `list` and objects have a fixed error message for
//// unexpected input. `string` and objects also report it for missing input,
//// unless `required` or `optional` is added. The other parsers take the message
//// to show to the user.
////
//// This module is experimental: the API may change before it is promoted into
//// the main `valguard` module.

import gleam/bool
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
    placeholder: Placeholder(t),
    // Whether the input counts as "not filled in" for `required`/`optional`.
    is_absent: fn(Input) -> Bool,
    // Whether form values of only whitespace are ignored, like empty ones.
    ignores_whitespace: Bool,
    // Call it with `run_parser`, which also runs the remaining fields.
    run: fn(Input) -> Step(t),
  )
}

type Placeholder(t) {
  Ready(value: t)
  /// An object's placeholder is that of the parser for its remaining fields.
  /// `next` finds a placeholder for one field and gives that parser, or `None`
  /// if a limit was reached. It takes and gives back the steps that are left.
  AfterField(next: fn(Int, Int) -> Option(#(Parser(t), Int)))
}

type Step(t) {
  Done(Outcome(t))
  /// One field of an object is done. `rest` parses the remaining ones from the
  /// same input. The errors are those of the field.
  Continue(rest: Parser(t), errors: List(FieldError))
}

type Outcome(t) {
  Passed(value: t)
  /// Has the value if it parsed but then failed a check. The errors are never
  /// empty.
  Failed(value: Option(t), errors: List(FieldError))
  /// The input is nested too deeply, so nothing after it is parsed. The errors
  /// end with the one about that.
  TooDeep(errors: List(FieldError))
}

/// A check on a single value. Returns `Ok(Nil)` if the value passes, or
/// `Error(message)` with the message to report for the field.
pub type Predicate(t) =
  fn(t) -> Result(Nil, String)

type Input {
  Absent
  /// The depth is how many objects and lists it is inside.
  Value(data: Dynamic, depth: Int)
  Form(Dict(String, List(String)))
  /// Every value submitted under one form key. Never empty.
  FormValues(first: String, rest: List(String))
}

type FieldError {
  FieldError(path: List(String), message: String)
}

const not_an_object = FieldError([], "Must be an object")

/// How many objects and lists of input may be inside each other. Parsing them
/// uses the stack, and JavaScript throws an error when that is full. With the
/// default stack of Node 26 that took 938 levels of a plain recursive object,
/// and 197 with two groups and nine modifiers on each level.
const max_input_depth = 64

/// A recursive parser may have no finite placeholder: if the branch that
/// `field_then` takes for a placeholder needs the same parser again, looking for
/// one would never end. These limits stop the search.
///
/// This one is how many objects or groups may be inside each other. It stops
/// most of those parsers after little work, and keeps the stack small.
const max_placeholder_depth = 20

/// How many fields and groups the whole search may go through. It bounds the
/// work for parsers that keep adding fields to the same object, or that branch.
const max_placeholder_steps = 1000

// ================== Entry points ===================

/// Parse `Dynamic` input, such as a decoded JSON body.
///
/// Errors about the whole input have an empty key. These are input that is not
/// an object, and a failed `check` on the top-level object.
///
/// Objects and lists can be nested 64 levels deep, counting the top-level one.
/// Parsing stops at the first one beyond that, which fails with "Must not be
/// nested more than 64 levels deep". This protects recursive parsers from
/// input made to use up the stack. Input that no parser asks for is not
/// counted, nor is what a `from_decoder` decoder reads.
pub fn parse(
  parser parser: Parser(t),
  data data: Dynamic,
) -> Result(t, List(ValidationError)) {
  run(parser, Value(data, 0))
}

/// Parse form key/value pairs, such as Wisp's `FormData.values`.
///
/// When a key is repeated, `list` receives all of its values, `checkbox` is
/// `True` if any of them is, and every other parser receives the last one.
/// Blank values are ignored if the same key also has a non-blank value. Values
/// of only whitespace count as blank for `int`, `float`, `bool`, `checkbox` and
/// anything with `trim`.
///
/// Values are used in the order given, which might not be the order in which
/// they were submitted. For example, Wisp 2.2 keeps the order of repeated keys
/// in URL-encoded forms but reverses it in multipart forms. This decides the
/// order of a `list`, and which value the other parsers receive.
///
/// Form keys are flat, so nested objects and lists of objects only work with
/// JSON, and count as missing here. To reuse a parser for several form fields,
/// use `group`.
pub fn parse_form(
  parser parser: Parser(t),
  values values: List(#(String, String)),
) -> Result(t, List(ValidationError)) {
  let form =
    values
    |> list.group(by: fn(pair) { pair.0 })
    |> dict.map_values(fn(_, pairs) {
      // `list.group` returns each group in reverse order
      list.reverse(pairs) |> list.map(fn(pair) { pair.1 })
    })
  run(parser, Form(form))
}

// ================== Objects ===================

/// Parse one field of an object, then continue with the next.
///
/// If the field fails, `next` is still called so that later fields are checked
/// too. It then receives either the value that failed a check or a placeholder
/// such as `""`, so do not branch on the value or compare it with other
/// fields: use `field_then` to branch, and `group` with `check_field` to
/// compare.
///
/// The exception is a field whose parser has no finite placeholder, such as a
/// recursive object where the branch that `field_then` takes for a placeholder
/// needs that same object again. If it fails without a value, later fields of
/// this object are not checked. To check them anyway, put them before it, or
/// give it a placeholder with `try_map`. The same applies to an object with
/// over 1000 fields, or with required objects nested over 20 levels deep.
///
/// In a recursive parser, put a field that is not recursive first. Otherwise
/// building the parser never ends.
pub fn field(
  name: String,
  parser: Parser(a),
  next: fn(a) -> Parser(b),
) -> Parser(b) {
  use input <- object(parser, next)
  run_field(name, parser, input) |> continue(parser, next)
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
/// If the field fails, `next` is not called. However, if this object is itself a
/// field of another object, `next` may be called with a placeholder, to get one
/// for the whole object. The parser it returns is not run.
pub fn field_then(
  name: String,
  parser: Parser(a),
  next: fn(a) -> Parser(b),
) -> Parser(b) {
  use input <- object(parser, next)
  case run_field(name, parser, input) {
    Passed(value) -> Continue(next(value), [])
    Failed(errors:, ..) -> Done(Failed(None, errors))
    TooDeep(errors) -> Done(TooDeep(errors))
  }
}

/// Parse several fields of the same object together, then continue with the
/// next field. Like `field`, `next` is still called if the group fails, unless
/// the group has no finite placeholder.
///
/// Use it with `check_field` for rules that involve several fields. The check
/// runs once the fields in the group pass, even if other fields fail:
///
/// ```gleam
/// fn new_password_parser() -> v.Parser(#(String, String)) {
///   {
///     use password <- v.field("password", v.string() |> v.required("Required"))
///     use confirm <- v.field("confirm", v.string() |> v.required("Required"))
///     v.success(#(password, confirm))
///   }
///   |> v.check_field("confirm", fn(passwords) {
///     case passwords.0 == passwords.1 {
///       True -> Ok(Nil)
///       False -> Error("Passwords must match")
///     }
///   })
/// }
///
/// use #(password, confirm) <- v.group(new_password_parser())
/// ```
///
/// If two groups read the same field, it is parsed and its checks run once per
/// group, but only its first error is reported.
pub fn group(parser: Parser(a), next: fn(a) -> Parser(b)) -> Parser(b) {
  use input <- object(parser, next)
  run_parser(parser, input, []) |> continue(parser, next)
}

/// Finish a parser with its final value.
pub fn success(value: t) -> Parser(t) {
  Parser(
    placeholder: Ready(value),
    is_absent: is_blank,
    ignores_whitespace: False,
    run: fn(_) { Done(Passed(value)) },
  )
}

// ================== Values ===================

/// Parse a string. An empty string is accepted unless `required` is added.
///
/// Missing or non-string input fails with `"Must be a string"` unless
/// `required` or `optional` is added. Use `string_or` to customize that
/// message.
pub fn string() -> Parser(String) {
  string_or("Must be a string")
}

/// Like `string`, with a custom message when the input is missing or not a
/// string.
pub fn string_or(message: String) -> Parser(String) {
  from_decoder(decode.string, "", message)
}

/// Parse a whole number, from either a number or text such as `"42"`.
/// Whitespace around text is ignored.
///
/// JSON numbers such as `42.0` and `1e3` are whole numbers too. They are
/// accepted up to ±9007199254740991, as larger ones may have been rounded.
/// Text must be digits only, with an optional sign.
///
/// On JavaScript, numbers beyond ±9007199254740991 are rejected because they
/// cannot be stored exactly. Erlang has no limit.
pub fn int(message: String) -> Parser(Int) {
  decode.one_of(decode.int, [
    decode.then(decode.float, whole_number_decoder),
    text_decoder(0, int.parse),
  ])
  |> decode.then(fn(value) {
    case is_exact_int(value) {
      True -> decode.success(value)
      False -> decode.failure(0, "")
    }
  })
  |> from_decoder(0, message)
  |> blank_when_trimmed
}

/// Parse a number, from either a number or text such as `"3.14"`, `"3"`, `".5"`
/// or `"1e5"`.
/// Whitespace around text is ignored.
pub fn float(message: String) -> Parser(Float) {
  decode.one_of(decode.then(decode.float, finite_decoder), [
    decode.then(decode.int, fn(value) {
      case int_to_float(value) {
        Ok(value) -> decode.success(value)
        Error(Nil) -> decode.failure(0.0, "")
      }
    }),
    text_decoder(0.0, parse_float),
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
/// If a form has several values for the key, such as from a hidden `0` input
/// next to the checkbox, the result is `True` if any of them is, whatever their
/// order. If any of them is not a bool, it fails.
///
/// To insist that it is ticked, add a check for `True` (such as `bool_true`
/// from `valguard/experimental/validate`) instead of `required`.
pub fn checkbox() -> Parser(Bool) {
  let parser = bool("Must be true or false")
  Parser(..parser, run: fn(input) {
    case parser.is_absent(input), input {
      True, _ -> Done(Passed(False))
      False, FormValues(first, rest) -> {
        let parse_value = fn(value) {
          run_parser(parser, FormValues(value, []), [])
        }
        list.fold(rest, parse_value(first), fn(ticked, value) {
          case ticked, parse_value(value) {
            Passed(a), Passed(b) -> Passed(a || b)
            Passed(_), failed | failed, _ -> failed
          }
        })
        |> Done
      }
      False, _ -> parser.run(input)
    }
  })
}

/// Parse a list, applying `parser` to each item.
///
/// Missing input is an empty list, because browsers do not submit a
/// multi-select with nothing selected. Add `required` to reject that. Note that
/// `required` still accepts an empty JSON list, so use `check` (such as
/// `list_min` from `valguard/experimental/validate`) to insist on at least one
/// item.
///
/// Errors have the index of the item in their key. Blank form values are
/// ignored, so they are not counted. That includes values of only whitespace if
/// the item parser ignores whitespace, as `int` and `trim` do.
///
/// Errors are reported for every item, however long the list is. For untrusted
/// input, limit the size of the request body, or a long list of invalid items
/// can make the errors many times larger than the request.
pub fn list(of parser: Parser(t)) -> Parser(List(t)) {
  let run = fn(input) {
    let parse_items = parse_items(_, parser, 0, [], [])
    case is_blank(input), input {
      True, _ -> Passed([])
      _, FormValues(first, rest) ->
        parse_items(list.map([first, ..rest], FormValues(_, [])))
      _, _ ->
        case decode.run(to_dynamic(input), decode.list(decode.dynamic)) {
          Error(_) -> Failed(None, [FieldError([], "Must be a list")])
          Ok(items) -> {
            let depth = input_depth(input)
            use <- bool.guard(depth >= max_input_depth, too_deep())
            parse_items(list.map(items, Value(_, depth + 1)))
          }
        }
    }
    |> Done
  }
  Parser(
    placeholder: Ready([]),
    is_absent: is_blank,
    ignores_whitespace: parser.ignores_whitespace,
    run:,
  )
}

/// Use a `gleam/dynamic/decode` decoder as a parser. Any failure is reported
/// as `message`.
///
/// `placeholder` is any value of the right type. It is used only to keep
/// checking later fields after a failure, and `parse` never returns it.
///
/// To convert a value that another parser already handles, such as a string
/// into an enum, `try_map` is simpler.
pub fn from_decoder(
  decoder: Decoder(t),
  placeholder: t,
  message: String,
) -> Parser(t) {
  let run = fn(input) {
    case decode.run(to_dynamic(input), decoder) {
      Ok(value) -> Done(Passed(value))
      Error(_) -> Done(Failed(None, [FieldError([], message)]))
    }
  }
  Parser(
    placeholder: Ready(placeholder),
    is_absent: is_blank,
    ignores_whitespace: False,
    run:,
  )
}

// ================== Modifiers ===================

/// Reject input that is missing, null or an empty string, reporting `message`.
pub fn required(parser: Parser(t), message: String) -> Parser(t) {
  Parser(..parser, run: fn(input) {
    case parser.is_absent(input) {
      True -> Done(Failed(None, [FieldError([], message)]))
      False -> parser.run(input)
    }
  })
}

/// Turn input that is missing, null or an empty string into `None`. Anything
/// else must be valid, and becomes `Some`.
///
/// Missing, null and `""` all give `None`, so they cannot be told apart.
pub fn optional(parser: Parser(t)) -> Parser(Option(t)) {
  Parser(
    placeholder: Ready(None),
    is_absent: parser.is_absent,
    ignores_whitespace: parser.ignores_whitespace,
    run: fn(input) {
      case parser.is_absent(input) {
        True -> Passed(None)
        False ->
          case run_parser(parser, input, []) {
            Passed(value) -> Passed(Some(value))
            Failed(value, errors) -> Failed(option.map(value, Some), errors)
            TooDeep(errors) -> TooDeep(errors)
          }
      }
      |> Done
    },
  )
}

/// Add a check. It runs only if the value has parsed and passed every earlier
/// check, so it never sees a placeholder.
///
/// On the top-level object its error has an empty key. Use `check_field` to
/// report it under a field instead.
pub fn check(parser: Parser(t), predicate: Predicate(t)) -> Parser(t) {
  check_at(parser, [], predicate)
}

/// Add a check to an object, reporting its error under the field `name`. Use
/// it for rules that involve several fields.
///
/// Like `check`, it runs only if the whole object has passed so far. To run it
/// even when unrelated fields fail, put the fields it needs in a `group`.
///
/// This also means that if one `check_field` fails, any added after it are not
/// run. To report several rules at once, give each its own `group` and `name`,
/// as only the first error for each name is reported.
pub fn check_field(
  parser: Parser(t),
  name: String,
  predicate: Predicate(t),
) -> Parser(t) {
  check_at(parser, [name], predicate)
}

/// Convert a value to another type, or report the returned error message. Like
/// `check`, it runs only if the value has parsed and passed every earlier check.
///
/// `placeholder` is any value of the new type. It is used only to keep checking
/// later fields after a failure, and `parse` never returns it.
///
/// ```gleam
/// fn plan_parser() -> v.Parser(Plan) {
///   use text <- v.try_map(v.string(), Free)
///   case text {
///     "free" -> Ok(Free)
///     "pro" -> Ok(Pro)
///     _ -> Error("Pick a plan")
///   }
/// }
///
/// use plan <- v.field("plan", plan_parser() |> v.required("Required"))
/// ```
pub fn try_map(
  parser: Parser(a),
  placeholder: b,
  convert: fn(a) -> Result(b, String),
) -> Parser(b) {
  Parser(
    placeholder: Ready(placeholder),
    is_absent: parser.is_absent,
    ignores_whitespace: parser.ignores_whitespace,
    run: fn(input) {
      case run_parser(parser, input, []) {
        Passed(value) ->
          case convert(value) {
            Ok(converted) -> Passed(converted)
            Error(message) -> Failed(None, [FieldError([], message)])
          }
        Failed(errors:, ..) -> Failed(None, errors)
        TooDeep(errors) -> TooDeep(errors)
      }
      |> Done
    },
  )
}

/// Remove whitespace from both ends of a string. `required` and `optional`
/// then treat a string of only whitespace as empty.
///
/// Put this before `optional` and `try_map`, which change the type.
pub fn trim(parser: Parser(String)) -> Parser(String) {
  Parser(..parser, run: fn(input) {
    case run_parser(parser, trim_input(input), []) {
      Passed(value) -> Passed(trim_text(value))
      Failed(value, errors) -> Failed(option.map(value, trim_text), errors)
      TooDeep(errors) -> TooDeep(errors)
    }
    |> Done
  })
  |> blank_when_trimmed
}

// ================== Internals ===================

fn run(parser: Parser(t), input: Input) -> Result(t, List(ValidationError)) {
  case run_parser(parser, input, []) {
    Passed(value) -> Ok(value)
    Failed(errors:, ..) | TooDeep(errors) ->
      errors
      |> list.map(fn(error) {
        ValidationError(key: string.join(error.path, "."), value: error.message)
      })
      |> first_per_key
      |> Error
  }
}

/// Run a parser and those for the remaining fields. `earlier` has the errors of
/// earlier fields, last one first.
///
/// This calls itself last, so that the number of fields in an object does not
/// use up the stack on JavaScript.
fn run_parser(
  parser: Parser(t),
  input: Input,
  earlier: List(FieldError),
) -> Outcome(t) {
  case parser.run(input) {
    Done(outcome) -> add_earlier(outcome, earlier)
    Continue(rest, []) -> run_parser(rest, input, earlier)
    Continue(rest, errors) ->
      run_parser(rest, input, list.fold(errors, earlier, list.prepend))
  }
}

fn add_earlier(outcome: Outcome(t), earlier: List(FieldError)) -> Outcome(t) {
  let add = fn(errors) { list.append(list.reverse(earlier), errors) }
  case outcome, earlier {
    _, [] -> outcome
    Passed(value), _ -> Failed(Some(value), add([]))
    Failed(value, errors), _ -> Failed(value, add(errors))
    TooDeep(errors), _ -> TooDeep(add(errors))
  }
}

/// Groups that share a field each report its error, so keep only the first.
/// Errors about the whole input have an empty key and are all kept.
fn first_per_key(errors: List(ValidationError)) -> List(ValidationError) {
  let #(_, kept) =
    list.fold(errors, #(dict.new(), []), fn(acc, error) {
      let #(seen, kept) = acc
      case error.key != "" && dict.has_key(seen, error.key) {
        True -> acc
        False -> #(dict.insert(seen, error.key, Nil), [error, ..kept])
      }
    })
  list.reverse(kept)
}

fn check_at(
  parser: Parser(t),
  path: List(String),
  predicate: Predicate(t),
) -> Parser(t) {
  Parser(..parser, run: fn(input) {
    case run_parser(parser, input, []) {
      Passed(value) ->
        case predicate(value) {
          Ok(Nil) -> Passed(value)
          Error(message) -> Failed(Some(value), [FieldError(path, message)])
        }
      failed -> failed
    }
    |> Done
  })
}

/// A parser for an object that starts with the field or group `first`. Input
/// that is not an object is reported here, once, without going on to the fields.
fn object(
  first: Parser(a),
  next: fn(a) -> Parser(b),
  run: fn(Input) -> Step(b),
) -> Parser(b) {
  Parser(
    placeholder: AfterField(fn(depth, steps) {
      use #(value, steps) <- option.map(find_placeholder(first, depth, steps))
      #(next(value), steps)
    }),
    is_absent: is_blank,
    ignores_whitespace: False,
    run: fn(input) {
      case is_object(input), input_depth(input) {
        True, depth if depth >= max_input_depth -> Done(too_deep())
        True, _ -> run(input)
        False, _ -> Done(Failed(None, [not_an_object]))
      }
    },
  )
}

/// Gives the placeholder and the steps that are left, or `None` if a limit was
/// reached. This calls itself last, so that a long chain of fields does not use
/// up the stack on JavaScript.
fn find_placeholder(
  parser: Parser(t),
  depth: Int,
  steps: Int,
) -> Option(#(t, Int)) {
  case parser.placeholder {
    Ready(value) -> Some(#(value, steps))
    AfterField(_) if depth <= 0 || steps <= 0 -> None
    AfterField(next) ->
      case next(depth - 1, steps - 1) {
        Some(#(rest, steps)) -> find_placeholder(rest, depth, steps)
        None -> None
      }
  }
}

/// The input must be an object.
fn run_field(name: String, parser: Parser(a), input: Input) -> Outcome(a) {
  let field = get_field(input, name, parser.ignores_whitespace)
  case run_parser(parser, field, []) {
    Passed(value) -> Passed(value)
    Failed(value, errors) -> Failed(value, add_to_path(errors, name))
    TooDeep(errors) -> TooDeep(add_to_path(errors, name))
  }
}

/// Go on to the parser from `next`, even after a failure if there is a value or
/// placeholder to give it.
fn continue(
  outcome: Outcome(a),
  parser: Parser(a),
  next: fn(a) -> Parser(b),
) -> Step(b) {
  case outcome {
    Passed(value) -> Continue(next(value), [])
    Failed(value, errors) -> {
      let value =
        option.lazy_or(value, fn() {
          find_placeholder(parser, max_placeholder_depth, max_placeholder_steps)
          |> option.map(fn(found) { found.0 })
        })
      case value {
        Some(value) -> Continue(next(value), errors)
        None -> Done(Failed(None, errors))
      }
    }
    TooDeep(errors) -> Done(TooDeep(errors))
  }
}

fn too_deep() -> Outcome(t) {
  let message =
    "Must not be nested more than "
    <> int.to_string(max_input_depth)
    <> " levels deep"
  TooDeep([FieldError([], message)])
}

/// How many objects and lists the input is inside. Form values are never nested.
fn input_depth(input: Input) -> Int {
  case input {
    Value(depth:, ..) -> depth
    Absent | Form(_) | FormValues(..) -> 0
  }
}

fn is_object(input: Input) -> Bool {
  case input {
    Absent | FormValues(..) -> False
    Form(_) -> True
    Value(data:, ..) ->
      case dynamic.classify(data) {
        "Dict" -> True
        // JavaScript classifies many non-plain objects (including Gleam custom
        // types) as "Object"
        "Object" -> is_js_object(data)
        _ -> False
      }
  }
}

/// The input must be an object.
fn get_field(input: Input, name: String, ignore_whitespace: Bool) -> Input {
  case input {
    Absent | FormValues(..) -> Absent
    Form(values) -> {
      let submitted = dict.get(values, name) |> result.unwrap([])
      let is_filled_in = fn(value) {
        value != "" && !{ ignore_whitespace && trim_text(value) == "" }
      }
      case submitted, list.filter(submitted, is_filled_in) {
        [], _ -> Absent
        _, [] -> FormValues("", [])
        _, [first, ..rest] -> FormValues(first, rest)
      }
    }
    Value(data, depth) -> {
      // The decoder also finds what JavaScript objects inherit, such as
      // "constructor"
      use <- bool.guard(!has_own_field(data, name), Absent)
      decode.map(decode.dynamic, Value(_, depth + 1))
      |> decode.optionally_at([name], Absent, _)
      |> decode.run(data, _)
      |> result.unwrap(Absent)
    }
  }
}

/// `values` and `errors` are those of earlier items, last one first.
fn parse_items(
  items: List(Input),
  parser: Parser(t),
  index: Int,
  values: List(t),
  errors: List(List(FieldError)),
) -> Outcome(List(t)) {
  let all_errors = fn(errors) { errors |> list.reverse |> list.flatten }
  let add_index = add_to_path(_, int.to_string(index))
  case items, errors {
    [], [] -> Passed(list.reverse(values))
    [], _ -> Failed(None, all_errors(errors))
    [item, ..items], _ ->
      case run_parser(parser, item, []) {
        Passed(value) -> {
          let values = case errors {
            [] -> [value, ..values]
            _ -> []
          }
          parse_items(items, parser, index + 1, values, errors)
        }
        Failed(errors: new, ..) -> {
          let errors = [add_index(new), ..errors]
          parse_items(items, parser, index + 1, [], errors)
        }
        TooDeep(new) -> TooDeep(all_errors([add_index(new), ..errors]))
      }
  }
}

fn add_to_path(errors: List(FieldError), segment: String) -> List(FieldError) {
  list.map(errors, fn(error) {
    FieldError(..error, path: [segment, ..error.path])
  })
}

fn to_dynamic(input: Input) -> Dynamic {
  case input {
    Absent -> dynamic.nil()
    Value(data:, ..) -> data
    FormValues(first, rest) ->
      dynamic.string(list.last(rest) |> result.unwrap(first))
    Form(values) ->
      dict.keys(values)
      |> list.map(fn(name) {
        #(dynamic.string(name), to_dynamic(get_field(input, name, False)))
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
    FormValues(..) | Value(..) -> {
      let data = to_dynamic(input)
      dynamic.classify(data) == "Nil"
      || decode.run(data, decode.string) == Ok("")
    }
  }
}

/// Also treat a string of only whitespace as absent.
fn blank_when_trimmed(parser: Parser(t)) -> Parser(t) {
  Parser(..parser, ignores_whitespace: True, is_absent: fn(input) {
    is_blank(input)
    || case input {
      FormValues(..) | Value(..) ->
        decode.run(to_dynamic(input), decode.string)
        |> result.map(trim_text)
        == Ok("")
      Absent | Form(_) -> False
    }
  })
}

fn trim_input(input: Input) -> Input {
  case input {
    Absent | Form(_) -> input
    FormValues(first, rest) ->
      FormValues(trim_text(first), list.map(rest, trim_text))
    Value(data, depth) ->
      case decode.run(data, decode.string) {
        Ok(text) -> Value(dynamic.string(trim_text(text)), depth)
        Error(_) -> input
      }
  }
}

/// `int.to_float` crashes on Erlang if the int is too big for a float, so this
/// goes through text. Huge ints are rejected first because Erlang takes
/// quadratic time to turn them into text.
fn int_to_float(value: Int) -> Result(Float, Nil) {
  use <- bool.guard(!is_near_float_range(value), Error(Nil))
  parse_float(int.to_string(value))
}

/// Every float is below 2^1024. Ints just below that can still be too big. An
/// int is already a float on JavaScript.
@external(javascript, "../valguard_ffi.mjs", "is_near_float_range")
fn is_near_float_range(value: Int) -> Bool {
  let limit = int.bitwise_shift_left(1, 1024)
  value < limit && value > -limit
}

/// Parse a number that is within the range of a float.
fn parse_float(text: String) -> Result(Float, Nil) {
  // Erlang reads "," as a decimal point, so "1,000" would be 1.0, and ignores
  // everything after a null character
  let is_misread =
    string.contains(text, ",") || string.contains(text, "\u{0000}")
  use <- bool.guard(is_misread, Error(Nil))
  use value <- result.try(float.parse(add_missing_digits(text)))
  case is_finite(value) {
    True -> Ok(value)
    False -> Error(Nil)
  }
}

/// `float.parse` needs digits on both sides of a decimal point, but browsers
/// can submit numbers such as `3`, `.5` or `1e5`.
fn add_missing_digits(text: String) -> String {
  let #(mantissa, exponent) = case
    string.split_once(string.lowercase(text), "e")
  {
    Ok(#(mantissa, exponent)) -> #(mantissa, "e" <> exponent)
    Error(Nil) -> #(text, "")
  }
  let #(sign, digits) = case mantissa {
    "-" <> digits -> #("-", digits)
    "+" <> digits -> #("+", digits)
    digits -> #("", digits)
  }
  let digits = case digits {
    "." <> _ -> "0" <> digits
    _ ->
      case string.contains(digits, ".") {
        True -> digits
        False -> digits <> ".0"
      }
  }
  sign <> digits <> exponent
}

/// Erlang decodes JSON numbers such as `42.0` as floats, while JavaScript does
/// not tell them apart from `42`. Floats beyond this range may have been rounded.
fn whole_number_decoder(value: Float) -> Decoder(Int) {
  let max = 9_007_199_254_740_991.0
  let is_whole =
    value >=. -1.0 *. max && value <=. max && float.floor(value) == value
  case is_whole {
    True -> decode.success(float.truncate(value))
    False -> decode.failure(0, "")
  }
}

fn finite_decoder(value: Float) -> Decoder(Float) {
  case is_finite(value) {
    True -> decode.success(value)
    False -> decode.failure(0.0, "")
  }
}

/// JavaScript gives `Infinity` for numbers that are too big. Erlang has no such
/// value.
fn is_finite(value: Float) -> Bool {
  value -. value == 0.0
}

fn text_decoder(
  placeholder: t,
  parse_text: fn(String) -> Result(t, Nil),
) -> Decoder(t) {
  use text <- decode.then(decode.string)
  case parse_text(trim_text(text)) {
    Ok(value) -> decode.success(value)
    Error(Nil) -> decode.failure(placeholder, "")
  }
}

/// Like `string.trim`, but takes linear time on JavaScript too.
@external(javascript, "../valguard_ffi.mjs", "trim")
fn trim_text(text: String) -> String {
  string.trim(text)
}

/// Whether the number was not rounded or too big to store. Only JavaScript has
/// such limits.
@external(javascript, "../valguard_ffi.mjs", "is_exact_int")
fn is_exact_int(_value: Int) -> Bool {
  True
}

/// Whether the object may have the field. `False` only if it does not have the
/// field itself.
fn has_own_field(data: Dynamic, name: String) -> Bool {
  // Only JavaScript has objects. A `Dict` cannot inherit fields.
  dynamic.classify(data) != "Object" || object_has_own_field(data, name)
}

@external(javascript, "../valguard_ffi.mjs", "is_js_object")
fn is_js_object(_data: Dynamic) -> Bool {
  False
}

@external(javascript, "../valguard_ffi.mjs", "has_own_field")
fn object_has_own_field(_data: Dynamic, _name: String) -> Bool {
  True
}
