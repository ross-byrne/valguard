# valguard

[![Package Version](https://img.shields.io/hexpm/v/valguard)](https://hex.pm/packages/valguard)
[![Hex Docs](https://img.shields.io/badge/hex-docs-ffaff3)](https://hexdocs.pm/valguard/)

A Gleam validation library for form and api endpoint validation. Currently a work-in-progress.
Better documentation and examples Coming Soon™.

## Examples

An example of validating a login form:

```gleam
import valguard.{type ValidationError}
import valguard/validate as v

/// Your custom validation error type that wraps valguard error type
pub type Errors {
  ErrorValidatingParams(List(ValidationError))
}

/// Your login endpoint params
type LoginParams {
  LoginParams(email: String, password: String)
}

// your code here...

/// Validates login params, where `ErrorValidatingParams` is your own validation error type.
///
/// Function returns a result with a list of validation errors. These errors
/// can be used to build a map of key value pairs, where the keys is the param name and value
/// is the validation error message.
fn validate_params(params: LoginParams) -> Result(Nil, Errors) {
  [
    valguard.with("email", params.email, [
      v.string_required(_, "This field is required"),
      v.email_is_valid(_, "Email address is not valid"),
    ]
    ),
    valguard.with("password", params.password, [
      v.string_required(_, "This field is required"),
    ]),
  ]
  |> valguard.collect_errors
  |> valguard.prepare_with(ErrorValidatingParams)
}
```

### Parsing and validating together (experimental)

`valguard/experimental` parses raw input and validates it in one pass, returning
either the typed value or a list of field errors. Its API may still change.

```gleam
import gleam/option.{type Option}
import valguard/experimental as v
import valguard/experimental/validate as is

type SignupParams {
  SignupParams(email: String, age: Option(Int))
}

fn signup_parser() -> v.Parser(SignupParams) {
  use email <- v.field(
    "email",
    v.string()
      |> v.check(is.email_is_valid("Email address is not valid"))
      |> v.required("This field is required"),
  )
  use age <- v.field(
    "age",
    v.int("Must be a whole number")
      |> v.check(is.int_min(18, "Must be 18 or over"))
      |> v.optional,
  )
  v.success(SignupParams(email:, age:))
}

// Form values, such as Wisp's `FormData.values`
v.parse_form(signup_parser(), values)

// Or a decoded JSON body
v.parse(signup_parser(), json)
```

For rules that involve several fields, `group` those fields and add a
`check_field`. The check runs once they pass, even if other fields fail:

```gleam
fn new_password_parser() -> v.Parser(#(String, String)) {
  {
    use password <- v.field("password", v.string() |> v.required("Required"))
    use confirm <- v.field("confirm", v.string() |> v.required("Required"))
    v.success(#(password, confirm))
  }
  |> v.check_field("confirm", fn(passwords) {
    case passwords.0 == passwords.1 {
      True -> Ok(Nil)
      False -> Error("Passwords must match")
    }
  })
}

// In the form's parser:
use #(password, confirm) <- v.group(new_password_parser())
```

## Goals

- Perform exhaustive param validation for good form validation UX. Don't just stop on the first error
- Reduce repetitive boilerplate when trying to validate endpoint params
- Look and feel nice to use

## Motivation

After building a sizeable backend api in gleam, I found I was writing a lot of boilerplate code
to validate my endpoint params for each of my APIs. There are existing libraries for this but
I personally wasn't a fan of their API, so I started to build my own internally.
The main goal was to enforce param validation and customise the per-field validation errors
that get returned to the client. This allows for a nice form validation UX but can also be used
generally to enforce arbitrary requirements on params submitted to your endpoints.

## Development

```sh
mise up     # Install dependencies

gleam run   # Run the project
gleam test  # Run the tests
```
