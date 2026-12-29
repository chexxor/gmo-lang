//// The pantry's records macro module, run as a script under
//// the gmo CLI: `dist/gmo script eyg_packages/pantry/records_macros.gmo`
//// exercises all nine transformers (merge, apply_patch, pick,
//// omit, field_get, field_set, field_insert, field_wrap,
//// field_branch) plus the encoding helpers they walk, and
//// exits 0 only when every expectation holds. This is the
//// pantry test for the macros: the root `entry.eyg` suite
//// runs under an upstream binary, where transformers do not
//// expand, so the macro tests cannot live in
//// `eyg_packages/pantry/test.eyg`.

import eyg/cli/helpers
import eyg/cli/report
import eyg/cli/script
import loam/sandbox
import simplifile
import touch_grass/source

pub fn pantry_records_macros_script_test() {
  let assert Ok(code) =
    simplifile.read("../../../../eyg_packages/pantry/records_macros.gmo")
  let assert #(sandbox.Returned(return), _) =
    script.execute(source.Code(code), [], helpers.config, report.Text)
    |> sandbox.run(sandbox.sandbox())
  let assert Ok(0) = return
}
