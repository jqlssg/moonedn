///|
fn Reader::parse_token(
  self : Reader,
  span : SpannedToken,
  work : Work,
  depth : Int32,
) -> Value raise EdnError {
  work.tick(depth)
  match span.token {
    Atom(text) =>
      parse_atom(text) catch {
        Invalid(message) => raise Syntax(span.start, message)
        e => raise e
      }
    Quoted(text) => Text(text)
    CharLiteral(c) => Character(c)
    Close(_) => raise Syntax(span.start, "unexpected closing delimiter")
    Discard => {
      // A discard consumes one *value*. Nested discards still count towards work.
      let _ = self.required(work, depth + 1)
      self.required(work, depth + 1)
    }
    Tag(name) => {
      let value = self.required(work, depth + 1)
      validate_tag(name, value) catch {
        Invalid(message) => raise Syntax(span.start, message)
        e => raise e
      }
      Tagged(name, value)
    }
    Open(c) => self.collection(c, work, depth)
    SetOpen => self.collection('#', work, depth)
  }
}

///|
fn Reader::required(
  self : Reader,
  work : Work,
  depth : Int32,
) -> Value raise EdnError {
  let token = self.next_token()
  guard token is Some(span) else { raise Syntax(self.pos, "value expected") }
  self.parse_token(span, work, depth)
}

///|
fn Reader::collection(
  self : Reader,
  open : Char,
  work : Work,
  depth : Int32,
) -> Value raise EdnError {
  let close = match open {
    '(' => ')'
    '[' => ']'
    _ => '}'
  }
  let values : Array[Value] = []
  let index = KeyIndex::new()
  let mut last_key = 0
  while true {
    let token = self.next_token()
    guard token is Some(span) else {
      raise Syntax(self.pos, "unterminated collection")
    }
    match span.token {
      Close(c) => {
        guard c == close else {
          raise Syntax(span.start, "mismatched closing delimiter")
        }
        break
      }
      Discard => {
        work.tick(depth + 1)
        let _ = self.required(work, depth + 1)
        continue
      }
      _ => ()
    }
    // Check before appending, including the second half of every map pair.
    let max_items = if open == '{' {
      self.limits.container * 2
    } else {
      self.limits.container
    }
    guard values.length() < max_items else { raise Limit("collection length") }
    let value = self.parse_token(span, work, depth + 1)
    if open == '#' || (open == '{' && values.length() % 2 == 0) {
      last_key = span.start
      guard index.insert(value, work, depth + 1) else {
        raise Syntax(
          span.start,
          if open == '#' {
            "duplicate set element"
          } else {
            "duplicate map key"
          },
        )
      }
    }
    values.push(value)
  }
  match open {
    '(' => List(values)
    '[' => Vector(values)
    '#' => Set(values)
    _ => {
      guard values.length() % 2 == 0 else {
        raise Syntax(last_key, "map needs an even number of values")
      }
      let pairs : Array[(Value, Value)] = []
      let mut i = 0
      while i < values.length() {
        pairs.push((values[i], values[i + 1]))
        i += 2
      }
      Mapping(pairs)
    }
  }
}

///|
/// Reads the next value, skipping discards. The document-wide budget persists
/// across calls; after a syntax/resource error the reader is poisoned.
pub fn Reader::read_next(self : Reader) -> Value? raise EdnError {
  match self.next_spanned() {
    Some((_, value)) => Some(value)
    None => None
  }
}

///|
fn Reader::next_spanned(self : Reader) -> (Int32, Value)? raise EdnError {
  guard !self.failed else {
    raise Invalid("reader has failed; create a new reader")
  }
  errdefer {
    self.failed = true
  }
  let work = Work::new(self.limits)
  work.visited = self.nodes
  while true {
    let token = self.next_token()
    guard token is Some(span) else {
      self.nodes = work.visited
      return None
    }
    if span.token is Discard {
      work.tick(0)
      let _ = self.required(work, 1)
      continue
    }
    let value = self.parse_token(span, work, 0)
    self.nodes = work.visited
    return Some((span.start, value))
  } nobreak {
    None
  }
}

///|
pub fn read(
  source : String,
  limits~ : Limits = Limits::default(),
) -> Value raise EdnError {
  let reader = Reader::new(source, limits~)
  guard reader.read_next() is Some(value) else {
    raise Syntax(reader.offset(), "one value expected")
  }
  if reader.next_spanned() is Some((start, _)) {
    raise Syntax(start, "trailing value")
  }
  value
}

///|
pub fn read_all(
  source : String,
  limits~ : Limits = Limits::default(),
) -> Array[Value] raise EdnError {
  let reader = Reader::new(source, limits~)
  let result : Array[Value] = []
  while reader.read_next() is Some(value) {
    result.push(value)
  }
  result
}
