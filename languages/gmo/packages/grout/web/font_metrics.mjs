// The single FontMetrics source (AI-7, plan option (b)): Gleam stays
// in grapheme columns/rows; this one host function measures the
// canvas once and every overlay — app.mjs's draw and ui_smoke's
// extent checks — converts through it. Classic script (no module
// syntax) so app.mjs can import it for its side effect and
// ui_smoke can load it with addScriptTag; it installs
// globalThis.measureFontMetrics.
globalThis.measureFontMetrics = function measureFontMetrics(canvas) {
  // Char width is measured from a probe span appended to the
  // canvas, so it inherits the canvas font; never assume it.
  const probe = document.createElement("span");
  probe.textContent = "0000000000";
  canvas.appendChild(probe);
  const col_width = probe.getBoundingClientRect().width / 10;
  probe.remove();
  const cs = getComputedStyle(canvas);
  // lineHeight may be unitless ("1.8"), in which case it is a
  // multiple of fontSize — parseFloat alone would read it as
  // 1.8 *pixels* and squash every highlight overlay to a thin
  // sliver. index.html pins `line-height: 1.8`, so keep the branch.
  const row_height = cs.lineHeight.endsWith("px")
    ? parseFloat(cs.lineHeight)
    : parseFloat(cs.lineHeight) * parseFloat(cs.fontSize);
  return {
    col_width,
    row_height,
    pad_left: parseFloat(cs.paddingLeft) || 0,
    pad_top: parseFloat(cs.paddingTop) || 0,
  };
};
