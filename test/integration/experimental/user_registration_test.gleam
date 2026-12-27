//// Integration test mirroring user_registeration_test.gleam against the
//// experimental parse + validate pipeline. Demonstrates per-field validation
//// plus cross-field validation (passwords_match) in a single parser.

import gleam/dynamic
import gleam/result
import integration/experimental/shared/fixtures
import valguard.{type ValidationError, ValidationError}
import valguard/experimental as ve
import valguard/experimental/validate as ev

// ================== Test setup ===================

type RegisterParams {
  RegisterParams(
    first_name: String,
    last_name: String,
    email: String,
    password: String,
    confirm_password: String,
  )
}

type Errors {
  ErrorValidatingParams(List(ValidationError))
}

fn register_parser() -> ve.Parser(RegisterParams) {
  let required = "This field is required"
  use first_name <- ve.field("first_name", ve.string() |> ve.required(required))
  use last_name <- ve.field("last_name", ve.string() |> ve.required(required))
  use email <- ve.field(
    "email",
    ve.string()
      |> ve.check(ev.email_is_valid("Email address is not valid"))
      |> ve.required(required),
  )
  use #(password, confirm_password) <- ve.group(new_password_parser())
  ve.success(RegisterParams(
    first_name,
    last_name,
    email,
    password,
    confirm_password,
  ))
}

