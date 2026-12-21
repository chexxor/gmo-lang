// Host side of the TodoMVC externs: JSON syntax for the persistence
// shape.
//
// The EYG core declares json_encode and json_decode as `extern ffi`;
// the compile-time --extern answers link them to jsonEncode and
// jsonDecode here, so no certificate or grant file is involved. The
// host owns syntax and shape only - JSON.parse and the field checks
// below (types and ranges, never which filter names exist) - the EYG
// core owns the state machine and every business rule, including which
// filters are valid, and never sees a JSON byte.
// Compile with
//   eyg compile --extern json_encode=./js/json_host.mjs:jsonEncode:1 \
//               --extern json_decode=./js/json_host.mjs:jsonDecode:1 \
//               --module --uncurried todos.eyg
// and register this module under globalThis.__eygFfiHosts (keyed by
// exactly those --extern module strings) before importing rules.js.

// The boundary hands the host EYG shapes: cons lists as arrays and
// tagged unions as single-key objects, so {True: {}} is the boolean
// true here, not a record. Unwrap those before stringifying.
const toJsonShape = (value) => {
  if (Array.isArray(value)) return value.map(toJsonShape)
  if (value && typeof value === "object") {
    const keys = Object.keys(value)
    if (keys.length === 1 && (keys[0] === "True" || keys[0] === "False")) {
      return keys[0] === "True"
    }
    const out = {}
    for (const [key, inner] of Object.entries(value)) out[key] = toJsonShape(inner)
    return out
  }
  return value
}

export function jsonEncode(value) {
  return JSON.stringify(toJsonShape(value))
}

export function jsonDecode(text) {
  try {
    const parsed = JSON.parse(text)
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
      return { tagged: { label: "Error", value: {} } }
    }
    if (
      !Array.isArray(parsed.todos) ||
      !Number.isSafeInteger(parsed.next_id) ||
      typeof parsed.filter !== "string"
    ) {
      return { tagged: { label: "Error", value: {} } }
    }
    for (const entry of parsed.todos) {
      if (
        !entry ||
        typeof entry !== "object" ||
        !Number.isSafeInteger(entry.id) ||
        typeof entry.title !== "string" ||
        typeof entry.completed !== "boolean"
      ) {
        return { tagged: { label: "Error", value: {} } }
      }
    }
    return { tagged: { label: "Ok", value: parsed } }
  } catch {
    return { tagged: { label: "Error", value: {} } }
  }
}
