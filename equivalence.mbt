///|
priv struct Work {
  limits : Limits
  mut visited : Int32
  mut units : Int32
}

///|
fn Work::new(limits : Limits) -> Work raise EdnError {
  limits.validate()
  { limits, visited: 0, units: 0, }
}

///|
fn Work::tick(self : Work, depth : Int32) -> Unit raise EdnError {
  guard depth <= self.limits.depth else { raise Limit("operation depth") }
  guard self.visited < self.limits.nodes else { raise Limit("operation work") }
  self.visited += 1
}

///|
fn seq_equal(
  a : Array[Value],
  b : Array[Value],
  work : Work,
  depth : Int32,
) -> Bool raise EdnError {
  if a.length() != b.length() {
    return false
  }
  for i in 0..<a.length() {
    if !equal_inner(a[i], b[i], work, depth + 1) {
      return false
    }
  }
  true
}

///|
fn equal_inner(
  a : Value,
  b : Value,
  work : Work,
  depth : Int32,
) -> Bool raise EdnError {
  work.tick(depth)
  equal_body(a, b, work, depth)
}

///|
fn equal_body(
  a : Value,
  b : Value,
  work : Work,
  depth : Int32,
) -> Bool raise EdnError {
  match (a, b) {
    (Nil, Nil) => true
    (Bool(x), Bool(y)) => x == y
    (Integer(x), Integer(y)) => x == y
    (BigInteger(x), BigInteger(y)) => x == y
    (Float(x), Float(y)) => x == y
    (Decimal(x), Decimal(y)) => decimal_key(x) == decimal_key(y)
    (Text(x), Text(y)) => x == y
    (Character(x), Character(y)) => x == y
    (Symbol(x), Symbol(y)) => x == y
    (Keyword(x), Keyword(y)) => x == y
    (List(x), List(y))
    | (List(x), Vector(y))
    | (Vector(x), List(y))
    | (Vector(x), Vector(y)) => seq_equal(x, y, work, depth)
    (Mapping(x), Mapping(y)) => {
      if x.length() != y.length() {
        return false
      }
      let index = KeyIndex::new()
      for i in 0..<y.length() {
        index.add_known(y[i].0, i, work, depth + 1)
      }
      for (key, value) in x {
        guard index.find(key, work, depth + 1) is Some(i) else { return false }
        if !equal_inner(value, y[i].1, work, depth + 1) {
          return false
        }
      }
      true
    }
    (Set(x), Set(y)) => {
      if x.length() != y.length() {
        return false
      }
      let index = KeyIndex::new()
      for i in 0..<y.length() {
        index.add_known(y[i], i, work, depth + 1)
      }
      for item in x {
        if index.find(item, work, depth + 1) is None {
          return false
        }
      }
      true
    }
    (Tagged(x, v), Tagged(y, w)) => {
      if x != y {
        return false
      }
      match (x, v, w) {
        ("inst", Text(s), Text(t)) => instant_key(s) == instant_key(t)
        ("uuid", Text(s), Text(t)) => uuid_key(s) == uuid_key(t)
        _ => equal_inner(v, w, work, depth + 1)
      }
    }
    _ => false
  }
}

///|
/// EDN collection equality ignores map/set order and treats lists as sequences.
/// Numeric precision is significant: 1, 1N, 1.0 and 1M are distinct categories.
/// Float equality is numeric: +0.0 and -0.0 compare equal (also as keys).
/// It does not prove bit-for-bit preservation; serialization retains zero signs.
/// The work budget includes child visits when indexing compound keys.
pub fn equivalent(
  a : Value,
  b : Value,
  limits~ : Limits = Limits::default(),
) -> Bool raise EdnError {
  validate_value(a, limits~)
  validate_value(b, limits~)
  equal_inner(a, b, Work::new(limits), 0)
}
