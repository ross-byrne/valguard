import gleam/dynamic.{type Dynamic}
import gleam/dynamic/decode
import gleam/json
import gleam/option.{type Option, None, Some}
import gleam/string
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
  v.parse(only_x(parser), json(text))
}

/// Parse a form with a single field "x".
fn parse_form_x(parser: v.Parser(t), values: List(String)) {
  v.parse_form(only_x(parser), list_to_form(values))
}

fn only_x(parser: v.Parser(t)) -> v.Parser(t) {
  use x <- v.field("x", parser)
  v.success(x)
}

fn only_y(parser: v.Parser(t)) -> v.Parser(t) {
  use y <- v.field("y", parser)
  v.success(y)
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

pub fn trim_rejects_blank_text_when_required_first_test() {
  let parser = v.string() |> v.required("Required") |> v.trim
  assert parse_form_x(parser, ["  "]) == x_error("Required")
  assert parse_x(parser, "{\"x\":\"  \"}") == x_error("Required")
  assert parse_form_x(parser, [" a "]) == Ok("a")
}

pub fn blank_text_is_required_with_a_check_between_test() {
  let text = v.string() |> v.trim |> v.check(unreachable)
  assert parse_form_x(text |> v.required("Required"), ["  "])
    == x_error("Required")
  let number = v.int("Not an int") |> v.check(unreachable)
  assert parse_form_x(number |> v.required("Required"), ["  "])
    == x_error("Required")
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

pub fn float_rejects_misread_text_test() {
  let parser = v.float("Not a number")
  assert parse_form_x(parser, ["1,000"]) == x_error("Not a number")
  assert parse_form_x(parser, ["1,5"]) == x_error("Not a number")
  assert parse_form_x(parser, ["1.5\u{0000}junk"]) == x_error("Not a number")
}

pub fn float_rejects_numbers_out_of_range_test() {
  let parser = v.float("Not a number")
  let digits = string.repeat("9", 400)
  assert parse_form_x(parser, [digits]) == x_error("Not a number")
  assert parse_x(parser, "{\"x\":" <> digits <> "}") == x_error("Not a number")
  assert parse_form_x(parser, ["1.5e400"]) == x_error("Not a number")
}

pub fn blank_float_and_bool_are_absent_test() {
  let float = v.float("Not a number")
  assert parse_form_x(float |> v.required("Required"), [" "])
    == x_error("Required")
  assert parse_form_x(float |> v.optional, [" "]) == Ok(None)
  let bool = v.bool("Not a bool")
  assert parse_form_x(bool |> v.required("Required"), [" "])
    == x_error("Required")
  assert parse_form_x(bool |> v.optional, [" "]) == Ok(None)
}

pub fn float_accepts_browser_number_formats_test() {
  let parser = v.float("Not a number")
  assert parse_form_x(parser, [".5"]) == Ok(0.5)
  assert parse_form_x(parser, ["-.5"]) == Ok(-0.5)
  assert parse_form_x(parser, ["1e5"]) == Ok(100_000.0)
  assert parse_form_x(parser, ["1E+2"]) == Ok(100.0)
  assert parse_form_x(parser, ["-1.5e-1"]) == Ok(-0.15)
}

pub fn float_rejects_incomplete_numbers_test() {
  let parser = v.float("Not a number")
  let error = x_error("Not a number")
  assert parse_form_x(parser, ["."]) == error
  assert parse_form_x(parser, ["-"]) == error
  assert parse_form_x(parser, ["e5"]) == error
  assert parse_form_x(parser, ["1e"]) == error
  assert parse_form_x(parser, ["1e999"]) == error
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

pub fn from_decoder_on_whole_form_ignores_blank_values_test() {
  let parser = v.from_decoder(decode.at(["x"], decode.string), "", "Bad form")
  assert v.parse_form(parser, list_to_form(["a", ""])) == Ok("a")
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

pub fn optional_then_required_test() {
  let parser = v.int("Not an int") |> v.optional |> v.required("Required")
  assert parse_x(parser, "{}") == x_error("Required")
  assert parse_x(parser, "{\"x\":1}") == Ok(Some(1))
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

// ================== try_map ===================

type Plan {
  Free
  Pro
}

fn plan_parser() -> v.Parser(Plan) {
  use text <- v.try_map(v.string() |> v.trim, Free)
  case text {
    "free" -> Ok(Free)
    "pro" -> Ok(Pro)
    _ -> Error("Pick a plan")
  }
}

pub fn try_map_test() {
  assert parse_form_x(plan_parser(), [" pro "]) == Ok(Pro)
  assert parse_form_x(plan_parser(), ["gold"]) == x_error("Pick a plan")
  assert parse_x(plan_parser(), "{\"x\":1}") == x_error("Must be a string")
}

pub fn try_map_with_required_and_optional_test() {
  assert parse_form_x(plan_parser() |> v.required("Required"), [" "])
    == x_error("Required")
  assert parse_form_x(plan_parser() |> v.optional, [" "]) == Ok(None)
  assert parse_form_x(plan_parser() |> v.optional, ["pro"]) == Ok(Some(Pro))
}

pub fn try_map_does_not_run_after_a_failed_check_test() {
  let parser =
    v.string()
    |> v.check(is.string_min(5, "Too short"))
    |> v.try_map(0, fn(_) { panic as "convert should not have run" })
  assert parse_form_x(parser, ["a"]) == x_error("Too short")
}

pub fn check_after_try_map_does_not_see_placeholder_test() {
  let parser = plan_parser() |> v.check(unreachable)
  assert parse_form_x(parser, ["gold"]) == x_error("Pick a plan")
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
  assert v.parse(parser, json("{\"b\":\"z\"}"))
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
  assert v.parse(parser, json("null")) == expected
  assert v.parse(parser, json("\"a\"")) == expected
  assert v.parse(parser, json("[]")) == expected
}

pub fn value_that_failed_a_check_reaches_next_test() {
  let failing = v.string() |> v.check(fn(_) { Error("Bad") })
  // Shows the value that `next` received in the error for "y"
  let show = fn(value) { only_y(v.int("Received " <> value)) }
  let expected =
    Error([ValidationError("x", "Bad"), ValidationError("y", "Received a")])
  let form = [#("x", "a")]
  assert v.parse_form(v.field("x", failing, show), form) == expected
  assert v.parse_form(v.group(only_x(failing), show), form) == expected

  let stopping = {
    use x <- v.field_then("x", failing)
    assert x == "a"
    v.success(x)
  }
  assert v.parse_form(stopping, form) == x_error("Bad")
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

pub fn object_from_plain_form_value_test() {
  assert parse_form_x(address_parser(), ["Cork"])
    == x_error("Must be an object")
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
    )
    == Ok(Tree("a", [Tree("b", [])]))
  assert v.parse(tree_parser(), json("{\"children\":[{}]}"))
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
  assert v.parse_form(contact_parser(), [
      #("id", "1"),
      #("kind", "company"),
      #("company", "Acme"),
    ])
    == Ok("Acme")
  assert v.parse_form(contact_parser(), [#("id", "1"), #("kind", "company")])
    == Error([ValidationError("company", "No company")])
}

pub fn field_then_stops_on_failure_test() {
  assert v.parse_form(contact_parser(), [#("id", "z")])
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
  assert v.parse_form(parser, [#("b", "present")])
    == Error([ValidationError("a", "A required")])
}

// ================== check_field and group ===================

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

/// A group between two other fields.
fn grouped_parser() -> v.Parser(#(Int, #(String, String), Int)) {
  use first <- v.field("first", v.int("Bad first"))
  use pair <- v.group(pair_parser() |> v.check_field("b", is_same))
  use last <- v.field("last", v.int("Bad last"))
  v.success(#(first, pair, last))
}

pub fn check_field_test() {
  let parser = pair_parser() |> v.check_field("b", is_same)
  assert v.parse_form(parser, [#("a", "1"), #("b", "1")]) == Ok(#("1", "1"))
  assert v.parse_form(parser, [#("a", "1"), #("b", "2")])
    == Error([ValidationError("b", "Must match")])
}

pub fn check_field_is_skipped_when_a_field_fails_test() {
  let parser = pair_parser() |> v.check_field("b", unreachable)
  assert v.parse_form(parser, [#("b", "2")])
    == Error([ValidationError("a", "A required")])
}

pub fn check_field_in_nested_object_test() {
  let parser = v.list(pair_parser() |> v.check_field("b", is_same))
  assert parse_x(parser, "{\"x\":[{\"a\":\"1\",\"b\":\"2\"}]}")
    == Error([ValidationError("x.0.b", "Must match")])
}

pub fn group_test() {
  assert v.parse(
      grouped_parser(),
      json("{\"first\":1,\"a\":\"z\",\"b\":\"z\",\"last\":2}"),
    )
    == Ok(#(1, #("z", "z"), 2))
}

pub fn group_check_runs_when_other_fields_fail_test() {
  assert v.parse_form(grouped_parser(), [#("a", "1"), #("b", "2")])
    == Error([
      ValidationError("first", "Bad first"),
      ValidationError("b", "Must match"),
      ValidationError("last", "Bad last"),
    ])
}

pub fn group_check_is_skipped_when_its_own_fields_fail_test() {
  assert v.parse_form(grouped_parser(), [
      #("first", "1"),
      #("b", "2"),
      #("last", "2"),
    ])
    == Error([ValidationError("a", "A required")])
}

pub fn group_reports_non_object_input_once_test() {
  let parser = {
    use pair <- v.group(pair_parser())
    use c <- v.field("c", v.string())
    v.success(#(pair, c))
  }
  assert v.parse(parser, json("null"))
    == Error([ValidationError("", "Must be an object")])
}

/// Two groups that both read "b".
fn overlapping_parser() {
  let second = {
    use b <- v.field("b", v.string() |> v.required("B required"))
    use c <- v.field("c", v.string() |> v.required("C required"))
    v.success(#(b, c))
  }
  use first <- v.group(pair_parser() |> v.check_field("a", is_same))
  use second <- v.group(second |> v.check_field("c", is_same))
  v.success(#(first, second))
}

pub fn overlapping_groups_report_shared_field_once_test() {
  assert v.parse_form(overlapping_parser(), [])
    == Error([
      ValidationError("a", "A required"),
      ValidationError("b", "B required"),
      ValidationError("c", "C required"),
    ])
}

pub fn overlapping_groups_report_both_cross_field_rules_test() {
  assert v.parse_form(overlapping_parser(), [
      #("a", "1"),
      #("b", "2"),
      #("c", "3"),
    ])
    == Error([
      ValidationError("a", "Must match"),
      ValidationError("c", "Must match"),
    ])
}

pub fn groups_keep_every_error_without_a_field_test() {
  let parser = {
    use x <- v.group(only_x(v.string()) |> v.check(fn(_) { Error("Bad x") }))
    use y <- v.group(only_y(v.string()) |> v.check(fn(_) { Error("Bad y") }))
    v.success(#(x, y))
  }
  assert v.parse_form(parser, [#("x", "a"), #("y", "b")])
    == Error([ValidationError("", "Bad x"), ValidationError("", "Bad y")])
}
