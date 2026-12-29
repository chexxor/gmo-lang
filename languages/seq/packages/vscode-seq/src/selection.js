// Structural selection and transformation commands over the SEQ LSP
// (`seq lsp` in packages/seq_compiler). The SEQ analogue of the EYG
// adapter's SelectionController: it consumes the server's structural
// requests and never reimplements them - the logic lives in
// seq/surface.gleam, and the headless adapter test proves the wire
// discipline without VS Code.
//
// State: the current selection's path per document uri, so
// selectParent/selectChild can grow and shrink what the last request
// returned. A transformation (wrap/abstract/clear/insertSibling and
// the chain surgery) replaces the whole document, so the path it
// named is stale afterwards and is cleared. The kind picker
// (wrapKinds) reads the server's applicability answers and never
// decides them here.
//
// SEQ differences from EYG, by design: there is no effect surface to
// install handlers or perform calls against (SEQ surfaces effects as
// capability bindings - `with cap: T = handler do body` - not as
// perform calls), no import syntax to add imports to, and no
// cross-file resolution for go-to-definition. The commands that
// remain are the structural ones, and they are the same shape.

"use strict";

const { offsetAt, positionAt } = require("./offsets");

class SelectionController {
  /**
   * @param {object} options
   * @param {{sendRequest: (method: string, params: object) => Promise<*>}} options.client
   * @param {object} options.editor - activeDocument(), cursor(),
   *   selection(), setSelection(start, end), replaceDocumentText(text),
   *   reportError(message)
   */
  constructor({ client, editor }) {
    this.client = client;
    this.editor = editor;
    // uri -> the path of the current structural selection.
    this.paths = new Map();
  }

  /**
   * Select the innermost node under the cursor. The entry point every
   * structural selection starts from.
   */
  async selectNode() {
    const doc = this.editor.activeDocument();
    if (!doc) return;
    const cursor = this.editor.cursor();
    const result = await this.request("seq/selectNode", {
      textDocument: { uri: doc.uri },
      offset: offsetAt(doc.text, cursor.line, cursor.character),
    });
    this.apply(doc, result);
  }

  /**
   * Grow the selection one step up the tree. The server's root is its
   * own parent, so this never dead-ends; with no selection yet, it
   * says so.
   */
  async selectParent() {
    const doc = this.editor.activeDocument();
    if (!doc) return;
    const path = this.paths.get(doc.uri);
    if (!path) {
      this.editor.reportError(
        "no structural selection yet - run SEQ: Select Node first",
      );
      return;
    }
    const result = await this.request("seq/selectParent", {
      textDocument: { uri: doc.uri },
      path,
    });
    this.apply(doc, result);
  }

  /**
   * Shrink the selection one step down, at the cursor. At a leaf the
   * selection is unchanged - the server's fixed point.
   */
  async selectChild() {
    const doc = this.editor.activeDocument();
    if (!doc) return;
    const path = this.paths.get(doc.uri);
    if (!path) {
      this.editor.reportError(
        "no structural selection yet - run SEQ: Select Node first",
      );
      return;
    }
    const cursor = this.editor.cursor();
    const result = await this.request("seq/selectChild", {
      textDocument: { uri: doc.uri },
      path,
      offset: offsetAt(doc.text, cursor.line, cursor.character),
    });
    this.apply(doc, result);
  }

  /**
   * Remember the node at `offset` as the selection WITHOUT moving the
   * editor's selection: the code action provider asks what is
   * applicable at the lightbulb's position, and the commands then act
   * on that node. No selection change, no report - a null answer
   * means the position has no node, and the caller simply offers
   * nothing.
   */
  async pathAt(offset) {
    const doc = this.editor.activeDocument();
    if (!doc) return null;
    // Silent on purpose: the code action provider asks this on every
    // Ctrl+., and a broken document must not answer with a warning box.
    let result = null;
    try {
      result = await this.client.sendRequest("seq/selectNode", {
        textDocument: { uri: doc.uri },
        offset,
      });
    } catch {
      result = null;
    }
    if (!result || !result.path) return null;
    this.paths.set(doc.uri, result.path);
    return result.path;
  }

  /**
   * Wrap the selected node in a record field (`kind` "record") or a
   * `let` binding (`kind` "let", type from the membrane). The server
   * answers with the whole transformed document; a refusal (-32602)
   * names why and is reported, never guessed.
   */
  async wrap(kind, label) {
    const doc = this.editor.activeDocument();
    if (!doc) return;
    const path = this.paths.get(doc.uri);
    if (!path) {
      this.editor.reportError(
        "no structural selection yet - run SEQ: Select Node first",
      );
      return;
    }
    const result = await this.request("seq/wrap", {
      textDocument: { uri: doc.uri },
      path,
      kind,
      label,
    });
    this.transform(doc, result);
  }

  /**
   * Extract the selected node into `let name: T = <node>; <body>`
   * (commands.md `abstract`). Same wire shape and discipline as wrap.
   */
  async abstract(name) {
    const doc = this.editor.activeDocument();
    if (!doc) return;
    const path = this.paths.get(doc.uri);
    if (!path) {
      this.editor.reportError(
        "no structural selection yet - run SEQ: Select Node first",
      );
      return;
    }
    const result = await this.request("seq/abstract", {
      textDocument: { uri: doc.uri },
      path,
      name,
    });
    this.transform(doc, result);
  }

