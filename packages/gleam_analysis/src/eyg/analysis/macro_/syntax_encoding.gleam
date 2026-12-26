//// Syntax-as-data encoding for transformer macros (Tier 1,
//// `notes/transformer-macros-plan.md` §2.2).
////
//// A transformer receives and returns a syntax value encoded
//// only from existing runtime value shapes — `Record`,
//// `LinkedList`, `Integer`, `String`, `Tagged`, `Binary`.
//// This module is pure: it does not depend on the interpreter,
//// so it works over its own `Syntax` type, a structural
//// mirror of those value shapes. `gleam_cli` converts
//// between `Syntax` and interpreter `Value` when it evaluates
//// a transformer; the encoding itself lives here so it can be
//// unit-tested against every `ir.Expression` constructor.
////
//// Encoding is meta-free: `encode` drops node metadata and
//// `decode` stamps every node it builds with the invocation's
//// meta. Plain `{name: …}` binders are preserved verbatim —
//// the decoder performs no resolution; binding is decided
//// downstream by inference over the emitted tree. The Tier 2
//// spellings (`{bind}`, `{fresh}`, `mark`) are rejected, and
//// kind-specific rejections fire before generic exact-field
//// validation so a Tier 2 spelling is never reported as a
//// malformed record.

import eyg/ir/tree as ir
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/result.{try}
import gleam/string
import multiformats/base32
import multiformats/cid/v1
import multiformats/hashes

/// The syntax-as-data value a transformer sees. Mirrors the
/// interpreter's value shapes, minus closures, partials and
/// continuations, which a transformer never produces.
pub type Syntax {
  Binary(value: BitArray)
  Integer(value: Int)
  String(value: String)
  LinkedList(elements: List(Syntax))
  Record(fields: Dict(String, Syntax))
  Tagged(label: String, value: Syntax)
}

/// A decode failure, naming the transformer whose returned
/// encoding was rejected.
pub type Failure(m) {
  Failure(at: m, reason: String)
}

fn fail(meta: m, transformer: String, reason: String) -> Result(a, Failure(m)) {
  Error(Failure(
    at: meta,
    reason: "transformer `" <> transformer <> "`: " <> reason,
  ))
}

fn kind_name(syntax: Syntax) -> String {
  case syntax {
    Binary(_) -> "binary"
    Integer(_) -> "integer"
    String(_) -> "string"
    LinkedList(_) -> "list"
    Record(_) -> "record"
    Tagged(_, _) -> "tagged value"
  }
}

