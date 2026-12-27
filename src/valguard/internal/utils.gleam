import gleam/option.{None, Some}
import youid/uuid

/// Regex for validating emails. Used by HTML5 email input type
///
/// See spec: https://html.spec.whatwg.org/multipage/input.html#valid-e-mail-address
///
/// Ends with a lookahead because `$` also matches before a final newline on
/// Erlang
pub const email_regex_pattern: String =
  "^[a-zA-Z0-9.!#$%&'*+\\/=?^_`{|}~-]+@[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?(?:\\.[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?)*(?![\\s\\S])"

/// returns Some(a) in a callback or returns b
pub fn some_or(
  option: option.Option(a),
  return return: b,
  apply fun: fn(a) -> b,
) -> b {
  case option {
    None -> return
    Some(value) -> fun(value)
  }
}

/// Checks if a string is a specific uuid version
pub fn check_uuid_version(value: String, ver: uuid.Version) -> Bool {
  case uuid.from_string(value) {
    Error(_) -> False
    Ok(uuid) -> uuid.version(uuid) == ver
  }
}
