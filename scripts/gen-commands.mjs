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
// prints. The page embeds it verbatim in a fenced block; everything around
// it (frontmatter, why, cross-links) is template in this script, so a
// regeneration never edits prose by hand and never loses it.

import { readFileSync, writeFileSync } from "node:fs";
import { execFileSync } from "node:child_process";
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

Links below are relative file paths, so they resolve both on the website
(slug = frontmatter \`name\`) and when reading the tree directly.

For how diagnostics travel on the failure channel, see
[The \`eyg\` command line](./cli.md). For the package commands in
practice, see [Cultivars and names](./packages.md). For extern answers,
see [Externs](../build/extern.md).

## Where each command is documented

| Command | Read |
| --- | --- |
| \`run\`, \`eval\`, \`check\`, \`parse\` | [The \`eyg\` command line](./cli.md) — streams, \`--format\`, exit status |
| \`script\` | [Writing scripts](../learn/writing_scripts.md) |
| \`compile\` | [Compiling to JavaScript](./compiling-to-javascript.md) |
| \`elaborate\`, \`--classes\` | [Class dictionaries](./class_dictionaries.md) |
| \`run --answer\` | [Externs and link](../build/extern.md) |
| \`share\`, \`fetch\`, \`publish\`, \`cultivar\` | [Cultivars and names](./packages.md), [Publishing modules](./publishing_modules.md) |
| \`signatory\` | [Managing signatories](./managing_signatories.md) |
| \`shell\`, \`tui\`, \`overlay\` | No dedicated page yet — \`--help\` above is the reference. |

\`\`\`text
${helpText}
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
