//// Experimental: predicates for use with `check` from
//// `valguard/experimental`.
////
//// Each function takes the parameters for the check and the message to report,
//// and returns a `Predicate(t)`:
////
//// ```gleam
//// v.string()
//// |> v.check(is.email_is_valid("Email is not valid"))
//// |> v.required("Email is required")
//// ```

import gleam/regexp
import gleam/result
import gleam/string
import gleam/time/timestamp
import valguard/experimental.{type Predicate}

// Ends with a lookahead because `$` also matches before a final newline on
// Erlang.
const email_regex_pattern: String =
  "^[a-zA-Z0-9.!#$%&'*+\\/=?^_`{|}~-]+@[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?(?:\\.[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?)*(?![\\s\\S])"

// ================== String predicates ===================

/// Fails if the string is empty.
pub fn string_not_empty(message: String) -> Predicate(String) {
  fn(value: String) -> Result(Nil, String) {
    case string.is_empty(value) {
      True -> Error(message)
      False -> Ok(Nil)
    }
  }
}

/// Fails if the string is shorter than `min` characters.
pub fn string_min(min: Int, message: String) -> Predicate(String) {
  fn(value: String) -> Result(Nil, String) {
    case string.length(value) < min {
      True -> Error(message)
      False -> Ok(Nil)
    }
  }
}

/// Fails if the string is longer than `max` characters.
pub fn string_max(max: Int, message: String) -> Predicate(String) {
  fn(value: String) -> Result(Nil, String) {
    case string.length(value) > max {
      True -> Error(message)
      False -> Ok(Nil)
    }
  }
}

/// Fails if the string is not exactly `len` characters long.
pub fn string_length(len: Int, message: String) -> Predicate(String) {
  fn(value: String) -> Result(Nil, String) {
    case string.length(value) == len {
      True -> Ok(Nil)
      False -> Error(message)
    }
  }
}

/// Fails if the string does not start with `prefix`.
pub fn string_starts_with(
  prefix: String,
  message: String,
) -> Predicate(String) {
  fn(value: String) -> Result(Nil, String) {
    case string.starts_with(value, prefix) {
      True -> Ok(Nil)
      False -> Error(message)
    }
  }
}

/// Fails if the string does not end with `suffix`.
pub fn string_ends_with(suffix: String, message: String) -> Predicate(String) {
  fn(value: String) -> Result(Nil, String) {
    case string.ends_with(value, suffix) {
      True -> Ok(Nil)
      False -> Error(message)
    }
  }
}

/// Fails if the string does not contain `substring`.
pub fn string_contains(
  substring: String,
  message: String,
) -> Predicate(String) {
  fn(value: String) -> Result(Nil, String) {
    case string.contains(value, substring) {
      True -> Ok(Nil)
      False -> Error(message)
    }
  }
}

// ================== Format predicates ===================

/// Fails if the string is not a valid email address.
pub fn email_is_valid(message: String) -> Predicate(String) {
  fn(value: String) -> Result(Nil, String) {
    check_regex(value, email_regex_pattern, message)
  }
}

/// Fails if the string is not a valid RFC3339 date/time.
pub fn date_is_valid(message: String) -> Predicate(String) {
  fn(value: String) -> Result(Nil, String) {
    case timestamp.parse_rfc3339(value) {
      Ok(_) -> Ok(Nil)
      Error(_) -> Error(message)
    }
  }
}

/// Fails if the string is not a valid UUID v1, written as 32 hex digits in
/// groups of 8-4-4-4-12.
pub fn uuid_v1(message: String) -> Predicate(String) {
  fn(value: String) -> Result(Nil, String) {
    check_uuid_version(value, "1", message)
  }
}

/// Fails if the string is not a valid UUID v2, written as 32 hex digits in
/// groups of 8-4-4-4-12.
pub fn uuid_v2(message: String) -> Predicate(String) {
  fn(value: String) -> Result(Nil, String) {
    check_uuid_version(value, "2", message)
  }
}

/// Fails if the string is not a valid UUID v3, written as 32 hex digits in
/// groups of 8-4-4-4-12.
pub fn uuid_v3(message: String) -> Predicate(String) {
  fn(value: String) -> Result(Nil, String) {
    check_uuid_version(value, "3", message)
  }
}

/// Fails if the string is not a valid UUID v4, written as 32 hex digits in
/// groups of 8-4-4-4-12.
pub fn uuid_v4(message: String) -> Predicate(String) {
  fn(value: String) -> Result(Nil, String) {
    check_uuid_version(value, "4", message)
  }
}

/// Fails if the string is not a valid UUID v5, written as 32 hex digits in
/// groups of 8-4-4-4-12.
pub fn uuid_v5(message: String) -> Predicate(String) {
  fn(value: String) -> Result(Nil, String) {
    check_uuid_version(value, "5", message)
  }
}

/// Fails if the string is not a valid UUID v7, written as 32 hex digits in
/// groups of 8-4-4-4-12.
pub fn uuid_v7(message: String) -> Predicate(String) {
  fn(value: String) -> Result(Nil, String) {
    check_uuid_version(value, "7", message)
  }
}

// ================== Int predicates ===================

/// Fails if the int is less than `min`.
pub fn int_min(min: Int, message: String) -> Predicate(Int) {
  fn(value: Int) -> Result(Nil, String) {
    case value < min {
      True -> Error(message)
      False -> Ok(Nil)
    }
  }
}

/// Fails if the int is greater than `max`.
pub fn int_max(max: Int, message: String) -> Predicate(Int) {
  fn(value: Int) -> Result(Nil, String) {
    case value > max {
      True -> Error(message)
      False -> Ok(Nil)
    }
  }
}

// ================== Float predicates ===================

/// Fails if the float is less than `min`.
pub fn float_min(min: Float, message: String) -> Predicate(Float) {
  fn(value: Float) -> Result(Nil, String) {
    case value <. min {
      True -> Error(message)
      False -> Ok(Nil)
    }
  }
}

/// Fails if the float is greater than `max`.
pub fn float_max(max: Float, message: String) -> Predicate(Float) {
  fn(value: Float) -> Result(Nil, String) {
    case value >. max {
      True -> Error(message)
      False -> Ok(Nil)
    }
  }
}

// ================== Bool predicates ===================

/// Fails if the bool is not `True`.
pub fn bool_true(message: String) -> Predicate(Bool) {
  fn(value: Bool) -> Result(Nil, String) {
    case value {
      True -> Ok(Nil)
      False -> Error(message)
    }
  }
}

/// Fails if the bool is not `False`.
pub fn bool_false(message: String) -> Predicate(Bool) {
  fn(value: Bool) -> Result(Nil, String) {
    case value {
      False -> Ok(Nil)
      True -> Error(message)
    }
  }
}

// ================== Internal ===================

/// Matches the text itself because `uuid.from_string` ignores where the dashes
/// are, and accepts a `urn:uuid:` prefix. The fourth group starts with the
/// variant, which is the same for all of these versions.
fn check_uuid_version(
  value: String,
  version: String,
  message: String,
) -> Result(Nil, String) {
  let pattern =
    "^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-"
    <> version
    <> "[0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}(?![\\s\\S])"
  check_regex(value, pattern, message)
}

fn check_regex(
  value: String,
  pattern: String,
  message: String,
) -> Result(Nil, String) {
  use re <- result.try(
    regexp.from_string(pattern) |> result.replace_error(message),
  )
  case regexp.check(re, value) {
    True -> Ok(Nil)
    False -> Error(message)
  }
}
