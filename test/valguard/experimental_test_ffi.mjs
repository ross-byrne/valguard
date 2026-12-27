export function null_prototype_object(name, value) {
  const object = Object.create(null);
  object[name] = value;
  return object;
}

export function js_map(name, value) {
  return new Map([[name, value]]);
}

export function as_dynamic(value) {
  return value;
}

export function non_plain_js_object(kind) {
  switch (kind) {
    case "date":
      return new Date();
    case "set":
      return new Set();
    case "weak_map":
      return new WeakMap();
    case "regexp":
      return /a/;
    case "uint8_array":
      return new Uint8Array([1, 2]);
    default:
      return new Error("boom");
  }
}

export function js_nan() {
  return Number.NaN;
}
