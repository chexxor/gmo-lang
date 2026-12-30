---
name: flux constraints
description: Datalog constraints as first-class packets: facts, rules, range restriction and query.
group: Use
order: 55
languages: FLUX
---
# Datalog constraints as first-class packets

```flux
constraint RoadGraph {
  fact Road("Oslo", 80, "Bergen")
  fact Road("Bergen", 40, "Stavanger")
  fact Road("Stavanger", 90, "Kristiansand")
  rule Path(x, y) :- Road(x, s, y), if (s >= 60)
  rule Path(x, z) :- Path(x, y), Road(y, s, z), if (s >= 60)
}
RoadGraph.query("Path")
```

A `constraint` declaration elaborates (`src/flux/datalog.gleam`) to
an ordinary IR record `{facts, query}` whose closure is computed by
a naive `!fix` fixpoint over tagged facts. Range-restriction -
every head variable bound by the body - is enforced in `flux/check`,
which is what makes the fixpoint terminate. Facts must be ground.

Because the packet is plain IR, an EYG, GMO or SEQ program imports
it exactly like any other packet and gets type-checked constraint
functionality:

```eyg
let graph = @flux/road-graph:1:#<cid>
let routes = graph.query("Path")
```

The author writes one concise file; every ecosystem language uses
the same packet. `test/flux/datalog_test.gleam` proves the round
trip through `eyg/ir/document` (the codec every consumer uses).