  /**
   * The kind picker's input: every wrap kind with its applicability
   * and reason, in the server's order. Returns the result for the
   * command to pick from; a refusal is reported by request() and
   * answers null here.
   */
  async wrapKinds() {
    const doc = this.editor.activeDocument();
    if (!doc) return null;
    const path = this.paths.get(doc.uri);
    if (!path) {
      this.editor.reportError(
        "no structural selection yet - run SEQ: Select Node first",
      );
      return null;
    }
    return this.request("seq/wrapKinds", {
      textDocument: { uri: doc.uri },
      path,
    });
  }

  /**
   * Clear the selected node: the server replaces it with a hole.
   * Same wire shape and discipline as wrap; a refusal (a declaration
   * path, say) names why and is reported, never guessed.
   */
  async clear() {
    const doc = this.editor.activeDocument();
    if (!doc) return;
    const path = this.paths.get(doc.uri);
    if (!path) {
      this.editor.reportError(
        "no structural selection yet - run SEQ: Select Node first",
      );
      return;
    }
    const result = await this.request("seq/clear", {
      textDocument: { uri: doc.uri },
      path,
    });
    this.transform(doc, result);
  }

  /**
   * Insert a hole as the sibling right after the selected node: a
   * call argument after an argument, a `hole{n}: _` field after a
   * field, a `hole{n} = _` method after a method. Same wire shape
   * and discipline as wrap.
   */
  async insertSibling() {
    const doc = this.editor.activeDocument();
    if (!doc) return;
    const path = this.paths.get(doc.uri);
    if (!path) {
      this.editor.reportError(
        "no structural selection yet - run SEQ: Select Node first",
      );
      return;
    }
    const result = await this.request("seq/insertSibling", {
      textDocument: { uri: doc.uri },
      path,
    });
    this.transform(doc, result);
  }

  // The chain tier: the selected node is a member of a chain - a call's
  // argument spine, a record's fields, a case's arms or a codata
  // value's methods - and the server does the dispatch (member_at
  // decides which chain the path lands in). Same wire shape and
  // discipline as wrap: the path is remembered, the answer replaces
  // the document, the path is cleared, and a refusal (-32602) is
  // reported with its reason, never applied.

  /**
   * Insert a new member into the chain at the selected node. `label`
   * names the new binding, field, arm or method; argument inserts
   * ignore it and send an empty string. The server answers with the
   * whole transformed document.
   */
  async insertMember(label) {
    const doc = this.editor.activeDocument();
    if (!doc) return;
    const path = this.paths.get(doc.uri);
    if (!path) {
      this.editor.reportError(
        "no structural selection yet - run SEQ: Select Node first",
      );
      return;
    }
    const result = await this.request("seq/insertMember", {
      textDocument: { uri: doc.uri },
      path,
      label,
    });
    this.transform(doc, result);
  }

  /**
   * Remove the selected chain member. A `let` at the selection is
   * unwrapped instead. Same wire shape and discipline as wrap.
   */
  async removeMember() {
    const doc = this.editor.activeDocument();
    if (!doc) return;
    const path = this.paths.get(doc.uri);
    if (!path) {
      this.editor.reportError(
        "no structural selection yet - run SEQ: Select Node first",
      );
      return;
    }
    const result = await this.request("seq/removeMember", {
      textDocument: { uri: doc.uri },
      path,
    });
    this.transform(doc, result);
  }

  /**
   * Move the selected member one position up in its chain. Same wire
   * shape and discipline as wrap.
   */
  async moveUp() {
    const doc = this.editor.activeDocument();
    if (!doc) return;
    const path = this.paths.get(doc.uri);
    if (!path) {
      this.editor.reportError(
        "no structural selection yet - run SEQ: Select Node first",
      );
      return;
    }
    const result = await this.request("seq/moveUp", {
      textDocument: { uri: doc.uri },
      path,
    });
    this.transform(doc, result);
  }

  /**
   * Move the selected member one position down in its chain: the
   * mirror of moveUp. Same wire shape and discipline as wrap.
   */
  async moveDown() {
    const doc = this.editor.activeDocument();
    if (!doc) return;
    const path = this.paths.get(doc.uri);
    if (!path) {
      this.editor.reportError(
        "no structural selection yet - run SEQ: Select Node first",
      );
      return;
    }
    const result = await this.request("seq/moveDown", {
      textDocument: { uri: doc.uri },
      path,
    });
    this.transform(doc, result);
  }

  async request(method, params) {
    try {
      return await this.client.sendRequest(method, params);
    } catch (error) {
      this.editor.reportError(`SEQ structural selection: ${error.message}`);
      return null;
    }
  }

  // A transformation replaced the document: the text it returned
  // becomes the document, and the path that named a node in the old
  // text no longer exists, so it is cleared - the next selectParent
  // says "select first" rather than growing a path into text that is
  // no longer there.
  transform(doc, result) {
    if (!result || typeof result.text !== "string") return;
    this.editor.replaceDocumentText(result.text);
    this.paths.delete(doc.uri);
  }

  apply(doc, result) {
    if (!result) return;
    this.paths.set(doc.uri, result.path);
    const start = positionAt(doc.text, result.span[0]);
    const end = positionAt(doc.text, result.span[1]);
    this.editor.setSelection(start, end);
  }
}

module.exports = { SelectionController };
