---
name: Playground
description: STUB - the playground artefact is registered; a web playground is a website concept, not a shipped feature, and this page names the gap and its trigger.
languages: EYG, GMO
group: Tooling
order: 360
---
# Playground

**Status: stub.** This page is a registered gap, not a document. It exists so
the artefact is named and its trigger is on the record; it deliberately has no
content.

**Why this page exists.** A web playground - write and run EYG in the browser -
is a concept in this repository, but there is no playground, and no page that
describes one. The only mention in the tree is a commented-out sentence in the
website's documentation view:

    languages/gmo/packages/website/src/website/routes/documentation/view.gleam:345
    //   "The three refererences in this example are available in the web playgrounds.",

A commented line is a marker of intent, not a feature. Registering the gap
here keeps the intent visible without shipping a guide to a place that does
not exist.

**What exists today.** Nothing user-facing. The nearest places a reader can
run EYG are the local CLI ([first program](/guides/first-program),
[cli](/guides/cli)) and the eyg.run web workspace that the integrations
targets ([dnsimple](/guides/dnsimple) and its siblings in the Integrations
topic).

**Trigger.** The day the web playground ships as a user-facing feature. The
marker in the tree is the commented line above: uncommenting it - or shipping
anything behind it - means this page gets written, and stops being a stub.
Until then the playground has no documentation, because it has no users.

**If you need it now.** Run EYG locally: [install a prebuilt binary](/guides/install-a-prebuilt-binary)
and [write your first program](/guides/first-program). The
[pi codemode agent](/guides/pi-codemode-agent) runs EYG through a coding agent
with every effect policy-gated - the closest thing to a hosted EYG experience
that exists today.