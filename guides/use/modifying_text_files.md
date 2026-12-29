---
name: modifying text files
description: How to write, append to, and patch file contents using the edit module.
languages: EYG, GMO
group: Effects
order: 240
---

The guide describes modifying plain text files using the `edit` module.

This basic functions can be built on to provide tools to update markdown todo's, replace markdown sections or other semantic edits to textual files.

The examples import the packages by relative path, which resolves from the
directory of the source expression that contains it, so the snippets expect to
run from a directory one level below the repository root. Paths given to file
effects resolve from the source directory of the file containing the effect -
for these examples, the module's own directory - so the examples reach your
files through the `CWD` effect. See
[file resolution](/guides/file-resolution).

## Write text

Write the complete contents of a file

```eyg
let edit = import "../eyg_packages/edit/index.eyg"
let cwd = match perform CWD({}) {
  Ok(cwd) -> { cwd }
  Error(reason) -> { !never(perform Abort(reason)) }
}

match edit.write_text({path: !string_append(cwd, "/notes.txt"), text: "first draft\n"}) {
  Ok(_) -> { perform StandardOut("written\n") }
  Error(reason) -> { !never(perform Abort(reason)) }
}
```

## Patch a file

Find and replace all occurrences of a string within a file.

```eyg
let edit = import "../eyg_packages/edit/index.eyg"
let cwd = match perform CWD({}) {
  Ok(cwd) -> { cwd }
  Error(reason) -> { !never(perform Abort(reason)) }
}

match edit.patch({path: !string_append(cwd, "/config.json"), find: "\"debug\": false", replace: "\"debug\": true"}) {
  Ok(_) -> { perform StandardOut("config updated\n") }
  Error(reason) -> { !never(perform Abort(reason)) }
}
```

## Grep file content

Return the lines of a file which contain at least one of the provided patterns.

```eyg
let edit = import "../eyg_packages/edit/index.eyg"
let fs = import "../eyg_packages/fs/index.eyg"
let cwd = match perform CWD({}) {
  Ok(cwd) -> { cwd }
  Error(reason) -> { !never(perform Abort(reason)) }
}

let text = match fs.read(!string_append(cwd, "/README.md")) {
  Ok(text) -> {
    match !string_from_binary(text) {
      Ok(text) -> { text }
      Error(_) -> { todo }
    }
  }
  Error(_) -> { todo }
}
edit.grep({text, patterns: ["example"]})
```

## Append text to a file

Add text to the end of an existing file.
If the file does not exist it is created.


```eyg
let edit = import "../eyg_packages/edit/index.eyg"
let cwd = match perform CWD({}) {
  Ok(cwd) -> { cwd }
  Error(reason) -> { !never(perform Abort(reason)) }
}

let _ = edit.append_text({path: !string_append(cwd, "/log.txt"), text: "ping"})
edit.append_text({path: !string_append(cwd, "/log.txt"), text: "ping"})
```

Use the `append_line` function for appending whole lines.

```eyg
let edit = import "../eyg_packages/edit/index.eyg"
let cwd = match perform CWD({}) {
  Ok(cwd) -> { cwd }
  Error(reason) -> { !never(perform Abort(reason)) }
}

let _ = edit.append_line({path: !string_append(cwd, "/log.txt"), line: "step one complete"})
edit.append_line({path: !string_append(cwd, "/log.txt"), line: "step two complete"})
```

## Composing edits

Because `write_text`, `append_text`, and `patch` are ordinary functions they compose freely.
The example below reads a list of source files, patches a version string in each one, and records what was changed.

```eyg
let fs   = import "../eyg_packages/fs/index.eyg"
let edit = import "../eyg_packages/edit/index.eyg"
let {list, string} = @standard
let cwd = match perform CWD({}) {
  Ok(cwd) -> { cwd }
  Error(reason) -> { !never(perform Abort(reason)) }
}

let files = fs.list_files({root: cwd, ignore: [".git"]})
let source_files = list.filter((path) -> { string.ends_with(path, ".gleam") }, files)
// list_files returns paths relative to the root; edit's file effects resolve
// from the module's own directory, so join the root back on before patching.
let absolute = list.map(source_files, (path) -> { !string_append(cwd, !string_append("/", path)) })

list.map(absolute, (path) -> {
  match edit.patch({path, find: "version = \"1.0\"", replace: "version = \"2.0\""}) {
    Ok(_) -> { perform StandardOut(!string_append("patched: ", path)) }
    Error(_) -> { perform StandardOut(!string_append("skipped: ", path)) }
  }
})
```
