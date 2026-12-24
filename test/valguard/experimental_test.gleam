import gleam/dynamic.{type Dynamic}
import gleam/dynamic/decode
import gleam/json
import gleam/option.{type Option, None, Some}
import valguard.{ValidationError}
import valguard/experimental as v
import valguard/experimental/validate as is

// ================== Helpers ===================

fn json(text: String) -> Dynamic {
  let assert Ok(data) = json.parse(text, decode.dynamic)
  data
}

/// Parse a JSON object with a single field "x".
fn parse_x(parser: v.Parser(t), text: String) {
  v.parse(only_x(parser), json(text), [])
}

/// Parse a form with a single field "x".
fn parse_form_x(parser: v.Parser(t), values: List(String)) {
  v.parse_form(only_x(parser), list_to_form(values), [])
}

fn only_x(parser: v.Parser(t)) -> v.Parser(t) {
  use x <- v.field("x", parser)
  v.success(x)
}

fn list_to_form(values: List(String)) -> List(#(String, String)) {
  case values {
    [] -> []
    [first, ..rest] -> [#("x", first), ..list_to_form(rest)]
  }
}

fn x_error(message: String) {
  Error([ValidationError("x", message)])
}

/// A predicate that must never be reached.
fn unreachable(_value: t) -> Result(Nil, String) {
  panic as "check should not have run"
}

// ================== string ===================

pub fn string_test() {
  assert parse_x(v.string(), "{\"x\":\"a\"}") == Ok("a")
  assert parse_x(v.string(), "{\"x\":\"\"}") == Ok("")
  assert parse_x(v.string(), "{\"x\":1}") == x_error("Must be a string")
  assert parse_x(v.string(), "{}") == x_error("Must be a string")
  assert parse_form_x(v.string(), ["a"]) == Ok("a")
  assert parse_form_x(v.string(), [""]) == Ok("")
}

pub fn string_is_not_trimmed_by_default_test() {
  let parser = v.string() |> v.required("Required")
  assert parse_form_x(parser, [" a "]) == Ok(" a ")
  assert parse_form_x(parser, ["  "]) == Ok("  ")
}

pub fn trim_test() {
  let parser = v.string() |> v.trim
  assert parse_form_x(parser, [" a "]) == Ok("a")
  assert parse_form_x(parser |> v.required("Required"), ["  "])
    == x_error("Required")
  assert parse_form_x(parser |> v.optional, ["  "]) == Ok(None)
  assert parse_form_x(parser |> v.check(is.string_max(1, "Long")), [" a "])
    == Ok("a")
}

// ================== int ===================

pub fn int_test() {
  let parser = v.int("Not an int")
  assert parse_x(parser, "{\"x\":42}") == Ok(42)
  assert parse_x(parser, "{\"x\":\"42\"}") == Ok(42)
  assert parse_x(parser, "{\"x\":1.5}") == x_error("Not an int")
  assert parse_form_x(parser, [" 42 "]) == Ok(42)
  assert parse_form_x(parser, ["abc"]) == x_error("Not an int")
}

pub fn required_int_distinguishes_missing_from_malformed_test() {
  let parser = v.int("Not an int") |> v.required("Required")
  assert parse_form_x(parser, []) == x_error("Required")
  assert parse_form_x(parser, [""]) == x_error("Required")
  assert parse_form_x(parser, [" "]) == x_error("Required")
  assert parse_form_x(parser, ["abc"]) == x_error("Not an int")
}

// ================== float ===================

pub fn float_test() {
  let parser = v.float("Not a number")
  assert parse_x(parser, "{\"x\":3.5}") == Ok(3.5)
  assert parse_form_x(parser, [" 3.5 "]) == Ok(3.5)
  assert parse_form_x(parser, ["free"]) == x_error("Not a number")
}

pub fn float_accepts_whole_numbers_test() {
  let parser = v.float("Not a number")
  assert parse_x(parser, "{\"x\":10}") == Ok(10.0)
  assert parse_form_x(parser, ["10"]) == Ok(10.0)
}

// ================== bool and checkbox ===================

pub fn bool_test() {
  let parser = v.bool("Not a bool")
  assert parse_x(parser, "{\"x\":true}") == Ok(True)
  assert parse_x(parser, "{\"x\":false}") == Ok(False)
  assert parse_form_x(parser, ["true"]) == Ok(True)
  assert parse_form_x(parser, ["on"]) == Ok(True)
  assert parse_form_x(parser, ["1"]) == Ok(True)
  assert parse_form_x(parser, ["false"]) == Ok(False)
  assert parse_form_x(parser, ["off"]) == Ok(False)
  assert parse_form_x(parser, ["0"]) == Ok(False)
  assert parse_form_x(parser, ["maybe"]) == x_error("Not a bool")
  assert parse_form_x(parser, []) == x_error("Not a bool")
}

pub fn checkbox_test() {
  assert parse_form_x(v.checkbox(), ["on"]) == Ok(True)
  assert parse_form_x(v.checkbox(), []) == Ok(False)
  assert parse_x(v.checkbox(), "{\"x\":null}") == Ok(False)
  assert parse_form_x(v.checkbox(), ["maybe"])
    == x_error("Must be true or false")
}

pub fn checkbox_must_be_ticked_test() {
  let parser = v.checkbox() |> v.check(is.bool_true("Must accept"))
  assert parse_form_x(parser, []) == x_error("Must accept")
  assert parse_form_x(parser, ["on"]) == Ok(True)
}

pub fn checkbox_with_hidden_fallback_input_test() {
  assert parse_form_x(v.checkbox(), ["0", "1"]) == Ok(True)
}

// ================== from_decoder ===================

pub fn from_decoder_test() {
  let parser =
    v.from_decoder(decode.at(["id"], decode.int), -1, "Not a reference")
  assert parse_x(parser, "{\"x\":{\"id\":5}}") == Ok(5)
  assert parse_x(parser, "{\"x\":{}}") == x_error("Not a reference")
  assert parse_x(parser |> v.required("Required"), "{}") == x_error("Required")
}

// ================== required and optional ===================

pub fn required_test() {
  let parser = v.string() |> v.check(unreachable) |> v.required("Required")
  assert parse_x(parser, "{}") == x_error("Required")
  assert parse_x(parser, "{\"x\":null}") == x_error("Required")
  assert parse_x(parser, "{\"x\":\"\"}") == x_error("Required")
}

pub fn optional_test() {
  let parser = v.int("Not an int") |> v.optional
  assert parse_x(parser, "{}") == Ok(None)
  assert parse_x(parser, "{\"x\":null}") == Ok(None)
  assert parse_x(parser, "{\"x\":\"\"}") == Ok(None)
  assert parse_x(parser, "{\"x\":1}") == Ok(Some(1))
  assert parse_x(parser, "{\"x\":\"abc\"}") == x_error("Not an int")
}

pub fn optional_skips_checks_when_absent_test() {
  let parser = v.string() |> v.check(unreachable) |> v.optional
  assert parse_x(parser, "{}") == Ok(None)
}

// ================== check ===================

pub fn check_reports_first_failure_only_test() {
  let parser =
    v.string()
    |> v.check(is.string_min(5, "Too short"))
    |> v.check(unreachable)
  assert parse_x(parser, "{\"x\":\"a\"}") == x_error("Too short")
}

pub fn check_does_not_run_on_unparsed_value_test() {
  let parser = v.int("Not an int") |> v.check(unreachable)
  assert parse_x(parser, "{\"x\":\"abc\"}") == x_error("Not an int")
}

pub fn check_after_required_does_not_run_when_absent_test() {
  let parser = v.string() |> v.required("Required") |> v.check(unreachable)
  assert parse_x(parser, "{}") == x_error("Required")
}

// ================== list ===================

pub fn list_test() {
  let parser = v.list(v.int("Not an int"))
  assert parse_x(parser, "{\"x\":[1,\"2\"]}") == Ok([1, 2])
  assert parse_x(parser, "{\"x\":[]}") == Ok([])
  assert parse_x(parser, "{}") == Ok([])
  assert parse_x(parser, "{\"x\":1}") == x_error("Must be a list")
}

pub fn list_errors_have_index_test() {
  let parser =
    v.list(v.int("Not an int") |> v.check(is.int_min(1, "Too small")))
  assert parse_x(parser, "{\"x\":[1,0,\"a\"]}")
    == Error([
      ValidationError("x.1", "Too small"),
      ValidationError("x.2", "Not an int"),
    ])
}

pub fn list_from_repeated_form_keys_test() {
  let parser = v.list(v.string())
  assert parse_form_x(parser, ["a", "b", "c"]) == Ok(["a", "b", "c"])
  assert parse_form_x(parser, ["a"]) == Ok(["a"])
  assert parse_form_x(parser, ["", "a"]) == Ok(["a"])
  assert parse_form_x(parser, [""]) == Ok([])
  assert parse_form_x(parser, []) == Ok([])
  assert parse_form_x(parser |> v.required("Pick one"), [])
    == x_error("Pick one")
}

pub fn repeated_form_key_uses_last_value_test() {
  assert parse_form_x(v.string(), ["a", "b"]) == Ok("b")
}

// ================== field ===================

pub fn field_reports_every_field_test() {
  let parser = {
    use a <- v.field("a", v.string() |> v.required("A required"))
    use b <- v.field("b", v.int("B not an int"))
    use c <- v.field("c", v.string() |> v.required("C required"))
    v.success(#(a, b, c))
  }
  assert v.parse(parser, json("{\"b\":\"z\"}"), [])
    == Error([
      ValidationError("a", "A required"),
      ValidationError("b", "B not an int"),
      ValidationError("c", "C required"),
    ])
}

pub fn non_object_input_is_reported_once_test() {
  let parser = {
    use a <- v.field("a", v.string() |> v.required("A required"))
    use b <- v.field("b", v.string() |> v.optional)
    v.success(#(a, b))
  }
  let expected = Error([ValidationError("", "Must be an object")])
  assert v.parse(parser, json("null"), []) == expected
  assert v.parse(parser, json("\"a\""), []) == expected
  assert v.parse(parser, json("[]"), []) == expected
}

// ================== Nested objects ===================

type Address {
  Address(city: String, zip: Option(String))
}

fn address_parser() -> v.Parser(Address) {
  use city <- v.field("city", v.string() |> v.required("City required"))
  use zip <- v.field("zip", v.string() |> v.optional)
  v.success(Address(city:, zip:))
}

pub fn nested_object_test() {
  let parser = address_parser() |> v.required("Address required")
  assert parse_x(parser, "{\"x\":{\"city\":\"Cork\"}}")
    == Ok(Address("Cork", None))
  assert parse_x(parser, "{\"x\":{\"zip\":1}}")
    == Error([
      ValidationError("x.city", "City required"),
      ValidationError("x.zip", "Must be a string"),
    ])
  assert parse_x(parser, "{}") == x_error("Address required")
  assert parse_x(parser, "{\"x\":1}") == x_error("Must be an object")
}

pub fn list_of_objects_test() {
  let parser = v.list(address_parser())
  assert parse_x(parser, "{\"x\":[{\"city\":\"Cork\"},{},2]}")
    == Error([
      ValidationError("x.1.city", "City required"),
      ValidationError("x.2", "Must be an object"),
    ])
}

type Tree {
  Tree(name: String, children: List(Tree))
}

fn tree_parser() -> v.Parser(Tree) {
  use name <- v.field("name", v.string() |> v.required("Name required"))
  use children <- v.field("children", v.list(tree_parser()))
  v.success(Tree(name:, children:))
}

pub fn recursive_parser_test() {
  assert v.parse(
      tree_parser(),
      json("{\"name\":\"a\",\"children\":[{\"name\":\"b\"}]}"),
      [],
    )
    == Ok(Tree("a", [Tree("b", [])]))
  assert v.parse(tree_parser(), json("{\"children\":[{}]}"), [])
    == Error([
      ValidationError("name", "Name required"),
      ValidationError("children.0.name", "Name required"),
    ])
}

// ================== field_then ===================

fn contact_parser() -> v.Parser(String) {
  use _ <- v.field("id", v.int("Bad id"))
  use kind <- v.field_then("kind", v.string() |> v.required("Kind required"))
  case kind {
    "company" -> {
      use name <- v.field("company", v.string() |> v.required("No company"))
      v.success(name)
    }
    _ -> {
      use name <- v.field("person", v.string() |> v.required("No person"))
      v.success(name)
    }
  }
}

pub fn field_then_runs_the_chosen_branch_test() {
  assert v.parse_form(
      contact_parser(),
      [#("id", "1"), #("kind", "company"), #("company", "Acme")],
      [],
    )
    == Ok("Acme")
  assert v.parse_form(
      contact_parser(),
      [#("id", "1"), #("kind", "company")],
      [],
    )
    == Error([ValidationError("company", "No company")])
}

pub fn field_then_stops_on_failure_test() {
  assert v.parse_form(contact_parser(), [#("id", "z")], [])
    == Error([
      ValidationError("id", "Bad id"),
      ValidationError("kind", "Kind required"),
    ])
}

pub fn field_then_does_not_run_later_checks_on_failure_test() {
  let parser = {
    use a <- v.field_then("a", v.string() |> v.required("A required"))
    use b <- v.field("b", v.string() |> v.check(unreachable))
    v.success(#(a, b))
  }
  assert v.parse_form(parser, [#("b", "present")], [])
    == Error([ValidationError("a", "A required")])
}

// ================== validate ===================

fn pair_parser() -> v.Parser(#(String, String)) {
  use a <- v.field("a", v.string() |> v.required("A required"))
  use b <- v.field("b", v.string() |> v.required("B required"))
  v.success(#(a, b))
}

fn is_same(pair: #(String, String)) -> Result(Nil, String) {
  case pair.0 == pair.1 {
    True -> Ok(Nil)
    False -> Error("Must match")
  }
}

pub fn validate_test() {
  let validations = [v.validate("b", is_same)]
  assert v.parse_form(pair_parser(), [#("a", "1"), #("b", "1")], validations)
    == Ok(#("1", "1"))
  assert v.parse_form(pair_parser(), [#("a", "1"), #("b", "2")], validations)
    == Error([ValidationError("b", "Must match")])
}

pub fn validate_is_skipped_when_a_field_fails_test() {
  assert v.parse_form(pair_parser(), [#("b", "2")], [
      v.validate("b", unreachable),
    ])
    == Error([ValidationError("a", "A required")])
}

pub fn validate_reports_every_failure_test() {
  assert v.parse_form(pair_parser(), [#("a", "1"), #("b", "2")], [
      v.validate("a", fn(_) { Error("First") }),
      v.validate("b", fn(_) { Error("Second") }),
    ])
    == Error([ValidationError("a", "First"), ValidationError("b", "Second")])
}
