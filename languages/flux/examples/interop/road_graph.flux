constraint RoadGraph {
  fact Road("Oslo", 80, "Bergen")
  fact Road("Bergen", 40, "Stavanger")
  fact Road("Stavanger", 90, "Kristiansand")
  rule Path(x, y) :- Road(x, s, y), if (s >= 60)
  rule Path(x, z) :- Path(x, y), Road(y, s, z), if (s >= 60)
}
RoadGraph
