---
name: SEQ on its hosts
description: Staged compilation landing on JavaScript — how seq programs meet the host, and how to extend the connection.
languages: SEQ
group: Hosts
order: 50
---

# SEQ on its hosts

SEQ is a staged compiler front end: a seq program compiles down through
stages to EYG-IR, and from there to a host target. Today the target is
JavaScript. The host experience is the same shape as every other host in
this ecosystem — the program is IR, the host answers its effects — with
one difference: compilation, not parsing, is what happens between the
text you write and the IR that runs.

## Getting started on JavaScript

- The compiling-seq-to-javascript guide — building seq_compiler for
  JavaScript, the launcher, and the QuickJS tier.
- The seq CLI guide — commands, flags, runtimes and exit codes.

## Effects on JavaScript

The JavaScript host answers effects through the host environment. The
effect surface for seq programs is documented in the seq effects guide;
what the host can and cannot do is the boundary
of what a seq program can do without extension.

## Extending the connection

When the JavaScript host cannot do what a seq program needs:

- **Supply foreign handles.** Opaque handle types whose accessors the
  host supplies on `globalThis.__seq_host`. See the seq foreign handles
  guide.
- **Add an effect** and answer it host-side, or intercept it with
  `Handle` in the program.
- **Use the foreign boundary** for direct host-language calls.

See [hosts and runtimes](/guides/hosts-and-runtimes) for the same
pattern from the host's point of view, and [EYG-IR](/guides/eyg-ir)
for the representation every stage produces.
