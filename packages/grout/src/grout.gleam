/// grout - a tile-based visual editor with typed holes.
///
/// The milestone plan lives in `docs/plan/structured-editors/grout.md`: the
/// operator rulings O-G1-O-G5 (2026-12-18) and the expert-review disposition
/// are recorded there. This package is the pre-V0 skeleton: package shape per
/// O-G1 (pure core + Lustre app shell, javascript target, in-repo deps only),
/// dependency list per O-G4-A (holes + tiles as packages; morph,
/// gleam_analysis and lustre materialize at V0.0/V1, V4 and the app shell
/// respectively). Work items V0.0+ land code here; nothing runs yet.
pub fn package_name() -> String {
  "grout"
}
