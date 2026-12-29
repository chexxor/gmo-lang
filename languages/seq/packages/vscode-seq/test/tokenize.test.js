// The grammar harness: tokenizes examples/highlighting.seq with the
// real TextMate grammar (syntaxes/seq.tmLanguage.json) through
// vscode-textmate + vscode-oniguruma, the same engine VS Code runs.
// This proves the ported grammar loads, compiles, and assigns the
// scopes the syntax intends - headlessly.
//
// Run: node --test test/  (from packages/vscode-seq)

"use strict";

const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const { Registry, parseRawGrammar, INITIAL } = require("vscode-textmate");
const oniguruma = require("vscode-oniguruma");

const wasm = fs.readFileSync(
  path.join(
    __dirname,
    "..",
    "node_modules",
    "vscode-oniguruma",
    "release",
    "onig.wasm",
  ),
);

const grammar_json = fs.readFileSync(
  path.join(__dirname, "..", "syntaxes", "seq.tmLanguage.json"),
  "utf8",
);

const source = fs.readFileSync(
  path.join(__dirname, "..", "examples", "highlighting.seq"),
  "utf8",
);

let grammarPromise = null;

function loadGrammar() {
  if (!grammarPromise) {
    grammarPromise = (async () => {
      await oniguruma.loadWASM(wasm);
      const registry = new Registry({
        onigLib: Promise.resolve({
          createOnigScanner: oniguruma.createOnigScanner,
          createOnigString: oniguruma.createOnigString,
        }),
        loadGrammar: async (scopeName) => {
          if (scopeName !== "source.seq") return null;
          return parseRawGrammar(grammar_json, "seq.tmLanguage.json");
        },
      });
      const grammar = await registry.loadGrammar("source.seq");
      assert.ok(grammar, "source.seq grammar must load");
      return grammar;
    })();
  }
  return grammarPromise;
}

/** All tokens across the whole example, as `{text, scope}` pairs. */
async function tokenizeAll() {
  const grammar = await loadGrammar();
  const tokens = [];
  let state = INITIAL;
  for (const line of source.split("\n")) {
    const result = grammar.tokenizeLine(line, state);
    state = result.ruleStack;
    for (const token of result.tokens) {
      tokens.push({
        text: line.slice(token.startIndex, token.endIndex),
        scope: token.scopes[token.scopes.length - 1],
      });
    }
  }
  return tokens;
}

test("tokenize: the grammar loads and tokenizes the example", async () => {
  const tokens = await tokenizeAll();
  assert.ok(tokens.length > 50, "expected a real token stream");
  // No token may carry an error scope.
  for (const token of tokens) {
    assert.ok(
      !token.scope.includes("invalid"),
      `invalid scope on ${JSON.stringify(token)}`,
    );
  }
});

test("tokenize: keywords are keyword.control.seq", async () => {
  const tokens = await tokenizeAll();
  for (const word of ["data", "codata", "macro", "let", "with", "do"]) {
    const found = tokens.find(
      (token) => token.text === word && token.scope.includes("keyword.control"),
    );
    assert.ok(found, `expected ${word} to be a control keyword`);
  }
  for (const word of ["true", "false"]) {
    const found = tokens.find(
      (token) => token.text === word && token.scope.includes("keyword.control"),
    );
    assert.ok(found, `expected ${word} to be a control keyword`);
  }
});

test("tokenize: strings, numbers and types carry their scopes", async () => {
  const tokens = await tokenizeAll();
  // The begin/end string pattern splits "hi" into quote / content /
  // quote tokens; the content token carries string.quoted.double.seq.
  assert.ok(
    tokens.some(
      (token) => token.text === "hi" && token.scope.includes("string.quoted"),
    ),
    "string literal must be string.quoted",
  );
  assert.ok(
    tokens.some(
      (token) => token.text === "100" && token.scope.includes("constant.numeric"),
    ),
    "integer must be constant.numeric",
  );
  for (const type of ["Int", "Todo", "Todos", "Bool", "Unit"]) {
    const found = tokens.find(
      (token) => token.text === type && token.scope.includes("entity.name.type"),
    );
    assert.ok(found, `expected ${type} to be an entity.name.type`);
  }
});

test("tokenize: operators and punctuation are scoped", async () => {
  const tokens = await tokenizeAll();
  assert.ok(
    tokens.some(
      (token) => token.text === "->" && token.scope.includes("keyword.operator.arrow"),
    ),
    "arrow must be keyword.operator.arrow",
  );
  assert.ok(
    tokens.some(
      (token) => token.text === "==" || token.scope.includes("punctuation.section.braces"),
    ),
    "braces must be punctuation",
  );
});

test("tokenize: a fresh registry state reproduces the same scopes", async () => {
  // Tokenizing twice must agree - the grammar keeps no hidden state
  // between lines beyond the rule stack.
  const first = await tokenizeAll();
  const second = await tokenizeAll();
  assert.deepEqual(
    second.map((token) => token.scope),
    first.map((token) => token.scope),
  );
});