fn record_syntax(fields: List(#(String, Syntax))) -> Syntax {
  Record(dict.from_list(fields))
}

fn tagged_record(tag: String, fields: List(#(String, Syntax))) -> Syntax {
  record_syntax([#("tag", String(tag)), ..fields])
}

fn binder_syntax(label: String) -> Syntax {
  record_syntax([#("name", String(label))])
}

/// Encode an IR tree as syntax-as-data. Metadata is dropped;
/// binders are always written as plain `{name: …}`.
pub fn encode(node: ir.Node(a)) -> Syntax {
  let #(expression, _meta) = node
  case expression {
    ir.Variable(label) -> tagged_record("var", [#("name", String(label))])
    ir.Lambda(label, body) ->
      tagged_record("lambda", [
        #("binder", binder_syntax(label)),
        #("body", encode(body)),
      ])
    ir.Apply(func, argument) ->
      tagged_record("apply", [
        #("func", encode(func)),
        #("arg", encode(argument)),
      ])
    ir.Let(label, definition, body) ->
      tagged_record("let", [
        #("binder", binder_syntax(label)),
        #("value", encode(definition)),
        #("body", encode(body)),
      ])
    ir.Binary(value) -> tagged_record("binary", [#("value", Binary(value))])
    ir.Integer(value) -> tagged_record("int", [#("value", Integer(value))])
    ir.String(value) -> tagged_record("str", [#("value", String(value))])
    ir.Tail -> tagged_record("tail", [])
    ir.Cons -> tagged_record("cons", [])
    ir.Vacant -> tagged_record("vacant", [])
    ir.Empty -> tagged_record("empty", [])
    ir.Extend(label) -> tagged_record("extend", [#("label", String(label))])
    ir.Select(label) -> tagged_record("select", [#("label", String(label))])
    ir.Overwrite(label) ->
      tagged_record("overwrite", [#("label", String(label))])
    ir.Tag(label) -> tagged_record("tag", [#("label", String(label))])
    ir.Case(label) -> tagged_record("case", [#("label", String(label))])
    ir.NoCases -> tagged_record("nocases", [])
    ir.Perform(label) -> tagged_record("perform", [#("label", String(label))])
    ir.Handle(label) -> tagged_record("handle", [#("label", String(label))])
    ir.Builtin(identifier) ->
      tagged_record("builtin", [#("id", String(identifier))])
    ir.Reference(reference) ->
      tagged_record("reference", [
        #("text", String(ir.reference_to_string(reference))),
      ])
  }
}

/// Decode a syntax value back to an IR tree, stamping every
/// node with `meta` (the invocation's meta). Tier 2 spellings
/// are rejected before any generic field validation.
pub fn decode(
  syntax: Syntax,
  meta: m,
  transformer: String,
) -> Result(ir.Node(m), Failure(m)) {
  case syntax {
    Record(fields) ->
      case dict.get(fields, "tag") {
        Error(Nil) ->
          fail(meta, transformer, "encoding is missing its `tag` field")
        Ok(String(tag)) -> decode_tagged(tag, fields, meta, transformer)
        Ok(other) ->
          fail(
            meta,
            transformer,
            "`tag` field should be a string, got " <> kind_name(other),
          )
      }
    other ->
      fail(
        meta,
        transformer,
        "encoding should be a record with a `tag` field, got "
          <> kind_name(other),
      )
  }
}

fn decode_tagged(
  tag: String,
  fields: Dict(String, Syntax),
  meta: m,
  transformer: String,
) -> Result(ir.Node(m), Failure(m)) {
  case tag {
    "var" -> decode_var(fields, meta, transformer)
    "lambda" -> decode_lambda(fields, meta, transformer)
    "let" -> decode_let(fields, meta, transformer)
    "apply" -> decode_apply(fields, meta, transformer)
    "int" -> decode_int(fields, meta, transformer)
    "str" -> decode_str(fields, meta, transformer)
    "binary" -> decode_binary(fields, meta, transformer)
    "reference" -> decode_reference(fields, meta, transformer)
    "cons" -> decode_leaf("cons", fields, meta, transformer, fn() { ir.Cons })
    "tail" -> decode_leaf("tail", fields, meta, transformer, fn() { ir.Tail })
    "vacant" ->
      decode_leaf("vacant", fields, meta, transformer, fn() { ir.Vacant })
    "empty" ->
      decode_leaf("empty", fields, meta, transformer, fn() { ir.Empty })
    "nocases" ->
      decode_leaf("nocases", fields, meta, transformer, fn() { ir.NoCases })
    "extend" -> decode_labelled("extend", fields, meta, transformer, ir.Extend)
    "select" -> decode_labelled("select", fields, meta, transformer, ir.Select)
    "overwrite" ->
      decode_labelled("overwrite", fields, meta, transformer, ir.Overwrite)
    "tag" -> decode_labelled("tag", fields, meta, transformer, ir.Tag)
    "case" -> decode_labelled("case", fields, meta, transformer, ir.Case)
    "builtin" -> decode_builtin(fields, meta, transformer)
    "perform" ->
      decode_labelled("perform", fields, meta, transformer, ir.Perform)
    "handle" -> decode_labelled("handle", fields, meta, transformer, ir.Handle)
    _ -> fail(meta, transformer, "unknown syntax tag `" <> tag <> "`")
  }
}

fn decode_leaf(
  tag: String,
  fields: Dict(String, Syntax),
  meta: m,
  transformer: String,
  build: fn() -> ir.Expression(m),
) -> Result(ir.Node(m), Failure(m)) {
  case require_exact(fields, ["tag"], meta, transformer, tag) {
    Error(failure) -> Error(failure)
    Ok(Nil) -> Ok(#(build(), meta))
  }
}

fn decode_labelled(
  tag: String,
  fields: Dict(String, Syntax),
  meta: m,
  transformer: String,
  build: fn(String) -> ir.Expression(m),
) -> Result(ir.Node(m), Failure(m)) {
  case require_exact(fields, ["tag", "label"], meta, transformer, tag) {
    Error(failure) -> Error(failure)
    Ok(Nil) ->
      case as_string(fields, "label", meta, transformer, tag) {
        Error(failure) -> Error(failure)
        Ok(label) -> Ok(#(build(label), meta))
      }
  }
}

fn decode_builtin(
  fields: Dict(String, Syntax),
  meta: m,
  transformer: String,
) -> Result(ir.Node(m), Failure(m)) {
  case require_exact(fields, ["tag", "id"], meta, transformer, "builtin") {
    Error(failure) -> Error(failure)
    Ok(Nil) ->
      case as_string(fields, "id", meta, transformer, "builtin") {
        Error(failure) -> Error(failure)
        Ok(identifier) -> Ok(#(ir.Builtin(identifier), meta))
      }
  }
}

fn decode_var(
  fields: Dict(String, Syntax),
  meta: m,
  transformer: String,
) -> Result(ir.Node(m), Failure(m)) {
  // Kind-specific rejection first: a `mark` is a Tier 2
  // spelling, not a malformed `var`.
  case dict.has_key(fields, "mark") {
    True ->
      fail(
        meta,
        transformer,
        "a `mark` reference is a Tier 2 spelling and is rejected in Tier 1",
      )
    False ->
      case require_exact(fields, ["tag", "name"], meta, transformer, "var") {
        Error(failure) -> Error(failure)
        Ok(Nil) ->
          case as_string(fields, "name", meta, transformer, "var") {
            Error(failure) -> Error(failure)
            Ok(name) -> Ok(#(ir.Variable(name), meta))
          }
      }
  }
}

fn decode_lambda(
  fields: Dict(String, Syntax),
  meta: m,
  transformer: String,
) -> Result(ir.Node(m), Failure(m)) {
  case decode_binder(fields, meta, transformer) {
    Error(failure) -> Error(failure)
    Ok(label) ->
      case decode_child(fields, "body", meta, transformer, "lambda") {
        Error(failure) -> Error(failure)
        Ok(body) -> Ok(#(ir.Lambda(label, body), meta))
      }
  }
}

fn decode_let(
  fields: Dict(String, Syntax),
  meta: m,
  transformer: String,
) -> Result(ir.Node(m), Failure(m)) {
  case decode_binder(fields, meta, transformer) {
    Error(failure) -> Error(failure)
    Ok(label) ->
      case decode_child(fields, "value", meta, transformer, "let") {
        Error(failure) -> Error(failure)
        Ok(value) ->
          case decode_child(fields, "body", meta, transformer, "let") {
            Error(failure) -> Error(failure)
            Ok(body) -> Ok(#(ir.Let(label, value, body), meta))
          }
      }
  }
}

fn decode_apply(
  fields: Dict(String, Syntax),
  meta: m,
  transformer: String,
) -> Result(ir.Node(m), Failure(m)) {
  case
    require_exact(fields, ["tag", "func", "arg"], meta, transformer, "apply")
  {
    Error(failure) -> Error(failure)
    Ok(Nil) ->
      case decode_child(fields, "func", meta, transformer, "apply") {
        Error(failure) -> Error(failure)
        Ok(func) ->
          case decode_child(fields, "arg", meta, transformer, "apply") {
            Error(failure) -> Error(failure)
            Ok(argument) -> Ok(#(ir.Apply(func, argument), meta))
          }
      }
  }
}

fn decode_int(
  fields: Dict(String, Syntax),
  meta: m,
  transformer: String,
) -> Result(ir.Node(m), Failure(m)) {
  case require_exact(fields, ["tag", "value"], meta, transformer, "int") {
    Error(failure) -> Error(failure)
    Ok(Nil) ->
      case dict.get(fields, "value") {
        Error(Nil) -> fail(meta, transformer, "`int` encoding has no `value`")
        Ok(Integer(value)) -> Ok(#(ir.Integer(value), meta))
        Ok(other) ->
          fail(
            meta,
            transformer,
            "`value` field of an `int` should be an integer, got "
              <> kind_name(other),
          )
      }
  }
}

fn decode_str(
  fields: Dict(String, Syntax),
  meta: m,
  transformer: String,
) -> Result(ir.Node(m), Failure(m)) {
  case require_exact(fields, ["tag", "value"], meta, transformer, "str") {
    Error(failure) -> Error(failure)
    Ok(Nil) ->
      case as_string(fields, "value", meta, transformer, "str") {
        Error(failure) -> Error(failure)
        Ok(value) -> Ok(#(ir.String(value), meta))
      }
  }
}

fn decode_binary(
  fields: Dict(String, Syntax),
  meta: m,
  transformer: String,
) -> Result(ir.Node(m), Failure(m)) {
  case require_exact(fields, ["tag", "value"], meta, transformer, "binary") {
    Error(failure) -> Error(failure)
    Ok(Nil) ->
      case dict.get(fields, "value") {
        Error(Nil) ->
          fail(meta, transformer, "`binary` encoding has no `value`")
        Ok(Binary(value)) -> Ok(#(ir.Binary(value), meta))
        Ok(other) ->
          fail(
            meta,
            transformer,
            "`value` field of a `binary` should be binary, got "
              <> kind_name(other),
          )
      }
  }
}

fn decode_reference(
  fields: Dict(String, Syntax),
  meta: m,
  transformer: String,
) -> Result(ir.Node(m), Failure(m)) {
  case require_exact(fields, ["tag", "text"], meta, transformer, "reference") {
    Error(failure) -> Error(failure)
    Ok(Nil) ->
      case as_string(fields, "text", meta, transformer, "reference") {
        Error(failure) -> Error(failure)
        Ok(text) ->
          case parse_reference(text) {
            Ok(reference) -> Ok(#(ir.Reference(reference), meta))
            Error(Nil) ->
              fail(
                meta,
                transformer,
                "reference `" <> text <> "` cannot be rebuilt",
              )
          }
      }
  }
}

/// Decode the `binder` field of a `lambda` / `let` encoding.
/// The Tier 2 spellings `{bind: …}` and `{fresh: …}` are
/// rejected here, before the outer exact-field check runs.
fn decode_binder(
  fields: Dict(String, Syntax),
  meta: m,
  transformer: String,
) -> Result(String, Failure(m)) {
  case dict.has_key(fields, "binder") {
    False -> fail(meta, transformer, "encoding is missing its `binder` field")
    True ->
      case dict.get(fields, "binder") {
        Error(Nil) ->
          fail(meta, transformer, "encoding is missing its `binder` field")
        Ok(Record(binder_fields)) ->
          case dict.has_key(binder_fields, "bind") {
            True ->
              fail(
                meta,
                transformer,
                "a `{bind: …}` binder is a Tier 2 spelling and is rejected in Tier 1",
              )
            False ->
              case dict.has_key(binder_fields, "fresh") {
                True ->
                  fail(
                    meta,
                    transformer,
                    "a `{fresh: …}` binder is a Tier 2 spelling and is rejected in Tier 1",
                  )
                False ->
                  case
                    require_exact(
                      binder_fields,
                      ["name"],
                      meta,
                      transformer,
                      "binder",
                    )
                  {
                    Error(failure) -> Error(failure)
                    Ok(Nil) ->
                      as_string(
                        binder_fields,
                        "name",
                        meta,
                        transformer,
                        "binder",
                      )
                  }
              }
          }
        Ok(other) ->
          fail(
            meta,
            transformer,
            "`binder` should be a record, got " <> kind_name(other),
          )
      }
  }
}

fn decode_child(
  fields: Dict(String, Syntax),
  field: String,
  meta: m,
  transformer: String,
  context: String,
) -> Result(ir.Node(m), Failure(m)) {
  case
    require_exact(
      fields,
      case context {
        "lambda" -> ["tag", "binder", "body"]
        "let" -> ["tag", "binder", "value", "body"]
        "apply" -> ["tag", "func", "arg"]
        _ -> ["tag", field]
      },
      meta,
      transformer,
      context,
    )
  {
    Error(failure) -> Error(failure)
    Ok(Nil) ->
      case dict.get(fields, field) {
        Error(Nil) ->
          fail(
            meta,
            transformer,
            "`" <> context <> "` encoding has no `" <> field <> "`",
          )
        Ok(child) -> decode(child, meta, transformer)
      }
  }
}

/// The field set must be exactly `expected`: a missing or
/// extra field is a failure naming the transformer and the
/// offending encoding's tag.
fn require_exact(
  fields: Dict(String, Syntax),
  expected: List(String),
  meta: m,
  transformer: String,
  context: String,
) -> Result(Nil, Failure(m)) {
  case list.find(expected, fn(name) { !dict.has_key(fields, name) }) {
    Ok(missing) ->
      fail(
        meta,
        transformer,
        "`" <> context <> "` encoding is missing its `" <> missing <> "` field",
      )
    Error(Nil) ->
      case
        list.find(dict.keys(fields), fn(key) { !list.contains(expected, key) })
      {
        Ok(extra) ->
          fail(
            meta,
            transformer,
            "`"
              <> context
              <> "` encoding has an unexpected `"
              <> extra
              <> "` field",
          )
        Error(Nil) -> Ok(Nil)
      }
  }
}

fn as_string(
  fields: Dict(String, Syntax),
  field: String,
  meta: m,
  transformer: String,
  context: String,
) -> Result(String, Failure(m)) {
  case dict.get(fields, field) {
    Error(Nil) ->
      fail(
        meta,
        transformer,
        "`" <> context <> "` encoding has no `" <> field <> "`",
      )
    Ok(String(value)) -> Ok(value)
    Ok(other) ->
      fail(
        meta,
        transformer,
        "`"
          <> field
          <> "` field of `"
          <> context
          <> "` should be a string, got "
          <> kind_name(other),
      )
  }
}

/// Rebuild an `ir.Reference` from its `reference_to_string`
/// spelling. `#cid` is a Content reference, `@pkg` a Package,
/// `@pkg:version` a Version, `@pkg:version:cid` a Pinned
/// release, and any other text a Relative location. A
/// spelling that does not parse is an error, never a guess.
fn parse_reference(text: String) -> Result(ir.Reference, Nil) {
  case text {
    "#" <> rest ->
      case parse_cid(rest) {
        Ok(cid) -> Ok(ir.Content(cid))
        Error(Nil) -> Error(Nil)
      }
    "@" <> rest ->
      case string.split(rest, ":") {
        [package] -> Ok(ir.Package(package))
        [package, version] ->
          case int.parse(version) {
            Ok(version) -> Ok(ir.Version(package, version))
            Error(_) -> Error(Nil)
          }
        [package, version, module] ->
          case int.parse(version), parse_cid(module) {
            Ok(version), Ok(cid) ->
              Ok(ir.Pinned(ir.Release(package, version, cid)))
            _, _ -> Error(Nil)
          }
        _ -> Error(Nil)
      }
    "" -> Error(Nil)
    _ -> Ok(ir.Relative(text))
  }
}

/// Rebuild a version 1 CID from its base32 string form.
///
/// This parses locally instead of delegating to
/// `multiformats/cid/v1.from_string`: that path decodes
/// the LEB128 fields through `gleb128`'s 64-bit fast path,
/// which is broken on the JavaScript target (the first
/// byte of the value is lost, so a version 1 CID is
/// rejected and content types are misread). The base32
/// step itself is correct on both targets, so only the
/// LEB128 and multihash decoding is done here, byte by
/// byte, over plain integers.
fn parse_cid(text: String) -> Result(v1.Cid, Nil) {
  case text {
    "b" <> rest -> parse_cid_bytes(rest)
    _ -> Error(Nil)
  }
}

fn parse_cid_bytes(text: String) -> Result(v1.Cid, Nil) {
  use bytes <- try(base32.try_decode(text))
  use #(version, rest) <- try(decode_leb128(bytes))
  use Nil <- try(case version == 1 {
    True -> Ok(Nil)
    False -> Error(Nil)
  })
  use #(content_type, rest) <- try(decode_leb128(rest))
  use #(code, rest) <- try(decode_leb128(rest))
  use algorithm <- try(hashes.from_code(code))
  use #(length, rest) <- try(decode_leb128(rest))
  case rest {
    <<digest:bytes-size(length), _rest:bytes>> ->
      Ok(v1.Cid(content_type:, content: hashes.Multihash(algorithm:, digest:)))
    _ -> Error(Nil)
  }
}

fn decode_leb128(buffer: BitArray) -> Result(#(Int, BitArray), Nil) {
  decode_leb128_loop(buffer, 0, 0)
}

fn decode_leb128_loop(
  buffer: BitArray,
  shift: Int,
  acc: Int,
) -> Result(#(Int, BitArray), Nil) {
  case buffer {
    <<byte, rest:bytes>> -> {
      let chunk = int.bitwise_and(byte, 127)
      let value = int.bitwise_or(acc, int.bitwise_shift_left(chunk, shift))
      case int.bitwise_shift_right(byte, 7) {
        0 -> Ok(#(value, rest))
        _ ->
          case shift >= 63 {
            True -> Error(Nil)
            False -> decode_leb128_loop(rest, shift + 7, value)
          }
      }
    }
    <<>> -> Error(Nil)
    _ -> Error(Nil)
  }
}

/// Decode a returned encoding and check the §2.2
/// binder-introduction rule: every `Let`/`Lambda` binder
/// label in the returned tree must occur as a binder label
/// in the invocation's argument encodings (head excluded).
/// This is a sound over-approximation — it catches every new
/// label and misses only a coincident label already a binder
/// somewhere in the arguments.
pub fn decode_checked(
  syntax: Syntax,
  arguments: List(Syntax),
  meta: m,
  transformer: String,
) -> Result(ir.Node(m), Failure(m)) {
  case decode(syntax, meta, transformer) {
    Error(failure) -> Error(failure)
    Ok(decoded) -> {
      let allowed = list.flatten(list.map(arguments, collect_syntax_binders))
      case
        list.find(tree_binders(decoded), fn(label) {
          !list.contains(allowed, label)
        })
      {
        Ok(introduced) ->
          fail(
            meta,
            transformer,
            "returned binder `"
              <> introduced
              <> "` is introduced: it is not a binder in the invocation arguments",
          )
        Error(Nil) -> Ok(decoded)
      }
    }
  }
}

fn collect_syntax_binders(syntax: Syntax) -> List(String) {
  case syntax {
    Record(fields) -> {
      let from_binder = case
        dict.get(fields, "tag"),
        dict.get(fields, "binder")
      {
        Ok(String("lambda")), Ok(Record(binder_fields))
        | Ok(String("let")), Ok(Record(binder_fields))
        ->
          case dict.get(binder_fields, "name") {
            Ok(String(name)) -> [name]
            _ -> []
          }
        _, _ -> []
      }
      list.append(
        from_binder,
        list.flatten(list.map(dict.values(fields), collect_syntax_binders)),
      )
    }
    LinkedList(elements) ->
      list.flatten(list.map(elements, collect_syntax_binders))
    Tagged(_, value) -> collect_syntax_binders(value)
    _ -> []
  }
}

fn tree_binders(node: ir.Node(a)) -> List(String) {
  let #(expression, _meta) = node
  case expression {
    ir.Lambda(label, body) -> [label, ..tree_binders(body)]
    ir.Let(label, definition, body) -> [
      label,
      ..list.append(tree_binders(definition), tree_binders(body))
    ]
    ir.Apply(func, argument) ->
      list.append(tree_binders(func), tree_binders(argument))
    _ -> []
  }
}
