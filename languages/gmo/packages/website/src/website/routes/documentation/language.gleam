pub type Language {
  Eyg
  Gmo
  Seq
}

pub fn all() -> List(Language) {
  [Eyg, Gmo, Seq]
}

pub fn from_segment(segment: String) -> Language {
  case segment {
    "gmo" -> Gmo
    "seq" -> Seq
    _ -> Eyg
  }
}

pub fn to_path(language: Language) -> String {
  case language {
    Eyg -> "eyg"
    Gmo -> "gmo"
    Seq -> "seq"
  }
}

pub fn name(language: Language) -> String {
  case language {
    Eyg -> "EYG"
    Gmo -> "GMO"
    Seq -> "SEQ"
  }
}
