// Host FFI for the JavaScript target: argv and file reads.
import { List, List$Empty$const, Ok, Error } from "../../prelude.mjs";

function toList(items) {
  return List.fromArray(items, List$Empty$const);
}

export function argv() {
  if (typeof process !== "undefined" && process.argv) {
    return toList(process.argv.slice(2));
  }
  if (typeof scriptArgs !== "undefined" && Array.isArray(scriptArgs)) {
    return toList(scriptArgs.slice(1));
  }
  return List$Empty$const;
}

export function read_file(path) {
  try {
    const fs = typeof require !== "undefined" ? require("fs") : null;
    if (fs) return new Ok(fs.readFileSync(path, "utf8"));
    return new Error("no fs");
  } catch (e) {
    return new Error(String(e));
  }
}

export function write_file(path, contents) {
  try {
    const fs = typeof require !== "undefined" ? require("fs") : null;
    if (fs) {
      fs.writeFileSync(path, contents);
      return new Ok(null);
    }
    return new Error("no fs");
  } catch (e) {
    return new Error(String(e));
  }
}

export function halt(code) {
  if (typeof process !== "undefined") process.exit(code);
}
