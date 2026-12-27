# Changelog

## Unreleased

- Added experimental `valguard/experimental` module, which parses and validates
  input in one pass. It takes `Dynamic` data (`parse`) or form values
  (`parse_form`) and returns the typed value, or a list of field errors. The
  existing valguard API is unchanged.
  - Value parsers: `string`, `string_or`, `int`, `float`, `bool`, `checkbox`,
    `list`, and `from_decoder` for custom types.
  - Modifiers: `required`, `optional`, `check`, `trim` and `try_map`.
  - `field` and `field_then` combine parsers into records, which can be nested.
    Nested errors have dotted keys, such as `address.city` or `tags.1`.
  - `check_field` checks rules that involve several fields. With `group`, those
    checks run even when unrelated fields fail.
- Added `valguard/experimental/validate` module with predicates for `check`:
  `string_not_empty`, `string_min`/`max`/`length`/`starts_with`/`ends_with`/
  `contains`, `email_is_valid`, `date_is_valid`, `uuid_v1`–`v5`, `uuid_v7`,
  `int_min`/`max`, `float_min`/`max`, `bool_true`/`false`, `list_min`/`max`.
- Fixed `email_is_valid` in `valguard/validate` accepting an email followed by a
  newline on Erlang
- Updated dependencies

## v0.7.1

- Updated dependencies

## v0.7.0

- Added validation functions for UUID v1, v2, v3, v4, v5, and v7

## v0.6.0

- **Breaking:** Removed `valguard/val` module
- **Breaking:** Moved validation functions from `valguard` to `valguard/validate`
- Added new string validation functions

## v0.5.0

- Validation functions in `valguard/val` have been deprecated in favour of functions in `valguard`
- Validation functions in `valguard` module now take both the value they are validating and an error message
to return if the validation fails

## v0.4.1

- Fixed validation message for `date_is_valid` referencing time instead of date

## v0.4.0

- Added `with_optional` function for handling validation of optional values.
Returns early with `Ok(Nil)` if value is `None`.

## v0.3.0

- Removed deprecated functions `single` and `wrap_result`

## v0.2.1

- Updated unit tests
- Added integration tests
- Deprecated function `wrap_result`

## v0.2.0

- Deprecated the function `single` in favour of `with`
- Added `float_required` function
- Updated `int_required` to access negative numbers

## v0.1.0

- The initial release
