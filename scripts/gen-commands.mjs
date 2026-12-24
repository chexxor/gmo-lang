#!/usr/bin/env node
// scripts/gen-commands.mjs - generate guides/use/commands.md from the CLI's
// own help text, so the reference cannot drift from the CLI.
//
//   node scripts/gen-commands.mjs           regenerate guides/use/commands.md
//   node scripts/gen-commands.mjs --check  fail if the committed page differs
//                                          from what args.gleam would generate
//
// The single source is the `help_commands` records in
// packages/gleam_cli/src/eyg/cli/args.gleam - `help_text()` renders them
// into the exact string `eyg --help` prints. The page renders their
// `lines` as a linked list and embeds the diagnostics/environment tail
// verbatim in a fenced block;
// everything around it (frontmatter, why, cross-links) is template in this
// script, so a regeneration never edits prose by hand and never loses it.

import { readFileSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const root = dirname(dirname(fileURLToPath(import.meta.url)));
const source = join(root, "packages/gleam_cli/src/eyg/cli/args.gleam");
const page = join(root, "guides/use/commands.md");

// Parse the double-quoted Gleam string literals in a list literal body.
// String-aware: a line may itself contain `]`, e.g. `[args...]`.
function parseGleamStrings(body) {
  const out = [];
  let i = 0;
  while (i < body.length) {
    if (body[i] !== '"') { i += 1; continue; }
    i += 1; let value = "";
    while (i < body.length && body[i] !== '"') {
      if (body[i] === "\\" && i + 1 < body.length) {
        const next = body[i + 1];
        value += next === "n" ? "\n" : next === "t" ? "\t" : next;
        i += 2;
      } else { value += body[i]; i += 1; }
    }
    i += 1; // closing quote
    out.push(value);
  }
  return out;
}

// Read the string literals of a `lines: [...]` (or similar) list, starting
// at `from`, and return [strings, index just past the closing `]`].
function readStringList(text, from) {
  const open = text.indexOf("[", from);
  if (open === -1) throw new Error("no `[` for string list");
  let i = open + 1; const values = [];
  while (true) {
    if (i >= text.length) throw new Error("unterminated string list");
    if (text[i] === '"') {
      i += 1; let value = "";
      while (text[i] !== '"') {
        if (text[i] === "\\" && i + 1 < text.length) {
          const next = text[i + 1];
          value += next === "n" ? "\n" : next === "t" ? "\t" : next;
          i += 2;
        } else { value += text[i]; i += 1; }
      }
      i += 1; values.push(value);
    } else if (text[i] === "]") { return [values, i + 1]; }
    else i += 1;
  }
}

// Flatten every `lines: [...]` in the top-level `help_commands` records,
// in order. Subcommand records are not part of the top-level list.
function extractCommandLines(text) {
  const start = text.indexOf("pub const help_commands");
  const end = text.indexOf("pub const help_subcommands", start);
  if (start === -1 || end === -1) throw new Error("no help_commands/help_subcommands in args.gleam");
  const lines = [];
  let cursor = start;
  while (true) {
    const at = text.indexOf("lines:", cursor);
    if (at === -1 || at > end) break;
    const [values, next] = readStringList(text, at);
    lines.push(...values);
    cursor = next;
  }
  if (lines.length === 0) throw new Error("no command lines in help_commands");
  return lines;
}

function extractHelpTail(text) {
  const start = text.indexOf("pub const help_tail_lines");
  if (start === -1) throw new Error("no help_tail_lines in args.gleam");
  const [values] = readStringList(text, start);
  return values;
}

// Where a command's prose page lives, relative to guides/use/commands.md.
// Commands with no dedicated page (shell, tui, overlay, help, version)
// stay unlinked rather than pointing at a page that does not cover them.
const DOCS = {
  run: "./cli.md",
  eval: "./cli.md",
  check: "./cli.md",
  parse: "./cli.md",
  script: "../learn/writing_scripts.md",
  "<file>": "../learn/writing_scripts.md",
  "#<cid>": "../learn/writing_scripts.md",
  "@<pkg>": "../learn/writing_scripts.md",
  compile: "./compiling-to-javascript.md",
  elaborate: "./class_dictionaries.md",
  "--classes": "./class_dictionaries.md",
  share: "./packages.md",
  fetch: "./packages.md",
  publish: "./packages.md",
  cultivar: "./packages.md",
  signatory: "./managing_signatories.md",
};

// Render the help_commands lines as a Markdown list with each command name
// linked to its prose page. A fenced block cannot carry links (fences are
// literal), so the list is the linked form; the diagnostics and environment
// tail, which has no command to link, stays verbatim. Every line appears
// exactly once, in order, with its text unchanged apart from the link.
function linkedCommands(lines) {
  const out = [];
  for (const line of lines) {
    const entry = /^  (\S+)(.*)$/.exec(line);
    if (!entry) {
      // Continuation of the previous entry, indented under its description.
      out.push("  " + line.trim());
      continue;
    }
    const [token, rest] = entry.slice(1);
    if (token === "run" && /^ --answer(\s|$)/.test(rest)) {
      out.push("- [run --answer](../build/extern.md)" + rest.slice(" --answer".length));
    } else if (DOCS[token]) {
      const label = token.startsWith("<") || token.startsWith("#") || token.startsWith("@")
        ? "`" + token + "`"
        : token;
      out.push("- [" + label + "](" + DOCS[token] + ")" + rest);
    } else {
      out.push("- " + token + rest);
    }
  }
  return out.join("\n");
}

function verbatimTail(tailLines) {
  return tailLines.join("\n");
}

function render(commandLines, tailLines) {
  return `---
name: Command reference
description: Every eyg command, flag and input form, generated from the CLI's own help text - the page that cannot drift from the binary.
group: Tooling
order: 270
---

# Command reference

This page exists because \`eyg --help\` is the only place that lists every
command, and a hand-written copy of it drifts the moment a flag is added.
This page is generated from the \`help_commands\` records in
\`packages/gleam_cli/src/eyg/cli/args.gleam\`, which \`help_text()\` renders
into the exact string the binary prints - by \`scripts/gen-commands.mjs\`. Regenerate with
\`node scripts/gen-commands.mjs\`; \`bin/agent/audit.sh\` fails when the
committed page differs from what the source would generate.

Links are relative file paths, so they resolve both on the website
(slug = frontmatter \`name\`) and when reading the tree directly.

## Commands

The list below is the \`commands:\` section of \`eyg --help\`, rendered one
entry per line with each command name linked to its prose page. A fenced
block cannot carry links - fences are literal - so this linked list, not a
fence, is the form that links; \`eyg --help\` still prints the raw text.
\`shell\`, \`tui\`, \`overlay\`, \`help\` and \`version\` have no dedicated page yet
and stay unlinked. For how diagnostics travel on the failure channel, see
[The \`eyg\` command line](./cli.md).

${linkedCommands(commandLines)}

## Diagnostics and environment

\`\`\`text
${verbatimTail(tailLines)}
\`\`\`
`;
}

const sourceText = readFileSync(source, "utf8");
const wanted = render(extractCommandLines(sourceText), extractHelpTail(sourceText));

if (process.argv.includes("--check")) {
  let current;
  try {
    current = readFileSync(page, "utf8");
  } catch {
    console.error("FAIL  guides/use/commands.md is missing - regenerate with node scripts/gen-commands.mjs");
    process.exit(1);
  }
  if (current !== wanted) {
    console.error(
      "FAIL  guides/use/commands.md is stale - regenerate with node scripts/gen-commands.mjs",
    );
    process.exit(1);
  }
  console.log("commands.md is current with args.gleam help_commands");
} else {
  writeFileSync(page, wanted);
  console.log(`wrote ${page}`);
}
