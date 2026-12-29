// Guest entry for sandboxed seq evaluation, run inside QuickJS by
// vercel-labs/run. This is the *only* code the sandbox executes: it
// compiles seq source obtained through the `seq.source` host
// function and evaluates it with eyg_interpreter, returning the
// printed value as data. It has no ambient access: no filesystem,
// no environment, no network, no module resolution beyond the
// host's allowlist loader. Capabilities, if any, arrive as host
// functions only.
//
// Written as a function body (top-level await and return), with
// dynamic imports, because the host serves modules through its
// moduleLoader. Module specifiers are keys into that map (relative
// to build/dev/javascript).
const pipeline = await import("seq_compiler/seq/pipeline.mjs");
const expression = await import("eyg_interpreter/eyg/interpreter/expression.mjs");
const simple_debug = await import("eyg_interpreter/eyg/interpreter/simple_debug.mjs");
const prelude = await import("prelude.mjs");

const source = await seq.source();

const compiled = pipeline.compile(source);
if (compiled instanceof prelude.Error) {
  // Gleam JS Result stores its payload at index 0. The diagnostic
  // crosses back through the seq.log host function: the guest has
  // no console or stderr of its own.
  const message = "runtime error: " + pipeline.CompileError$message(compiled[0]);
  await seq.log(message);
  return { ok: false, message: "" };
}

const evaluated = expression.execute(compiled[0], []);
if (evaluated instanceof prelude.Error) {
  const [reason] = evaluated[0];
  const message = "runtime error: " + simple_debug.describe(reason);
  await seq.log(message);
  return { ok: false, message: "" };
}

return { ok: true, value: simple_debug.inspect(evaluated[0]) };
