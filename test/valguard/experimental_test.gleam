import gleam/bool
import gleam/dynamic.{type Dynamic}
import gleam/dynamic/decode
import gleam/int
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/string
import gleam/time/duration
import gleam/time/timestamp
import valguard.{type ValidationError, ValidationError}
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

/// Whole floats are written without a decimal point on JavaScript only.
fn is_javascript() -> Bool {
  json.to_string(json.float(1.0)) == "1"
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

pub fn string_or_test() {
  let parser = v.string_or("Must be text")
  assert parse_x(parser, "{\"x\":\"a\"}") == Ok("a")
  assert parse_x(parser, "{\"x\":1}") == x_error("Must be text")
  assert parse_x(parser, "{}") == x_error("Must be text")
  assert parse_x(parser |> v.required("Required"), "{}") == x_error("Required")
  assert parse_x(parser |> v.optional, "{}") == Ok(None)
  assert parse_x(parser |> v.trim, "{\"x\":\" a \"}") == Ok("a")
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
  assert parse_x(parser, "{\"x\":\" a \"}") == Ok("a")
  assert parse_x(parser |> v.optional, "{\"x\":\"  \"}") == Ok(None)
  assert parse_x(parser, "{\"x\":123}") == x_error("Must be a string")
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

pub fn trim_removes_the_same_characters_as_the_standard_library_test() {
  let parser = v.string() |> v.trim
  let each = [
    " ", "\t", "\n", "\u{000B}", "\f", "\r", "\r\n", "\u{0085}", "\u{200E}",
    "\u{200F}", "\u{2028}", "\u{2029}", "\u{00A0}", "\u{2003}", "\u{FEFF}",
    "\u{0000}", "👍",
  ]
  use space <- list.each(each)
  let text = space <> space <> "a" <> space <> "b" <> space <> space
  assert parse_form_x(parser, [text]) == Ok(string.trim(text))
}

/// Trimming used to take quadratic time on JavaScript: well over 10 seconds for
/// this text, instead of a few milliseconds.
pub fn long_run_of_whitespace_is_parsed_quickly_test() {
  let text = "a" <> string.repeat(" ", 100_000) <> "a"
  let start = timestamp.system_time()
  assert parse_form_x(v.string() |> v.trim |> v.required("Required"), [text])
    == Ok(text)
  assert parse_form_x(v.int("Not an int") |> v.optional, [text])
    == x_error("Not an int")
  let taken = timestamp.difference(start, timestamp.system_time())
  assert duration.compare(taken, duration.seconds(5)) == order.Lt
}

// ================== int ===================

pub fn int_test() {
  let parser = v.int("Not an int")
  assert parse_x(parser, "{\"x\":42}") == Ok(42)
  assert parse_x(parser, "{\"x\":\"42\"}") == Ok(42)
  assert parse_x(parser, "{\"x\":1.5}") == x_error("Not an int")
  assert parse_x(parser, "{\"x\":true}") == x_error("Not an int")
  assert parse_x(parser |> v.required("Required"), "{\"x\":\"  \"}")
    == x_error("Required")
  assert parse_x(parser |> v.optional, "{\"x\":\"  \"}") == Ok(None)
  assert parse_form_x(parser, [" 42 "]) == Ok(42)
  assert parse_form_x(parser, ["42.0"]) == x_error("Not an int")
  assert parse_form_x(parser, ["1e3"]) == x_error("Not an int")
  assert parse_form_x(parser, ["abc"]) == x_error("Not an int")
}

pub fn int_accepts_whole_json_floats_test() {
  let parser = v.int("Not an int")
  assert parse_x(parser, "{\"x\":42.0}") == Ok(42)
  assert parse_x(parser, "{\"x\":-42.0}") == Ok(-42)
  assert parse_x(parser, "{\"x\":0.0}") == Ok(0)
  assert parse_x(parser, "{\"x\":1.0e3}") == Ok(1000)
  assert parse_x(parser, "{\"x\":1e3}") == Ok(1000)
  assert parse_x(parser, "{\"x\":9007199254740991.0}")
    == Ok(9_007_199_254_740_991)
  assert parse_x(parser, "{\"x\":-9007199254740991.0}")
    == Ok(-9_007_199_254_740_991)
}

pub fn int_rejects_other_json_floats_test() {
  use number <- list.each([
    "42.5", "-0.5", "1.0e-3", "9007199254740992.0", "-9007199254740992.0",
    "9007199254740993.0", "-9007199254740993.0", "1.0e300",
  ])
  assert parse_x(v.int("Not an int"), "{\"x\":" <> number <> "}")
    == x_error("Not an int")
}

pub fn required_int_distinguishes_missing_from_malformed_test() {
  let parser = v.int("Not an int") |> v.required("Required")
  assert parse_form_x(parser, []) == x_error("Required")
  assert parse_form_x(parser, [""]) == x_error("Required")
  assert parse_form_x(parser, [" "]) == x_error("Required")
  assert parse_form_x(parser, ["abc"]) == x_error("Not an int")
}

pub fn int_accepts_the_whole_safe_range_test() {
  let parser = v.int("Not an int")
  let max = 9_007_199_254_740_991
  assert parse_form_x(parser, ["9007199254740991"]) == Ok(max)
  assert parse_form_x(parser, ["+0009007199254740991"]) == Ok(max)
  assert parse_form_x(parser, ["-9007199254740991"]) == Ok(-max)
  assert parse_x(parser, "{\"x\":9007199254740991}") == Ok(max)
  assert parse_x(parser, "{\"x\":-9007199254740991}") == Ok(-max)
}

pub fn int_is_never_rounded_test() {
  let parser =
    v.int("Not an int") |> v.try_map("", fn(x) { Ok(int.to_string(x)) })
  use digits <- list.each([
    "9007199254740992", "-9007199254740992", "9007199254740993",
    "-9007199254740993", "123456789012345678901234567890",
  ])
  let expected = case is_javascript() {
    True -> x_error("Not an int")
    False -> Ok(digits)
  }
  assert parse_form_x(parser, [digits]) == expected
  assert parse_x(parser, "{\"x\":" <> digits <> "}") == expected
}

// ================== float ===================

pub fn float_test() {
  let parser = v.float("Not a number")
  assert parse_x(parser, "{\"x\":3.5}") == Ok(3.5)
  assert parse_x(parser, "{\"x\":\" 3.5 \"}") == Ok(3.5)
  assert parse_x(parser, "{\"x\":true}") == x_error("Not a number")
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

/// The largest float, which is 2^1024 - 2^971.
const largest_float =
  "17976931348623157081452742373170435679807056752584499659891747680315"
  <> "72607800285387605895586327668781715404589535143824642343213268894641"
  <> "82768467546703537516986049910576551282076245490090389328944075868508"
  <> "45513394230458323690322294816580855933212334827479782620414472316873"
  <> "8177180919299881250404026184124858368"

/// 2^1024 - 2^970 - 1, the largest int that rounds down to the largest float.
const largest_rounded_down =
  "17976931348623158079372897140530341507993413271003782693617377898044"
  <> "49682927647509466490179775872070963302864166928879109465555478519404"
  <> "02630657488671505820681908902000708383676273854845817711531764475730"
  <> "27006985557136695962284291481986083493647529271907416844436551070434"
  <> "2711559699508093042880177904174497791"

/// 2^1024 - 2^970, the smallest int that is too big for a float.
const smallest_too_big =
  "17976931348623158079372897140530341507993413271003782693617377898044"
  <> "49682927647509466490179775872070963302864166928879109465555478519404"
  <> "02630657488671505820681908902000708383676273854845817711531764475730"
  <> "27006985557136695962284291481986083493647529271907416844436551070434"
  <> "2711559699508093042880177904174497792"

/// 2^1024.
const power_too_big =
  "17976931348623159077293051907890247336179769789423065727343008115773"
  <> "26758055009631327084773224075360211201138798713933576587897688144166"
  <> "22492847430639474124377767893424865485276302219601246094119453082952"
  <> "08500576883815068234246288147391311054082723716335051068458629823994"
  <> "7245938479716304835356329624224137216"

pub fn float_range_is_exact_for_whole_numbers_test() {
  let parser = v.float("Not a number")
  let max = 1.7976931348623157e308
  list.each([largest_float, largest_rounded_down], fn(digits) {
    assert parse_x(parser, "{\"x\":" <> digits <> "}") == Ok(max)
    assert parse_x(parser, "{\"x\":-" <> digits <> "}") == Ok(0.0 -. max)
    assert parse_form_x(parser, [digits]) == Ok(max)
    assert parse_form_x(parser, ["-" <> digits]) == Ok(0.0 -. max)
  })
  list.each([smallest_too_big, power_too_big], fn(digits) {
    let error = x_error("Not a number")
    assert parse_x(parser, "{\"x\":" <> digits <> "}") == error
    assert parse_x(parser, "{\"x\":-" <> digits <> "}") == error
    assert parse_form_x(parser, [digits]) == error
    assert parse_form_x(parser, ["-" <> digits]) == error
  })
}

/// Turning this int into text takes about 15 seconds on Erlang.
pub fn float_rejects_huge_whole_numbers_quickly_test() {
  let digits = string.repeat("9", 800_000)
  let positive = json("{\"x\":" <> digits <> "}")
  let negative = json("{\"x\":-" <> digits <> "}")
  let parser = only_x(v.float("Not a number"))
  let start = timestamp.system_time()
  assert v.parse(parser, positive) == x_error("Not a number")
  assert v.parse(parser, negative) == x_error("Not a number")
  let taken = timestamp.difference(start, timestamp.system_time())
  assert duration.compare(taken, duration.seconds(5)) == order.Lt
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
  assert parse_form_x(parser, ["+.5"]) == Ok(0.5)
  assert parse_form_x(parser, ["+3.5"]) == Ok(3.5)
  assert parse_form_x(parser, ["+10"]) == Ok(10.0)
  assert parse_form_x(parser, ["1e5"]) == Ok(100_000.0)
  assert parse_form_x(parser, ["1E+2"]) == Ok(100.0)
  assert parse_form_x(parser, ["-1.5e-1"]) == Ok(-0.15)
}

pub fn float_rejects_incomplete_numbers_test() {
  let parser = v.float("Not a number")
  let error = x_error("Not a number")
  assert parse_form_x(parser, ["."]) == error
  assert parse_form_x(parser, ["3."]) == error
  assert parse_form_x(parser, ["-"]) == error
  assert parse_form_x(parser, ["e5"]) == error
  assert parse_form_x(parser, ["1e"]) == error
  assert parse_form_x(parser, ["1e999"]) == error
  assert parse_form_x(parser, ["Infinity"]) == error
  assert parse_form_x(parser, ["-Infinity"]) == error
  assert parse_form_x(parser, ["NaN"]) == error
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
  assert parse_form_x(v.checkbox(), [""]) == Ok(False)
  assert parse_form_x(v.checkbox(), [" "]) == Ok(False)
  assert parse_x(v.checkbox(), "{\"x\":true}") == Ok(True)
  assert parse_x(v.checkbox(), "{\"x\":false}") == Ok(False)
  assert parse_x(v.checkbox(), "{}") == Ok(False)
  assert parse_x(v.checkbox(), "{\"x\":null}") == Ok(False)
  assert parse_x(v.checkbox(), "{\"x\":\"\"}") == Ok(False)
  assert parse_x(v.checkbox(), "{\"x\":\" \"}") == Ok(False)
  assert parse_x(v.checkbox(), "{\"x\":1}") == x_error("Must be true or false")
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

pub fn checkbox_does_not_depend_on_the_order_of_values_test() {
  assert parse_form_x(v.checkbox(), ["1", "0"]) == Ok(True)
  assert parse_form_x(v.checkbox(), ["on", " "]) == Ok(True)
  assert parse_form_x(v.checkbox(), ["0", "0"]) == Ok(False)
  let error = x_error("Must be true or false")
  assert parse_form_x(v.checkbox(), ["maybe", "1"]) == error
  assert parse_form_x(v.checkbox(), ["1", "maybe"]) == error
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

pub fn whitespace_does_not_replace_a_form_value_test() {
  assert parse_form_x(v.int("Bad") |> v.required("Required"), ["5", " "])
    == Ok(5)
  assert parse_form_x(v.int("Bad") |> v.optional, ["5", " "]) == Ok(Some(5))
  assert parse_form_x(v.float("Bad"), ["1.5", " "]) == Ok(1.5)
  assert parse_form_x(v.bool("Bad"), ["on", " "]) == Ok(True)
  let text = v.string() |> v.required("Required") |> v.trim
  assert parse_form_x(text, [" a ", " "]) == Ok("a")
  assert parse_form_x(plan_parser(), ["pro", " "]) == Ok(Pro)
}

pub fn whitespace_form_values_are_not_list_items_test() {
  let parser = v.list(v.string() |> v.trim)
  assert parse_form_x(parser, ["a", " ", "b"]) == Ok(["a", "b"])
  assert parse_form_x(parser, [" "]) == Ok([])
  assert parse_form_x(parser |> v.required("Pick one"), [" "])
    == x_error("Pick one")
  assert parse_form_x(v.list(v.int("Bad")), ["1", " "]) == Ok([1])
  assert parse_form_x(v.list(v.int("Bad")), ["1", "", " ", "bad", "2"])
    == Error([ValidationError("x.1", "Bad")])
}

pub fn whitespace_is_kept_without_trim_test() {
  assert parse_form_x(v.string(), ["a", " "]) == Ok(" ")
  assert parse_form_x(v.list(v.string()), ["a", " "]) == Ok(["a", " "])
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
}

pub fn field_then_does_not_call_next_on_failure_test() {
  let parser = {
    use _ <- v.field_then("x", v.string() |> v.check(fn(_) { Error("Bad") }))
    panic as "next should not have been called"
  }
  assert v.parse_form(parser, [#("x", "a")]) == x_error("Bad")
  assert v.parse_form(parser, []) == x_error("Must be a string")
  assert v.parse(parser, json("1"))
    == Error([ValidationError("", "Must be an object")])
}

const inherited_names = ["constructor", "toString", "valueOf", "__proto__"]

/// JavaScript objects have these even if the input does not.
pub fn inherited_javascript_properties_are_missing_test() {
  use name <- list.each(inherited_names)
  let data = json("{}")
  let optional = v.field(name, v.string() |> v.optional, v.success)
  let required = v.field(name, v.string() |> v.required("Required"), v.success)
  assert v.parse(optional, data) == Ok(None)
  assert v.parse(required, data) == Error([ValidationError(name, "Required")])
  assert v.parse_form(optional, []) == Ok(None)
}

pub fn fields_named_like_javascript_properties_test() {
  use name <- list.each(inherited_names)
  let parser = v.field(name, v.string(), v.success)
  let dict = dynamic.properties([#(dynamic.string(name), dynamic.string("a"))])
  assert v.parse(parser, json("{\"" <> name <> "\":\"a\"}")) == Ok("a")
  assert v.parse(parser, dict) == Ok("a")
  assert v.parse_form(parser, [#(name, "a")]) == Ok("a")
}

@external(javascript, "./experimental_test_ffi.mjs", "null_prototype_object")
fn null_prototype_object(name: String, value: String) -> Dynamic {
  dynamic.properties([#(dynamic.string(name), dynamic.string(value))])
}

@external(javascript, "./experimental_test_ffi.mjs", "js_map")
fn js_map(name: String, value: String) -> Dynamic {
  dynamic.properties([#(dynamic.string(name), dynamic.string(value))])
}

@external(javascript, "./experimental_test_ffi.mjs", "as_dynamic")
fn as_dynamic(_value: t) -> Dynamic {
  dynamic.nil()
}

@external(javascript, "./experimental_test_ffi.mjs", "non_plain_js_object")
fn non_plain_js_object(_kind: String) -> Dynamic {
  dynamic.bit_array(<<1, 2>>)
}

@external(javascript, "./experimental_test_ffi.mjs", "js_nan")
fn js_nan() -> Float {
  0.0
}

pub fn other_javascript_objects_test() {
  use to_object <- list.each([null_prototype_object, js_map])
  let parser = fn(name) { v.field(name, v.string() |> v.optional, v.success) }
  use name <- list.each(["x", ..inherited_names])
  assert v.parse(parser(name), to_object(name, "a")) == Ok(Some("a"))
  assert v.parse(parser(name), to_object("other", "a")) == Ok(None)
}

pub fn non_plain_objects_are_rejected_test() {
  let parser = v.field("city", v.string() |> v.optional, v.success)
  let expected = Error([ValidationError("", "Must be an object")])
  assert v.parse(parser, as_dynamic(None)) == expected
  assert v.parse(parser, as_dynamic(Some("Cork"))) == expected
  assert v.parse(parser, as_dynamic(Address("Cork", None))) == expected
  let kinds = ["date", "set", "weak_map", "regexp", "uint8_array", "error"]
  use kind <- list.each(kinds)
  assert v.parse(parser, non_plain_js_object(kind)) == expected
}

pub fn float_min_and_max_reject_nan_test() {
  case is_javascript() {
    False -> Nil
    True -> {
      let nan = js_nan()
      assert is.float_min(0.0, "Too small")(nan) == Error("Too small")
      assert is.float_max(0.0, "Too big")(nan) == Error("Too big")
    }
  }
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

pub fn optional_nested_object_test() {
  let parser = address_parser() |> v.optional
  assert parse_x(parser, "{}") == Ok(None)
  assert parse_x(parser, "{\"x\":null}") == Ok(None)
  assert parse_x(parser, "{\"x\":\"\"}") == Ok(None)
  assert parse_form_x(parser, []) == Ok(None)
  assert parse_x(parser, "{\"x\":{\"city\":\"Cork\"}}")
    == Ok(Some(Address("Cork", None)))
  assert parse_x(parser, "{\"x\":{}}")
    == Error([ValidationError("x.city", "City required")])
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

// ================== Deeply nested input ===================

const too_deep = "Must not be nested more than 64 levels deep"

/// A tree of `levels` objects. Each is in the "children" list of the one before,
/// so it is nested twice as many levels deep, less one if the last has no list.
fn tree_json(levels: Int, last: String) -> Dynamic {
  json(
    string.repeat("{\"name\":\"a\",\"children\":[", levels - 1)
    <> last
    <> string.repeat("]}", levels - 1),
  )
}

fn tree_depth(tree: Tree) -> Int {
  case tree.children {
    [child, ..] -> 1 + tree_depth(child)
    [] -> 1
  }
}

pub fn nesting_limit_test() {
  let assert Ok(tree) =
    v.parse(tree_parser(), tree_json(32, "{\"name\":\"b\"}"))
  assert tree_depth(tree) == 32
  // Exactly 64 levels: the last one is a list
  let last = "{\"name\":\"b\",\"children\":[]}"
  let assert Ok(tree) = v.parse(tree_parser(), tree_json(32, last))
  assert tree_depth(tree) == 32
  let key = string.repeat("children.0.", 31) <> "children.0"
  let error = Error([ValidationError(key, too_deep)])
  assert v.parse(tree_parser(), tree_json(33, "{\"name\":\"b\"}")) == error
  assert v.parse(tree_parser(), tree_json(5000, "{}")) == error
}

pub fn nested_values_that_are_not_objects_are_reported_as_usual_test() {
  // The value is inside 64 levels, but is not one itself
  let assert Error([error]) = v.parse(tree_parser(), tree_json(33, "1"))
  assert error.value == "Must be an object"
}

/// JSON objects nested in the field "of".
fn linked_json(levels: Int) -> Dynamic {
  json(
    string.repeat("{\"kind\":\"a\",\"of\":", levels - 1)
    <> "{\"kind\":\"a\"}"
    <> string.repeat("}", levels - 1),
  )
}

fn linked_parser(
  modify: fn(v.Parser(Int)) -> v.Parser(Option(Int)),
) -> v.Parser(Int) {
  use _ <- v.field_then("kind", v.string())
  use of <- v.field("of", modify(linked_parser(modify)))
  v.success(1 + option.unwrap(of, 0))
}

fn pass(_value: t) -> Result(Nil, String) {
  Ok(Nil)
}

pub fn nesting_limit_with_modifiers_test() {
  let modifiers = [
    v.optional,
    fn(parser) { v.optional(parser) |> v.check(pass) },
    fn(parser) { v.group(parser, v.success) |> v.check(pass) |> v.optional },
    fn(parser) {
      v.group(
        v.group(parser |> v.check_field("kind", pass), v.success),
        v.success,
      )
      |> v.required("Required")
      |> v.optional
      |> v.try_map(None, Ok)
    },
  ]
  use modify <- list.each(modifiers)
  let parser = linked_parser(modify)
  assert v.parse(parser, linked_json(63)) == Ok(63)
  assert v.parse(parser, linked_json(64)) == Ok(64)
  let key = string.repeat("of.", 63) <> "of"
  let error = Error([ValidationError(key, too_deep)])
  assert v.parse(parser, linked_json(65)) == error
  assert v.parse(parser, linked_json(5000)) == error
}

pub fn parsing_stops_at_input_that_is_nested_too_deeply_test() {
  let parser = {
    use _ <- v.field("before", v.int("Bad before"))
    use _ <- v.field("trees", v.list(tree_parser()))
    use _ <- v.field("after", v.string() |> v.check(unreachable))
    v.success(Nil)
  }
  let deep = string.repeat("{\"name\":\"a\",\"children\":[", 60)
  let data =
    "{\"after\":\"a\",\"trees\":[{},"
    <> deep
    <> string.repeat("]}", 60)
    <> ",{}]}"
  let assert Error([before, first_tree, deep]) = v.parse(parser, json(data))
  assert before == ValidationError("before", "Bad before")
  assert first_tree == ValidationError("trees.0.name", "Name required")
  assert deep.value == too_deep
}

pub fn deep_input_that_is_not_parsed_is_ignored_test() {
  let deep = string.repeat("[", 500) <> string.repeat("]", 500)
  let data = json("{\"x\":\"a\",\"other\":" <> deep <> "}")
  assert v.parse(only_x(v.string()), data) == Ok("a")
}

pub fn long_lists_are_not_nested_test() {
  let items = string.repeat("{\"name\":\"a\"},", 20_000) <> "{\"name\":\"a\"}"
  let assert Ok(trees) =
    parse_x(v.list(tree_parser()), "{\"x\":[" <> items <> "]}")
  assert list.length(trees) == 20_001
}

fn many_fields_parser(count: Int, sum: Int) -> v.Parser(Int) {
  use <- bool.guard(count == 0, v.success(sum))
  use value <- v.field("f" <> int.to_string(count), v.int("Bad"))
  many_fields_parser(count - 1, sum + value)
}

pub fn many_fields_are_not_nested_test() {
  let count = 20_000
  let form =
    list.repeat(Nil, count)
    |> list.index_map(fn(_, index) { #("f" <> int.to_string(index + 1), "1") })
  assert v.parse_form(many_fields_parser(count, 0), form) == Ok(count)
  let assert Error(errors) = v.parse_form(many_fields_parser(count, 0), [])
  assert list.length(errors) == count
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

pub fn fields_after_an_object_with_field_then_are_checked_test() {
  let parser = {
    use x <- v.field("x", contact_parser() |> v.required("Required"))
    use y <- v.field("y", v.int("Bad y"))
    v.success(#(x, y))
  }
  let y_error = ValidationError("y", "Bad y")
  assert v.parse(parser, json("{}"))
    == Error([ValidationError("x", "Required"), y_error])
  assert v.parse(parser, json("{\"x\":1}"))
    == Error([ValidationError("x", "Must be an object"), y_error])
  assert v.parse(parser, json("{\"x\":{\"id\":1}}"))
    == Error([ValidationError("x.kind", "Kind required"), y_error])
}

/// An object with `length` chained `field_then` calls and a final field.
fn chain_parser(length: Int) -> v.Parser(String) {
  case length {
    0 -> v.field("end", v.string(), v.success)
    _ -> {
      use _ <- v.field_then("f" <> int.to_string(length), v.string())
      chain_parser(length - 1)
    }
  }
}

/// Parse an object with a required "x" that is missing, and a bad "y".
fn keys_after_missing_x(parser: v.Parser(t)) -> List(String) {
  let parser = {
    use x <- v.field("x", parser |> v.required("Required"))
    use y <- v.field("y", v.int("Bad y"))
    v.success(#(x, y))
  }
  v.parse(parser, json("{}")) |> error_keys
}

pub fn fields_after_a_long_field_then_chain_are_checked_test() {
  use length <- list.each([19, 20, 21, 900])
  assert keys_after_missing_x(chain_parser(length)) == ["x", "y"]
}

/// Asks for another field of the same object until one says to stop.
fn endless_chain_parser(index: Int) -> v.Parser(Int) {
  use stop <- v.field_then("f" <> int.to_string(index), v.checkbox())
  case stop {
    True -> v.success(index)
    False -> endless_chain_parser(index + 1)
  }
}

pub fn endless_field_then_chain_stops_on_failure_test() {
  assert v.parse_form(endless_chain_parser(0), [#("f2", "on")]) == Ok(2)
  assert keys_after_missing_x(endless_chain_parser(0)) == ["x"]
}

/// Its placeholder is a tree with two branches at each of `depth` levels.
fn branching_parser(depth: Int) -> v.Parser(Int) {
  case depth {
    0 -> v.field("leaf", v.int("Bad leaf"), v.success)
    _ -> {
      use left <- v.field("left", branching_parser(depth - 1))
      use right <- v.field("right", branching_parser(depth - 1))
      v.success(left + right)
    }
  }
}

/// Both branches need the same parser again, after some that end.
fn endless_branching_parser() -> v.Parser(Int) {
  use _ <- v.field_then("kind", v.string())
  use small <- v.field("small", branching_parser(3))
  use left <- v.field("left", endless_branching_parser())
  use right <- v.field("right", endless_branching_parser())
  v.success(small + left + right)
}

pub fn branching_placeholders_take_limited_work_test() {
  assert keys_after_missing_x(branching_parser(3)) == ["x", "y"]
  assert keys_after_missing_x(endless_branching_parser()) == ["x"]
  // Over 100,000 objects, but few levels: stopped by the limit on steps
  assert keys_after_missing_x(branching_parser(17)) == ["x"]
  // Over a billion objects: stopped by the limit on levels
  assert keys_after_missing_x(branching_parser(30)) == ["x"]
}

type Expr {
  Lit(Int)
  Neg(Expr)
  Add(Expr, Expr)
}

/// Has no finite placeholder: the branch for `""` needs another expression.
fn expr_parser() -> v.Parser(Expr) {
  use kind <- v.field_then("kind", v.string() |> v.required("Kind required"))
  case kind {
    "lit" -> {
      use value <- v.field("value", v.int("Bad value"))
      v.success(Lit(value))
    }
    "add" -> {
      use left <- v.field("left", expr_parser())
      use right <- v.field("right", expr_parser())
      v.success(Add(left, right))
    }
    _ -> {
      use of <- v.field("of", expr_parser())
      v.success(Neg(of))
    }
  }
}

pub fn recursive_field_then_test() {
  assert v.parse(
      expr_parser(),
      json("{\"kind\":\"neg\",\"of\":{\"kind\":\"lit\",\"value\":1}}"),
    )
    == Ok(Neg(Lit(1)))
}

pub fn recursive_field_then_stops_on_failure_test() {
  let parser = expr_parser()
  assert v.parse_form(parser, [])
    == Error([ValidationError("kind", "Kind required")])
  assert v.parse(parser, json("[]"))
    == Error([ValidationError("", "Must be an object")])
  assert v.parse_form(parser, [#("kind", "neg")])
    == Error([ValidationError("of", "Must be an object")])
  assert parse_x(parser, "{\"x\":{\"kind\":\"neg\",\"of\":{}}}")
    == Error([ValidationError("x.of.kind", "Kind required")])
  assert v.parse_form(v.group(parser, v.success), [])
    == Error([ValidationError("kind", "Kind required")])
}

pub fn fields_after_a_recursive_field_test() {
  let add = fn(left, right) {
    v.parse(
      expr_parser(),
      json(
        "{\"kind\":\"add\",\"left\":" <> left <> ",\"right\":" <> right <> "}",
      ),
    )
  }
  // "left" still has a value here, so "right" is checked
  assert add("{\"kind\":\"lit\"}", "{}") |> error_keys
    == ["left.value", "right.kind"]
  // There is nothing to give `next`, so "right" is not checked
  assert add("{}", "{}") |> error_keys == ["left.kind"]
}

fn error_keys(result: Result(t, List(ValidationError))) -> List(String) {
  let assert Error(errors) = result
  list.map(errors, fn(error) { error.key })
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

pub fn each_check_field_reports_when_in_its_own_group_test() {
  let rule = fn(name) {
    v.field(name, v.string(), v.success)
    |> v.check_field(name, fn(_) { Error("Bad " <> name) })
  }
  let grouped = {
    use a <- v.group(rule("a"))
    use b <- v.group(rule("b"))
    v.success(#(a, b))
  }
  let chained =
    v.success(Nil)
    |> v.check_field("a", fn(_) { Error("Bad a") })
    |> v.check_field("b", fn(_) { Error("Bad b") })
  let values = [#("a", "1"), #("b", "2")]
  assert v.parse_form(grouped, values)
    == Error([ValidationError("a", "Bad a"), ValidationError("b", "Bad b")])
  assert v.parse_form(chained, values) == Error([ValidationError("a", "Bad a")])
}