/// Grouped so that the match check runs whenever both passwords are valid,
/// even if other fields in the form are not.
fn new_password_parser() -> ve.Parser(#(String, String)) {
  let required = "This field is required"
  {
    use password <- ve.field(
      "password",
      ve.string()
        |> ve.check(ev.string_min(
          8,
          "Password must be a minimum of 8 characters",
        ))
        |> ve.required(required),
    )
    use confirm_password <- ve.field(
      "confirm_password",
      ve.string() |> ve.required(required),
    )
    ve.success(#(password, confirm_password))
  }
  |> ve.check_field("confirm_password", fn(passwords) {
    case passwords.0 == passwords.1 {
      True -> Ok(Nil)
      False -> Error("Password & Confirm Password must match")
    }
  })
}

fn validate_params(data: dynamic.Dynamic) -> Result(RegisterParams, Errors) {
  ve.parse(register_parser(), data)
  |> result.map_error(ErrorValidatingParams)
}

fn payload(
  first_name: String,
  last_name: String,
  email: String,
  password: String,
  confirm_password: String,
) -> dynamic.Dynamic {
  dynamic.properties([
    #(dynamic.string("first_name"), dynamic.string(first_name)),
    #(dynamic.string("last_name"), dynamic.string(last_name)),
    #(dynamic.string("email"), dynamic.string(email)),
    #(dynamic.string("password"), dynamic.string(password)),
    #(dynamic.string("confirm_password"), dynamic.string(confirm_password)),
  ])
}

// ================== Tests ===================

pub fn register_form_validates_successfully_test() {
  let data =
    payload("Jim", "Bean", "testing@test.com", "qwerty123", "qwerty123")

  let result = validate_params(data)
  assert result
    == Ok(RegisterParams(
      first_name: "Jim",
      last_name: "Bean",
      email: "testing@test.com",
      password: "qwerty123",
      confirm_password: "qwerty123",
    ))
}

pub fn register_form_is_missing_fields_test() {
  let data = payload("", "", "", "", "")

  let actual = validate_params(data)
  let expected =
    Error(
      ErrorValidatingParams([
        ValidationError(key: "first_name", value: "This field is required"),
        ValidationError(key: "last_name", value: "This field is required"),
        ValidationError(key: "email", value: "This field is required"),
        ValidationError(key: "password", value: "This field is required"),
        ValidationError(
          key: "confirm_password",
          value: "This field is required",
        ),
      ]),
    )

  assert actual == expected
}

pub fn register_form_password_is_too_short_test() {
  let data = payload("Jim", "Bean", "test@test.com", "qwe", "qwe")

  let actual = validate_params(data)
  let expected =
    Error(
      ErrorValidatingParams([
        ValidationError(
          key: "password",
          value: "Password must be a minimum of 8 characters",
        ),
      ]),
    )

  assert actual == expected
}

pub fn register_form_passwords_dont_match_test() {
  let data = payload("Jim", "Bean", "test@test.com", "qwerty123", "asdfgh1235")

  let actual = validate_params(data)
  let expected =
    Error(
      ErrorValidatingParams([
        ValidationError(
          key: "confirm_password",
          value: "Password & Confirm Password must match",
        ),
      ]),
    )

  assert actual == expected
}

pub fn register_form_mismatch_is_reported_alongside_other_errors_test() {
  let data = payload("", "Bean", "not-an-email", "qwerty123", "asdfgh1235")

  let actual = validate_params(data)
  let expected =
    Error(
      ErrorValidatingParams([
        ValidationError(key: "first_name", value: "This field is required"),
        ValidationError(key: "email", value: "Email address is not valid"),
        ValidationError(
          key: "confirm_password",
          value: "Password & Confirm Password must match",
        ),
      ]),
    )

  assert actual == expected
}

// The match check does not run when either password is missing, so it never
// compares placeholder values.
pub fn register_form_match_check_skipped_when_password_missing_test() {
  let data = payload("Jim", "Bean", "test@test.com", "", "qwerty123")

  let actual = validate_params(data)
  let expected =
    Error(
      ErrorValidatingParams([
        ValidationError(key: "password", value: "This field is required"),
      ]),
    )

  assert actual == expected
}

// ================== Native form-data via parse_form ===================

fn form_payload(
  first_name: String,
  last_name: String,
  email: String,
  password: String,
  confirm_password: String,
) -> List(#(String, String)) {
  [
    #("first_name", first_name),
    #("last_name", last_name),
    #("email", email),
    #("password", password),
    #("confirm_password", confirm_password),
  ]
}

fn validate_form_params(
  values: List(#(String, String)),
) -> Result(RegisterParams, Errors) {
  ve.parse_form(register_parser(), values)
  |> result.map_error(ErrorValidatingParams)
}

pub fn parse_form_registration_validates_successfully_test() {
  let values =
    form_payload("Jim", "Bean", "testing@test.com", "qwerty123", "qwerty123")

  let actual = validate_form_params(values)
  assert actual
    == Ok(RegisterParams(
      first_name: "Jim",
      last_name: "Bean",
      email: "testing@test.com",
      password: "qwerty123",
      confirm_password: "qwerty123",
    ))
}

pub fn parse_form_registration_accumulates_field_errors_test() {
  let values = form_payload("", "Bean", "not-an-email", "qwe", "qwe")

  let actual = validate_form_params(values)
  let expected =
    Error(
      ErrorValidatingParams([
        ValidationError(key: "first_name", value: "This field is required"),
        ValidationError(key: "email", value: "Email address is not valid"),
        ValidationError(
          key: "password",
          value: "Password must be a minimum of 8 characters",
        ),
      ]),
    )

  assert actual == expected
}

// ================== End-to-end with a JSON fixture ===================

pub fn json_registration_validates_successfully_test() {
  let data = fixtures.load("valid_registration.json")

  let actual = validate_params(data)
  assert actual
    == Ok(RegisterParams(
      first_name: "Jim",
      last_name: "Bean",
      email: "testing@test.com",
      password: "qwerty123",
      confirm_password: "qwerty123",
    ))
}

pub fn json_registration_returns_validation_errors_test() {
  let data = fixtures.load("invalid_registration.json")

  let actual = validate_params(data)
  let expected =
    Error(
      ErrorValidatingParams([
        ValidationError(key: "first_name", value: "This field is required"),
        ValidationError(key: "email", value: "Email address is not valid"),
        ValidationError(
          key: "password",
          value: "Password must be a minimum of 8 characters",
        ),
      ]),
    )

  assert actual == expected
}
