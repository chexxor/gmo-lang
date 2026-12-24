#!/usr/bin/env node
// scripts/gen-commands.mjs - generate guides/use/commands.md from the CLI's
// own help text, so the reference cannot drift from the CLI.
//
//   node scripts/gen-commands.mjs           regenerate guides/use/commands.md
//   node scripts/gen-commands.mjs --check  fail if the committed page differs
//                                          from what args.gleam would generate
//
// The single source is `pub const help_text` in
// packages/gleam_cli/src/eyg/cli/args.gleam - the exact string `eyg --help`
// prints. The page renders its `commands:` section as a linked list and
// embeds the diagnostics/environment tail verbatim in a fenced block;
// everything around it (frontmatter, why, cross-links) is template in this
// script, so a regeneration never edits prose by hand and never loses it.

import { readFileSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const root = dirname(dirname(fileURLToPath(import.meta.url)));
const source = join(root, "packages/gleam_cli/src/eyg/cli/args.gleam");
const page = join(root, "guides/use/commands.md");

function extractHelpText(text) {
  const marker = "pub const help_text =\n";
  const start = text.indexOf(marker);
  if (start === -1) throw new Error("no `pub const help_text` in args.gleam");
  const body = text.slice(start + marker.length);
  // The literal opens with a quote on the first line and closes with a lone
  // quote on its own line; the text between is the help verbatim.
  const firstQuote = body.indexOf('"');
  if (firstQuote === -1) throw new Error("help_text does not open with a quote");
  const end = body.indexOf('\n"', firstQuote);
  if (end === -1) throw new Error("help_text literal is not closed");
  return body.slice(firstQuote + 1, end);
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

// Render the `commands:` section of help_text as a Markdown list with each
// command name linked to its prose page. A fenced block cannot carry links
// (fences are literal), so the list is the linked form; the diagnostics and
// environment sections, which have no command to link, stay verbatim.
// Every line of help_text appears exactly once, in order, with its text
// unchanged apart from the link wrapped around the command name.
function linkedCommands(helpText) {
  const lines = helpText.split("\n");
  const start = lines.indexOf("commands:");
  const end = lines.indexOf("diagnostics:");
  if (start === -1 || end === -1) throw new Error("help_text has no commands:/diagnostics: sections");
  const out = [];
  for (const line of lines.slice(start + 1, end)) {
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

function verbatimTail(helpText) {
  const lines = helpText.split("\n");
  const start = lines.indexOf("diagnostics:");
  if (start === -1) throw new Error("help_text has no diagnostics: section");
  return lines.slice(start).join("\n");
}

function render(helpText) {
  return `---
name: Command reference
description: Every eyg command, flag and input form, generated from the CLI's own help text - the page that cannot drift from the binary.
group: Tooling
order: 270
---

# Command reference

This page exists because \`eyg --help\` is the only place that lists every
command, and a hand-written copy of it drifts the moment a flag is added.
This page is generated from \`pub const help_text\` in
\`packages/gleam_cli/src/eyg/cli/args.gleam\` - the exact string the binary
prints - by \`scripts/gen-commands.mjs\`. Regenerate with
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

${linkedCommands(helpText)}

## Diagnostics and environment

\`\`\`text
${verbatimTail(helpText)}
\`\`\`
`;
}

const helpText = extractHelpText(readFileSync(source, "utf8"));
const wanted = render(helpText);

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
  console.log("commands.md is current with args.gleam help_text");
} else {
  writeFileSync(page, wanted);
  console.log(`wrote ${page}`);
}
