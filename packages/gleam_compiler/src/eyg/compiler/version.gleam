//// The compile cache's version components (M5.5).
////
//// `version` identifies the compiler pipeline (`to_js_with`: alpha, k,
//// unnest, monadic, codegen); `backend_version` identifies the handler the
//// backend renders with (`js.basic()` today). Both are key components of the
//// compile cache, so both carry a process rule:
////
////   **Bump the constant in the same commit that changes the emitted output
////   for the same input tree.** A cache entry made before the bump must never
////   be emitted after it.
////
//// There is no derivation from the package version: Gleam gives a package no
//// runtime access to its own `gleam.toml`, and a derived value would make the
//// key depend on the release process rather than on the output.

/// The compiler pipeline version. Bump when `eyg/compiler.gleam`'s
/// transforms change the emitted JavaScript for the same input tree.
pub const version = "1"

/// The backend handler version. Bump when the handler a compile renders with
/// changes its output - `js.basic()` today.
pub const backend_version = "basic-1"

/// The codegen target. v1 emits JavaScript and nothing else; a second backend
/// makes this vary per run instead of being a constant.
pub const target = "javascript"