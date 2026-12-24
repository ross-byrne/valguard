export function null_prototype_object(name, value) {
  const object = Object.create(null);
  object[name] = value;
  return object;
}

export function js_map(name, value) {
  return new Map([[name, value]]);
}
