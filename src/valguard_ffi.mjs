// The characters removed by `gleam/string.trim`
const whitespace = new Set(
  "\u0020\u0009\u000A\u000B\u000C\u000D\u0085\u200E\u200F\u2028\u2029",
);

// The standard library trims the end with a regex that takes quadratic time on
// a long run of whitespace in the middle of the text.
export function trim(text) {
  let start = 0;
  let end = text.length;
  while (start < end && whitespace.has(text[start])) start++;
  while (end > start && whitespace.has(text[end - 1])) end--;
  return text.slice(start, end);
}

export function is_exact_int(value) {
  return Number.isSafeInteger(value);
}

export function is_near_float_range(value) {
  return Number.isFinite(value);
}

export function is_js_object(data) {
  if (data === null || typeof data !== "object") return false;
  if (data instanceof Map) return true;
  const proto = Object.getPrototypeOf(data);
  return proto === Object.prototype || proto === null;
}

export function has_own_field(object, name) {
  // The keys of a map are not properties
  if (object instanceof Map) return object.has(name);
  return Object.prototype.hasOwnProperty.call(object, name);
}
