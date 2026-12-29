# Studio preset load/save research — host-only or new effect?

Date: 2026-12-24. Survey only; no code in this note changes behaviour.
Method: Kagi search over vendor/MDN/WICG docs and Hazel's own repo,
plus a read of grout's current host/core split (`src/grout/storage.gleam`,
`web/app.mjs` handlers at `$("#save")`/`$("#load")`/`$("#export")`/`$("#import")`,
autosave at `autosaveDraft()`). Every claim below traces to a source listed
at the end; prevalence is judged from those sources, not measured.

## Where grout stands today (local fact)

- The core is text-in/text-out: `storage.save` encodes a document,
  `storage.load_state` decodes it back into editor state. It knows no
  filesystem, network, or browser API.
- The host (`web/app.mjs`) moves that text: `localStorage` keys
  `grout-saved-doc` (explicit Save/Load) and `grout-draft` (autosave on
  every change, restored on reload), plus an export/import textarea
  (paste-in, copy-out). No `fetch`, no file picker, no credentials.

So every mechanism surveyed below is a *host* transport for text the core
already produces/consumes. That fact decides most of the question.

## Ranked survey

| Rank | Mechanism | Prevalence (evidence) | Implementation cost in grout | Verdict |
| --- | --- | --- | --- | --- |
| 1 | Local files via File System Access API (`showOpenFilePicker` / `showSaveFilePicker`, handle-based read/write) | The browser-IDE default where supported: vscode.dev loads local folders/files through it, falling back to single-file open where unsupported (VS Code docs, 2026-12-15). Chromium 86+ (Chrome/Edge/Opera); Safari/Firefox do not ship the local-disk pickers (MDN `showOpenFilePicker`, caniuse: limited availability, ~77% global). | Low: host-only. Pick a handle → `handle.getFile().text()` → `storageLoadState`; save → `createWritable().write(storageSave(doc))`. Keep the handle in host state; re-pick each session (browser rule). ~50–80 lines of host JS + feature-detect fallback to download/paste. | **Build first, host-only.** Chromium-only, so it must degrade, not replace. |
| 2 | Browser-local autosave (IndexedDB, localStorage fallback) | Hazel: autosave writes changed items to IndexedDB on settle, with a localStorage journal for page-leave edits (hazel PR #2668, issue #3232). grout already does the localStorage half. | Very low: already present. IndexedDB upgrade is host-only storage of the same `storage.save` text; only cost is quota/failure surfacing (Hazel #3232 shows the failure mode is silent unless handled). | **Keep; optionally upgrade draft store to IndexedDB, host-only.** |
| 3 | Paste / URL fetch (read-only) | Ubiquitous and trivial in browser editors: paste text; fetch a raw URL (`raw.githubusercontent.com`, any `fetch`-able text URL) and load it. vscode.dev opens GitHub repos by URL (`vscode.dev/github/owner/repo`), though that is a server-backed extension, not plain fetch. | Very low: host-only. `fetch(url).then(r => r.text())` → `storageLoadState`; paste is the existing textarea. No auth for public raw URLs. | **Build, host-only.** Covers "load from a link" without any credential. |
| 4 | GitHub API write (Contents API, base64, `repo`-scoped token) | Real but credential-bound: docs require an OAuth/PAT with `repo` scope for create/modify/delete (GitHub REST contents docs). Browser editors that write to GitHub (e.g. GitHub Repositories extension) run server-side or with user tokens; plain-browser writes put a long-lived token in the page. | Medium-high: host-only technically (JSON + `Authorization` header), but the cost is security, not code — token custody, scope, revocation, commit-message/conflict handling, rate limits. | **Defer; policy/credential decision, not a build.** Do not ship a token-in-browser write path without an operator decision. |
| 5 | WebDAV (PROPFIND/PUT/GET, Basic/digest auth) | Niche for *browser* editors: Nextcloud documents WebDAV fully, but its audience is desktop/mobile sync clients, not web editors. No mainstream browser code editor surveyed uses it as its primary save. | Medium: host-only `fetch` with `PUT` works where CORS allows, but server CORS, auth schemes, and directory listing make it the fiddliest transport for the least prevalence. | **Defer.** Lowest priority; revisit only if a self-hosted store is requested. |

## Decision

**The studio preset is host-only.** No new EYG effect and no policy
change are needed for ranks 1–3: they are host transports over text that
`storage.save`/`load_state` already produce and consume, exactly as the
existing `localStorage` and textarea paths are. grout's D4 boundary
(core decides, host presents/moves) is preserved — the palette entries
for Open/Save would dispatch host handlers, not new `Key`/`Command`
constructors, the same way the existing Save/Load buttons do.

A new effect would only enter the picture if load/save moves *into*
EYG programs run by the CLI/loam runtime (where `ReadFile`/`WriteFile`
already exist) or if a remote write (GitHub API / WebDAV) is to be
driven from EYG code rather than host JS. Both are out of scope here:
the git/remote-filesystem question stays deferred until an operator
decision on credential custody, and the studio preset ships the
host-only transports (FS Access with download/paste fallback,
paste/URL load, local autosave).

## Sources (fetched 2026-12-24 via Kagi)

- VS Code for the Web — File System API, GitHub-by-URL:
  https://code.visualstudio.com/docs/remote/vscode-web
- MDN `showOpenFilePicker` (limited availability, secure context):
  https://developer.mozilla.org/en-US/docs/Web/API/Window/showOpenFilePicker
- Chrome for Developers, File System Access API:
  https://developer.chrome.com/docs/capabilities/web-apis/file-system-access
- WICG file-system-access EXPLAINER:
  https://github.com/WICG/file-system-access/blob/main/EXPLAINER.md
- Hazel autosave journal / IndexedDB failure:
  https://github.com/hazelgrove/hazel/pull/2668 ,
  https://github.com/hazelgrove/hazel/issues/3232
- GitHub REST contents (base64, `repo` scope):
  https://docs.github.com/rest/repos/contents
- Nextcloud WebDAV support:
  https://docs.nextcloud.com/server/stable/user_manual/en/files/access_webdav.html
- Local: `packages/grout/src/grout/storage.gleam`,
  `packages/grout/web/app.mjs` (Save/Load/Export/Import handlers,
  `autosaveDraft`).
