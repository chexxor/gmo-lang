//// The `eyg/classes/1` tenant: class tables that travel with a release.
////
//// A classes attachment is a class table (the JSON `class_table` reads)
//// hashed under the `eyg/classes/1` codec. Elaboration reads only the
//// *entry release descriptor's* classes attachments whose `for` is the
//// entry module CID named in that descriptor - never a whole-store
//// scan, so a rogue attachment for a foreign module is unreachable and
//// an uninstalled packet's table is invisible. An explicit `--classes`
//// override, when given, is recorded in the provenance report beside
//// the descriptor table it overrides.

import eyg/analysis/class_/canonical
import eyg/analysis/class_/elaborate
import eyg/cli/internal/bundle
import eyg/cli/internal/class_table
import gleam/bit_array
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/string
import loam/store
import loam/system
import multiformats/cid/v1

/// The elaborator version pinned in provenance reports. Bumped whenever
/// the pass's selection rules change, so two reports from different
/// elaborators never compare equal by accident.
pub const elaborator_version = "eyg/analysis/class_/elaborate/1"

/// The classes attachments of a descriptor for one entry module, in
/// descriptor order. Attachments for other modules, and attachments of
/// other tags, are not classes for this entry.
pub fn classes_attachments(
  descriptor: bundle.Descriptor,
  entry: v1.Cid,
) -> List(bundle.Attachment) {
  list.filter(descriptor.attachments, fn(attachment) {
    attachment.tag == "eyg/classes/1"
    && v1.to_string(attachment.for) == v1.to_string(entry)
  })
}

/// Load the classes table the entry release descriptor names for
/// `entry`, from the store. Returns the decoded classes, the canonical
/// instances, and the CIDs of the table blocks actually read (possibly
/// several attachments, merged in descriptor order). A descriptor
/// naming no classes attachment for this entry loads empty - that is
/// the absent-table case, not an error.
pub fn load_classes(
  descriptor_bytes: BitArray,
  entry: v1.Cid,
  content_store: store.Store,
) -> system.Effect(
  Result(
    #(List(canonical.Class), List(elaborate.External), List(v1.Cid)),
    String,
  ),
) {
  case bundle.parse_descriptor(descriptor_bytes) {
    Error(reason) -> system.Done(Error(reason))
    Ok(descriptor) ->
      load_attachments(
        classes_attachments(descriptor, entry),
        content_store,
        [],
        [],
        [],
      )
  }
}

/// Fetch the descriptor block named by `descriptor_cid` and load its
/// classes table for `entry`. A descriptor the store does not carry is
/// a named refusal.
pub fn load_classes_from_store(
  content_store: store.Store,
  descriptor_cid: v1.Cid,
  entry: v1.Cid,
) -> system.Effect(
  Result(
    #(List(canonical.Class), List(elaborate.External), List(v1.Cid)),
    String,
  ),
) {
  use found <- system.then(store.get(content_store, descriptor_cid))
  case found {
    store.Found(bytes:) -> load_classes(bytes, entry, content_store)
    store.Missing ->
      system.Done(Error(
        "the release descriptor "
        <> v1.to_string(descriptor_cid)
        <> " is not in the store",
      ))
    store.Corrupt(reason:) -> system.Done(Error(reason))
  }
}

fn load_attachments(
  attachments: List(bundle.Attachment),
  content_store: store.Store,
  classes: List(canonical.Class),
  instances: List(elaborate.External),
  table_cids: List(v1.Cid),
) -> system.Effect(
  Result(
    #(List(canonical.Class), List(elaborate.External), List(v1.Cid)),
    String,
  ),
) {
  case attachments {
    [] -> system.Done(Ok(#(classes, instances, table_cids)))
    [attachment, ..rest] -> {
      use found <- system.then(store.lookup_attachment(
        content_store,
        attachment.for,
        attachment.cid,
      ))
      case found {
        store.Missing ->
          system.Done(Error(
            "the classes attachment "
            <> v1.to_string(attachment.cid)
            <> " for "
            <> v1.to_string(attachment.for)
            <> " is not indexed in the store",
          ))
        store.Corrupt(reason:) -> system.Done(Error(reason))
        store.Found(bytes:) -> {
          case bit_array.to_string(bytes) {
            Error(_) ->
              system.Done(Error(
                "the classes attachment "
                <> v1.to_string(attachment.cid)
                <> " is not text",
              ))
            Ok(text) -> {
              use decoded_classes <- system.try(class_table.decode_table(text))
              use decoded_instances <- system.try(class_table.decode_instances(
                text,
              ))
              load_attachments(
                rest,
                content_store,
                list.append(classes, decoded_classes),
                list.append(instances, decoded_instances),
                list.append(table_cids, [attachment.cid]),
              )
            }
          }
        }
      }
    }
  }
}

/// The provenance build-report (§5.5 shape): canonical JSON, sorted by
/// selection, pinning the module CID, the table CIDs read from the
/// descriptor, the override CID when one was given, and the elaborator
/// version. Never written into a bundle - it is a report about a run.
pub fn provenance(
  module_cid: v1.Cid,
  table_cids: List(v1.Cid),
  override_cid: Option(v1.Cid),
  selections: List(elaborate.Selection),
) -> BitArray {
  let sorted =
    list.sort(selections, fn(a, b) {
      case string.compare(a.class, b.class) {
        order.Eq ->
          case string.compare(a.head, b.head) {
            order.Eq -> string.compare(a.instance, b.instance)
            other -> other
          }
        other -> other
      }
    })
  json.to_string(
    json.object([
      #("module", json.string(v1.to_string(module_cid))),
      #(
        "tables",
        json.array(table_cids, of: fn(cid) { json.string(v1.to_string(cid)) }),
      ),
      #("override", case override_cid {
        Some(cid) -> json.string(v1.to_string(cid))
        None -> json.null()
      }),
      #("elaborator", json.string(elaborator_version)),
      #(
        "selections",
        json.array(sorted, of: fn(selection) {
          json.object([
            #("class", json.string(selection.class)),
            #("head", json.string(selection.head)),
            #("instance", json.string(selection.instance)),
          ])
        }),
      ),
    ]),
  )
  |> bit_array.from_string
}
