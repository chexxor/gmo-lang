#!/usr/bin/env node
// scripts/gen-commands.mjs - generate guides/use/commands.md and the
// per-command prose pages in guides/use/commands/ from the CLI's own
// Command records, so the reference cannot drift from the CLI.
//
//   node scripts/gen-commands.mjs           regenerate all generated pages
//   node scripts/gen-commands.mjs --check  fail if any committed page differs
//                                          from what args.gleam would generate
//
// The single source is the `help_commands` and `help_subcommands` records in
// languages/gmo/packages/gleam_cli/src/eyg/cli/args.gleam - `help_text()` renders them
// into the exact string `eyg --help` prints. A page is generated only for a
// record with `generated: True`; records with `generated: False` keep their
// hand-written prose page (or none) and the generator never touches it.
// Everything around a generated page (frontmatter, headings, see-also) is
// template in this script, so a regeneration never edits prose by hand and
// never loses it. Prose that cannot be generated comes from the record's
// `why` field (decision D6).

import { existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const root = dirname(dirname(fileURLToPath(import.meta.url)));
const source = join(root, "languages/gmo/packages/gleam_cli/src/eyg/cli/args.gleam");
const page = join(root, "guides/use/commands.md");
const pagesDir = join(root, "guides/use/commands");

// Read one double-quoted Gleam string literal starting at `from`, returning
// [value, index just past the closing quote].
function readString(text, from) {
  const open = text.indexOf('"', from);
  if (open === -1) throw new Error("no string literal");
  let i = open + 1;
  let value = "";
  while (i < text.length && text[i] !== '"') {
    if (text[i] === "\\" && i + 1 < text.length) {
      const next = text[i + 1];
      value += next === "n" ? "\n" : next === "t" ? "\t" : next;
      i += 2;
    } else {
      value += text[i];
      i += 1;
    }
  }
  return [value, i + 1];
}

// Read the string literals of a `key: [...]` list, starting at `from`, and
// return [strings, index just past the closing `]`]. String-aware: a line
// may itself contain `]`, e.g. `[args...]`.
function readStringList(text, from) {
  const open = text.indexOf("[", from);
  if (open === -1) throw new Error("no `[` for string list");
  let i = open + 1;
  const values = [];
  while (true) {
    if (i >= text.length) throw new Error("unterminated string list");
    if (text[i] === '"') {
      const [value, next] = readString(text, i);
      values.push(value);
      i = next;
    } else if (text[i] === "]") {
      return [values, i + 1];
    } else {
      i += 1;
    }
  }
}

function fieldString(block, key) {
  const at = block.indexOf(key + ":");
  if (at === -1) throw new Error("record missing field " + key);
  return readString(block, at)[0];
}

function fieldList(block, key) {
  const at = block.indexOf(key + ":");
  if (at === -1) throw new Error("record missing field " + key);
  return readStringList(block, at)[0];
}

function fieldOption(block, key) {
  const at = block.indexOf(key + ":");
  if (at === -1) throw new Error("record missing field " + key);
  const rest = block.slice(at + key.length + 1);
  const some = rest.indexOf('Some("');
  const none = rest.indexOf("None");
  if (some !== -1 && (none === -1 || some < none)) {
    return readString(rest, some)[0];
  }
  return null;
}

function fieldBool(block, key) {
  const at = block.indexOf(key + ":");
  if (at === -1) throw new Error("record missing field " + key);
  return block.slice(at + key.length + 1).includes("True");
}

// Parse every `Command(...)` record in a const block (the text between two
// markers) into a plain object.
function parseCommands(text, startMarker, endMarker) {
  const start = text.indexOf(startMarker);
  const end = text.indexOf(endMarker, start);
  if (start === -1 || end === -1) throw new Error("no " + startMarker);
  const body = text.slice(start, end);
  const blocks = body.split(/\n  Command\(/);
  return blocks
    .filter((block) => block.includes("name:"))
    .map((block) => ({
      name: fieldString(block, "name"),
      summary: fieldString(block, "summary"),
      lines: fieldList(block, "lines"),
      doc: fieldOption(block, "doc"),
      examples: fieldList(block, "examples"),
      why: fieldString(block, "why"),
      generated: fieldBool(block, "generated"),
    }));
}

function extractHelpTail(text) {
  const start = text.indexOf("pub const help_tail_lines");
  if (start === -1) throw new Error("no help_tail_lines in args.gleam");
  return readStringList(text, start)[0];
}

const slug = (name) => name.replace(/ /g, "-");

// Guide slugs derive from frontmatter `name` exactly as the website
// derives them (see languages/gmo/packages/website/src/website/routes/guides.gleam).
// Generated links are absolute /guides/<slug>: relative links break
// under trailing-slash URLs (languages/gmo/packages/website/test/website/guides_test.gleam).
function guideSlug(repoPath) {
  const text = readFileSync(join(root, repoPath), "utf8");
  const match = /^name:\s*(.+)$/m.exec(text);
  if (!match) throw new Error("no frontmatter name in " + repoPath);
  return match[1].trim().replace(/ /g, "-").replace(/_/g, "-").toLowerCase();
}

function guideLink(repoPath) {
  return "/guides/" + guideSlug(repoPath);
}

// Where a command's prose page lives, relative to guides/use/commands.md.
// Commands with a generated page link to it; the rest link to their
// hand-written page. Commands with neither stay unlinked.
const DOCS = {
  run: "guides/use/cli.md",
  eval: "guides/use/cli.md",
  check: "guides/use/cli.md",
  parse: "guides/use/cli.md",
  script: "guides/learn/writing_scripts.md",
  "<file>": "guides/learn/writing_scripts.md",
  "#<cid>": "guides/learn/writing_scripts.md",
  "@<pkg>": "guides/learn/writing_scripts.md",
  compile: "guides/use/compiling-to-javascript.md",
  elaborate: "guides/use/class_dictionaries.md",
  "--classes": "guides/use/class_dictionaries.md",
  share: "guides/use/packages.md",
  fetch: "guides/use/packages.md",
  publish: "guides/use/packages.md",
  packet: "guides/use/packages.md",
  signatory: "guides/use/managing_signatories.md",
};

function docLink(command) {
  if (command.generated) return "/guides/eyg-" + slug(command.name);
  const doc = DOCS[command.name];
  return doc ? guideLink(doc) : null;
}

// Render the help_commands lines as a Markdown list with each command name
// linked to its prose page. A fenced block cannot carry links (fences are
// literal), so the list is the linked form; the diagnostics and environment
// tail, which has no command to link, stays verbatim. Every line appears
// exactly once, in order, with its text unchanged apart from the link.
function linkedCommands(commands) {
  const byName = new Map(commands.map((c) => [c.name, c]));
  const out = [];
  for (const command of commands) {
    for (const line of command.lines) {
      const entry = /^  (\S+)(.*)$/.exec(line);
      if (!entry) {
        out.push("  " + line.trim());
        continue;
      }
      const [token, rest] = entry.slice(1);
      const target = byName.get(token);
      const link = target ? docLink(target) : null;
      if (token === "run" && /^ --answer(\s|$)/.test(rest)) {
        out.push("- [run --answer](" + guideLink("guides/build/extern.md") + ")" + rest.slice(" --answer".length));
      } else if (link) {
        const label = token.startsWith("<") || token.startsWith("#") || token.startsWith("@")
          ? "`" + token + "`"
          : token;
        out.push("- [" + label + "](" + link + ")" + rest);
      } else {
        out.push("- " + token + rest);
      }
    }
  }
  return out.join("\n");
}

// Preserved through regeneration: hand-maintained frontmatter that the
// generator does not own (e.g. the `languages:` tag). Everything else
// around the generated page is regenerated from source.
const preservedFrontmatter = ["languages"];

function preserveFrontmatter(existingPath, generated) {
  let existing = "";
  try { existing = readFileSync(existingPath, "utf8"); } catch { return generated; }
  const match = existing.match(/^---\n([\s\S]*?)\n---/);
  if (!match) return generated;
  const kept = match[1]
    .split("\n")
    .filter((line) => preservedFrontmatter.some((key) => line.startsWith(key + ":")));
  if (kept.length === 0) return generated;
  return generated.replace(/^---\n/, "---\n" + kept.join("\n") + "\n");
}

function verbatimTail(tailLines) {
  return tailLines.join("\n");
}

function renderIndex(commands, subcommands, tailLines) {
  const generatedSubs = subcommands.filter((c) => c.generated);
  const subList = generatedSubs
    .map((c) => "- [`eyg " + c.name + "`](/guides/eyg-" + slug(c.name) + ") - " + c.summary)
    .join("\n");
  return `---
name: Command reference
description: Every eyg command, flag and input form, generated from the CLI's own help text - the page that cannot drift from the binary.
group: Tooling
order: 270
---

# Command reference

\`eyg --help\` is the only place that lists every command, and a
hand-written copy of it drifts the moment a flag is added. This page is
generated from the \`help_commands\` records in
\`languages/gmo/packages/gleam_cli/src/eyg/cli/args.gleam\`, which \`help_text()\` renders
into the exact string the binary prints - by \`scripts/gen-commands.mjs\`. Regenerate with
\`node scripts/gen-commands.mjs\`; \`bin/agent/audit.sh\` fails when the
committed page differs from what the source would generate.

Links are absolute \`/guides/<slug>\` paths (slug = frontmatter \`name\`), as
the website serves guides under trailing-slash URLs.

## Commands

The list below is the \`commands:\` section of \`eyg --help\`, rendered one
entry per line with each command name linked to its prose page. A fenced
block cannot carry links - fences are literal - so this linked list, not a
fence, is the form that links; \`eyg --help\` still prints the raw text.
Every command with a prose page is linked here; the generated pages live
under the generated \`commands/\` pages. For how diagnostics travel on the failure channel, see
[The \`eyg\` command line](/guides/cli).

${linkedCommands(commands)}

## Subcommands

${subList}

## Diagnostics and environment

\`\`\`text
${verbatimTail(tailLines)}
\`\`\`
`;
}

// Example blocks synthesised for generated pages whose record carries no
// example of its own. Interactive commands get no block: there is no
// non-interactive form to run.
const SYNTH_EXAMPLES = {
  help: "eyg help run",
  version: "eyg version",
};

function renderCommandPage(command, order) {
  const example = command.examples[0] ?? SYNTH_EXAMPLES[command.name] ?? null;
  const seeAlso = command.doc
    ? "\n## See also\n\n- [" + command.doc + "](" + guideLink(command.doc) + ")\n"
    : "";
  const exampleSection = example
    ? "\n## Example\n\n```sh\n" + example + "\n```\n"
    : "\nThis command has no non-interactive example: it takes over the terminal.\n";
  return `---
name: eyg ${command.name}
description: ${command.summary}
group: Tooling
order: ${order}
---

# \`eyg ${command.name}\`

${command.why}

## Usage

\`\`\`text
${command.lines.join("\n")}
\`\`\`
${exampleSection}${seeAlso}`;
}

const sourceText = readFileSync(source, "utf8");
const commands = parseCommands(sourceText, "pub const help_commands", "pub const help_subcommands");
const subcommands = parseCommands(sourceText, "pub const help_subcommands", "pub const help_header");
const tailLines = extractHelpTail(sourceText);

const index = renderIndex(commands, subcommands, tailLines);
const generated = [...commands, ...subcommands].filter((c) => c.generated);
const pages = generated.map((command, i) => ({
  path: join(pagesDir, slug(command.name) + ".md"),
  text: renderCommandPage(command, 280 + i),
}));

// Keep hand-maintained frontmatter (languages:) across regeneration.
const preservedIndex = preserveFrontmatter(page, index);
const preservedPages = pages.map(({ path, text }) => ({
  path,
  text: preserveFrontmatter(path, text),
}));

if (process.argv.includes("--check")) {
  const check = (label, path, wanted) => {
    let current;
    try {
      current = readFileSync(path, "utf8");
    } catch {
      console.error("FAIL  " + label + " is missing - regenerate with node scripts/gen-commands.mjs");
      process.exit(1);
    }
    if (current !== wanted) {
      console.error("FAIL  " + label + " is stale - regenerate with node scripts/gen-commands.mjs");
      process.exit(1);
    }
  };
  check("guides/use/commands.md", page, preservedIndex);
  for (const { path, text } of preservedPages) {
    const label = "guides/use/commands/" + path.slice(pagesDir.length + 1);
    check(label, path, text);
  }
  console.log(
    "commands.md and " + pages.length + " command pages are current with args.gleam",
  );
} else {
  writeFileSync(page, preservedIndex);
  mkdirSync(pagesDir, { recursive: true });
  for (const { path, text } of preservedPages) writeFileSync(path, text);
  console.log(
    "wrote guides/use/commands.md and " + pages.length + " command pages",
  );
}
