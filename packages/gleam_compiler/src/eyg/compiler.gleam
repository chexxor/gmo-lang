import eyg/analysis/inference/levels_j/contextual as j
import eyg/analysis/type_/binding
import eyg/analysis/type_/isomorphic as t
import eyg/compiler/ir
import eyg/compiler/js
import eyg/ir/tree
import gleam/dict
import multiformats/cid/v1

pub fn to_js(
  program: tree.Node(a),
  refs: dict.Dict(v1.Cid, binding.Poly),
  handler: String,
) -> String {
  to_js_with_options(
    program,
    refs,
    handler,
    js.Options(module: False, uncurried: False),
  )
}

pub fn to_js_with_options(
  program: tree.Node(a),
  refs: dict.Dict(v1.Cid, binding.Poly),
  handler: String,
  options: js.Options,
) -> String {
  program
  |> infer_purity(refs)
  |> ir.alpha
  |> ir.k()
  |> ir.unnest
  |> monadic()
  |> tree.clear_annotation()
  |> js.render_with(handler, options)
}

fn infer_purity(program, refs) {
  let j.Analysis(bindings:, tree: exp, ..) =
    j.check_with_references(j.unpure(), refs, program)

  tree.map_annotation(exp, fn(types) {
    let #(checked, _, effect, _) = types
    // Failed inference is not evidence of purity. Preserve sequencing so
    // evaluation still works for programs with type errors.
    checked == Ok(Nil) && binding.resolve(effect, bindings) == t.Empty
  })
}

fn monadic(node: tree.Node(Bool)) -> tree.Node(Bool) {
  let #(exp, meta) = node
  case exp {
    tree.Let(x, #(value, pure), then) ->
      case pure {
        True -> #(tree.Let(x, monadic(#(value, True)), monadic(then)), meta)
        False -> #(
          tree.Apply(
            #(
              tree.Apply(
                #(tree.Builtin("bind"), True),
                monadic(#(value, False)),
              ),
              True,
            ),
            #(tree.Lambda(x, monadic(then)), True),
          ),
          True,
        )
      }
    tree.Apply(func, arg) -> #(tree.Apply(monadic(func), monadic(arg)), meta)
    tree.Lambda(x, body) -> #(tree.Lambda(x, monadic(body)), meta)
    _ -> #(exp, meta)
  }
}
