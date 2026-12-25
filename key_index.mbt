///|
// These are exact keys, not fingerprints. Keep categories distinct even when
// two key spellings look the same. Children use IDs local to one index, never just hash codes.
#derive(Eq, Hash)
priv enum KeyForm {
  NullKey
  BooleanKey(Bool)
  IntegerKey(String)
  BigKey(String)
  DecimalKey(String)
  FloatKey(Int64)
  StringKey(String)
  CharKey(Char)
  SymbolKey(String)
  KeywordKey(String)
  InstantKey(Int64, String)
  UuidKey(String)
  SequenceKey(Array[Int32])
  SetKey(Array[Int32])
  MapKey(Array[(Int32, Int32)])
  TaggedKey(String, Int32)
}

///|
// A single compound member needs neither a comparison nor a second walk.
priv enum CompoundState {
  Vacant
  Single(Value, Int32)
  Indexed
}

///|
fn is_compound(value : Value) -> Bool {
  match value {
    Tagged("inst", Text(_)) | Tagged("uuid", Text(_)) => false
    Tagged(_, _) | List(_) | Vector(_) | Mapping(_) | Set(_) => true
    _ => false
  }
}

///|
priv struct KeyIndex {
  positions : Map[KeyForm, Int32]
  parts : Map[KeyForm, Int32]
  mut compound : CompoundState
}

///|
fn KeyIndex::new() -> KeyIndex {
  { positions: Map([]), parts: Map([]), compound: Vacant, }
}

///|
// Intern immutable child descriptions. IDs are unique by full equality and
// never escape this index. Sorting them only normalizes unordered containers.
fn KeyIndex::child(
  self : KeyIndex,
  value : Value,
  work : Work,
  depth : Int32,
) -> Int32 raise EdnError {
  work.tick(depth)
  let form = self.form(value, work, depth)
  if self.parts.get(form) is Some(id) {
    return id
  }
  let id = self.parts.length()
  self.parts[form] = id
  id
}

///|
fn KeyIndex::form(
  self : KeyIndex,
  value : Value,
  work : Work,
  depth : Int32,
) -> KeyForm raise EdnError {
  match value {
    Nil => NullKey
    Bool(x) => BooleanKey(x)
    Integer(s) => IntegerKey(s)
    BigInteger(s) => BigKey(s)
    Decimal(s) => DecimalKey(decimal_key(s))
    Float(x) => FloatKey(if x == 0.0 { 0L } else { x.reinterpret_as_int64() })
    Text(s) => StringKey(s)
    Character(c) => CharKey(c)
    Symbol(s) => SymbolKey(s)
    Keyword(s) => KeywordKey(s)
    Tagged("inst", Text(s)) => {
      let (seconds, fraction) = instant_key(s)
      InstantKey(seconds, fraction)
    }
    Tagged("uuid", Text(s)) => UuidKey(uuid_key(s))
    Tagged(name, child) => TaggedKey(name, self.child(child, work, depth + 1))
    List(items) | Vector(items) =>
      SequenceKey(items.map(v => self.child(v, work, depth + 1)))
    Set(items) => {
      let ids = items.map(v => self.child(v, work, depth + 1))
      ids.sort()
      SetKey(ids)
    }
    Mapping(entries) => {
      // Children have already passed duplicate detection. Keep values paired
      // with their keys; sorting keys and values separately would lose data.
      let pairs = entries.map(entry => {
        let (k, v) = entry
        (self.child(k, work, depth + 1), self.child(v, work, depth + 1))
      })
      pairs.sort_by((a, b) => a.0.compare(b.0))
      MapKey(pairs)
    }
  }
}

///|
// Delay indexing until a second compound key occurs. Always charge both
// members then, so the first member chosen cannot affect total work.
fn KeyIndex::register(
  self : KeyIndex,
  key : Value,
  i : Int32,
  work : Work,
  depth : Int32,
) -> Bool raise EdnError {
  if is_compound(key) {
    match self.compound {
      Vacant => {
        self.compound = Single(key, i)
        return true
      }
      Single(first, pos) => {
        self.positions[self.form(first, work, depth)] = pos
        self.compound = Indexed
      }
      Indexed => ()
    }
  }
  let form = self.form(key, work, depth)
  if self.positions.contains(form) {
    return false
  }
  self.positions[form] = i
  true
}

///|
// Parsing and cloning have charged the root. Count the extra child visits,
// independently of field order and the position of the first difference.
fn KeyIndex::insert(
  self : KeyIndex,
  key : Value,
  work : Work,
  depth : Int32,
) -> Bool raise EdnError {
  self.register(key, 0, work, depth)
}

///|
fn KeyIndex::add_known(
  self : KeyIndex,
  key : Value,
  i : Int32,
  work : Work,
  depth : Int32,
) -> Unit raise EdnError {
  work.tick(depth)
  // The caller already validated uniqueness.
  ignore(self.register(key, i, work, depth))
}

///|
fn KeyIndex::find(
  self : KeyIndex,
  key : Value,
  work : Work,
  depth : Int32,
) -> Int32? raise EdnError {
  if is_compound(key) {
    match self.compound {
      Vacant => return None
      Single(first, pos) =>
        // add_known already charged the root of this comparison.
        return if equal_body(first, key, work, depth) {
          Some(pos)
        } else {
          None
        }
      Indexed => ()
    }
  }
  self.positions.get(self.form(key, work, depth))
}
