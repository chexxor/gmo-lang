// Structural selection and transformation commands over the EYG LSP
// (weave W1.5 + W2.3 + W3, docs/plan/structured-editors/weave.md).
//
// The adapter consumes the server's selection and transformation requests -
// it does not reimplement them (weave pitfall 3). State: the current
// selection's path per document uri, so selectParent/selectChild can grow
// and shrink what the last request returned. A transformation
// (wrap/abstract/clear/insertSibling) replaces the whole document, so the
// path it named is stale afterwards and is cleared. The kind picker
// (wrapKinds) reads the server's applicability answers and never decides
// them here.
//
// The client and the editor are injected: the headless adapter test drives
// this controller with a fake client and a fake editor, no vscode involved.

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
    const result = await this.request("eyg/selectNode", {
      textDocument: { uri: doc.uri },
      offset: offsetAt(doc.text, cursor.line, cursor.character),
    });
    this.apply(doc, result);
  }

  /**
   * Grow the selection one step up the tree. The server's root is its own
   * parent, so this never dead-ends; with no selection yet, it says so.
   */
  async selectParent() {
    const doc = this.editor.activeDocument();
    if (!doc) return;
    const path = this.paths.get(doc.uri);
    if (!path) {
      this.editor.reportError(
        "no structural selection yet - run EYG: Select Node first",
      );
      return;
    }
    const result = await this.request("eyg/selectParent", {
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
        "no structural selection yet - run EYG: Select Node first",
      );
      return;
    }
    const cursor = this.editor.cursor();
    const result = await this.request("eyg/selectChild", {
      textDocument: { uri: doc.uri },
      path,
      offset: offsetAt(doc.text, cursor.line, cursor.character),
    });
    this.apply(doc, result);
  }

  /**
   * Grow a text range to the node that encloses it whole. An empty range
   * (the cursor) is a one-byte range. VS Code's range end is exclusive; the
   * server's is inclusive, so the last byte is sent as end - 1.
   */
  async expandSelection() {
    const doc = this.editor.activeDocument();
    if (!doc) return;
    const range = this.editor.selection();
    const start = offsetAt(doc.text, range.start.line, range.start.character);
    const end =
      range.end.line > range.start.line ||
      range.end.character > range.start.character
        ? offsetAt(doc.text, range.end.line, range.end.character) - 1
        : start;
    const result = await this.request("eyg/expandSelection", {
      textDocument: { uri: doc.uri },
      start,
      end,
    });
    this.apply(doc, result);
  }

  /**
   * Remember the node at `offset` as the selection WITHOUT moving the
   * editor's selection (weave W3.7): the code action provider asks what is
   * applicable at the lightbulb's position, and the commands then act on
   * that node. No selection change, no report - a null answer means the
   * position has no node, and the caller simply offers nothing.
   */
  async pathAt(offset) {
    const doc = this.editor.activeDocument();
    if (!doc) return null;
    // Silent on purpose: the code action provider asks this on every
    // Ctrl+., and a broken document must not answer with a warning box.
    let result = null;
    try {
      result = await this.client.sendRequest("eyg/selectNode", {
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
   * Wrap the selected node in a commands.md shape (weave W2.3). `kind` is
   * "lambda", "list" or "record"; `label` is the parameter or field name
   * (unused for "list"). The server answers with the whole transformed
   * document; a refusal (-32602) names why and is reported, never guessed.
   */
  async wrap(kind, label) {
    const doc = this.editor.activeDocument();
    if (!doc) return;
    const path = this.paths.get(doc.uri);
    if (!path) {
      this.editor.reportError(
        "no structural selection yet - run EYG: Select Node first",
      );
      return;
    }
    const result = await this.request("eyg/wrap", {
      textDocument: { uri: doc.uri },
      path,
      kind,
      label,
    });
    this.transform(doc, result);
  }

  /**
   * Extract let (commands.md `abstract`): bind the selected node to `name`.
   * Same wire shape and discipline as wrap.
   */
  async abstract(name) {
    const doc = this.editor.activeDocument();
    if (!doc) return;
    const path = this.paths.get(doc.uri);
    if (!path) {
      this.editor.reportError(
        "no structural selection yet - run EYG: Select Node first",
      );
      return;
    }
    const result = await this.request("eyg/abstract", {
      textDocument: { uri: doc.uri },
      path,
      name,
    });
    this.transform(doc, result);
  }

  /**
   * The kind picker's input (weave W3.3): every wrap kind with its
   * applicability, its reason and - for the kinds that leave a hole -
   * whether the hole type-checks, in the server's order. Returns the
   * result for the command to pick from; a refusal is reported by
   * request() and answers null here.
   */
  async wrapKinds() {
    const doc = this.editor.activeDocument();
    if (!doc) return null;
    const path = this.paths.get(doc.uri);
    if (!path) {
      this.editor.reportError(
        "no structural selection yet - run EYG: Select Node first",
      );
      return null;
    }
    return this.request("eyg/wrapKinds", {
      textDocument: { uri: doc.uri },
      path,
    });
  }

  /**
   * Clear the selected node (weave W3.2): the server replaces it with a
   * hole. Same wire shape and discipline as wrap; a refusal (a name slot,
   * say) names why and is reported, never guessed.
   */
  async clear() {
    const doc = this.editor.activeDocument();
    if (!doc) return;
    const path = this.paths.get(doc.uri);
    if (!path) {
      this.editor.reportError(
        "no structural selection yet - run EYG: Select Node first",
      );
      return;
    }
    const result = await this.request("eyg/clear", {
      textDocument: { uri: doc.uri },
      path,
    });
    this.transform(doc, result);
  }

  /**
   * Insert a sibling hole above the selected node (weave W3.4): a
   * `let _ = todo` on the selected node's line. Same wire shape and
   * discipline as wrap.
   */
  async insertSibling() {
    const doc = this.editor.activeDocument();
    if (!doc) return;
    const path = this.paths.get(doc.uri);
    if (!path) {
      this.editor.reportError(
        "no structural selection yet - run EYG: Select Node first",
      );
      return;
    }
    const result = await this.request("eyg/insertSibling", {
      textDocument: { uri: doc.uri },
      path,
    });
    this.transform(doc, result);
  }

  // The chain tier (weave M3, W3.5/W3.6): the selected node is a member of
  // a chain - a let block, a list, a call's argument spine, a match or a
  // case - and the server does the dispatch (chain_kind decides which chain
  // the path lands in). Same wire shape and discipline as wrap: the path is
  // remembered, the answer replaces the document, the path is cleared, and
  // a refusal (-32602) is reported with its reason, never applied.

  /**
   * Insert a new member after the selected one (W3.5). `label` names the
   * new binding or field; list and argument inserts ignore it and send an
   * empty string. The server answers with the whole transformed document.
   */
  async insertMember(label) {
    const doc = this.editor.activeDocument();
    if (!doc) return;
    const path = this.paths.get(doc.uri);
    if (!path) {
      this.editor.reportError(
        "no structural selection yet - run EYG: Select Node first",
      );
      return;
    }
    const result = await this.request("eyg/insertMember", {
      textDocument: { uri: doc.uri },
      path,
      label,
    });
    this.transform(doc, result);
  }

  /**
   * Remove the selected chain member together with exactly one separator
   * comma (W3.5). Same wire shape and discipline as wrap.
   */
  async removeMember() {
    const doc = this.editor.activeDocument();
    if (!doc) return;
    const path = this.paths.get(doc.uri);
    if (!path) {
      this.editor.reportError(
        "no structural selection yet - run EYG: Select Node first",
      );
      return;
    }
    const result = await this.request("eyg/removeMember", {
      textDocument: { uri: doc.uri },
      path,
    });
    this.transform(doc, result);
  }

  /**
   * Move the selected binding one position up (W3.6): the server allows it
   * only when the mover does not reference the binding it jumps over. Same
   * wire shape and discipline as wrap.
   */
  async moveUp() {
    const doc = this.editor.activeDocument();
    if (!doc) return;
    const path = this.paths.get(doc.uri);
    if (!path) {
      this.editor.reportError(
        "no structural selection yet - run EYG: Select Node first",
      );
      return;
    }
    const result = await this.request("eyg/moveUp", {
      textDocument: { uri: doc.uri },
      path,
    });
    this.transform(doc, result);
  }

  /**
   * Move the selected binding one position down (W3.6): the mirror of
   * moveUp, checked the same way. Same wire shape and discipline as wrap.
   */
  async moveDown() {
    const doc = this.editor.activeDocument();
    if (!doc) return;
    const path = this.paths.get(doc.uri);
    if (!path) {
      this.editor.reportError(
        "no structural selection yet - run EYG: Select Node first",
      );
      return;
    }
    const result = await this.request("eyg/moveDown", {
      textDocument: { uri: doc.uri },
      path,
    });
    this.transform(doc, result);
  }

  async request(method, params) {
    try {
      return await this.client.sendRequest(method, params);
    } catch (error) {
      this.editor.reportError(`EYG structural selection: ${error.message}`);
      return null;
    }
  }

  // A transformation replaced the document: the text it returned becomes the
  // document, and the path that named a node in the old text no longer
  // exists, so it is cleared - the next selectParent says "select first"
  // rather than growing a path into text that is no longer there.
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