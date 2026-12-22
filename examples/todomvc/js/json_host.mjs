// Host side of the TodoMVC FFI: JSON syntax for the persistence shape.
//
// The declaration lives beside this file, in json_host.eygffi.json, so
// the grant is data the CLI reads before a program runs: !json_encode
// and !json_decode are only callable because they are declared here
// with their types. The host owns syntax and shape - JSON.parse and
// the field checks below - the EYG core owns the state machine and
// never sees a JSON byte. Compile with
//   eyg --ffi ./js/json_host.mjs compile --module --uncurried todos.eyg
// and register this module under globalThis.__eygFfiHosts (keyed by
// exactly that --ffi argument) before importing rules.js.

const FILTERS = new Set(["all", "active", "completed"])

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
      typeof parsed.filter !== "string" ||
      !FILTERS.has(parsed.filter)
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
