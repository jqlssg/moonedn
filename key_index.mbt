///|
// These are exact keys, not fingerprints. Keep categories distinct even when
// two key spellings look the same. Compound values still use equal_inner.
#derive(Eq, Hash)
priv enum ScalarKey {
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
}

///|
fn scalar_key(value : Value) -> ScalarKey? raise EdnError {
  match value {
    Nil => Some(NullKey)
    Bool(x) => Some(BooleanKey(x))
    Integer(s) => Some(IntegerKey(s))
    BigInteger(s) => Some(BigKey(s))
    Decimal(s) => Some(DecimalKey(decimal_key(s)))
    Float(x) =>
      Some(FloatKey(if x == 0.0 { 0L } else { x.reinterpret_as_int64() }))
    Text(s) => Some(StringKey(s))
    Character(c) => Some(CharKey(c))
    Symbol(s) => Some(SymbolKey(s))
    Keyword(s) => Some(KeywordKey(s))
    Tagged("inst", Text(s)) => {
      let (seconds, fraction) = instant_key(s)
      Some(InstantKey(seconds, fraction))
    }
    Tagged("uuid", Text(s)) => Some(UuidKey(uuid_key(s)))
    Tagged(_, _) | List(_) | Vector(_) | Mapping(_) | Set(_) => None
  }
}

///|
priv struct KeyIndex {
  scalars : Map[ScalarKey, Int32]
  structural : Array[(Value, Int32)]
}

///|
fn KeyIndex::new() -> KeyIndex {
  { scalars: Map([]), structural: [], }
}

///|
fn KeyIndex::find_structural(
  self : KeyIndex,
  key : Value,
  work : Work,
  depth : Int32,
) -> Int32? raise EdnError {
  for (old, i) in self.structural {
    if equal_inner(old, key, work, depth) {
      return Some(i)
    }
  }
  None
}

///|
// Parsing and cloning already charge each key node. Only structural comparisons
// require additional visits. Return false on a duplicate, without overwriting.
fn KeyIndex::insert(
  self : KeyIndex,
  key : Value,
  work : Work,
  depth : Int32,
) -> Bool raise EdnError {
  match scalar_key(key) {
    Some(k) => {
      if self.scalars.contains(k) {
        return false
      }
      self.scalars[k] = 0
    }
    None => {
      if self.find_structural(key, work, depth) is Some(_) {
        return false
      }
      self.structural.push((key, 0))
    }
  }
  true
}

///|
// Equality only indexes previously validated keys, so it need not recheck
// uniqueness. Charge the index construction to the comparison budget.
fn KeyIndex::add_known(
  self : KeyIndex,
  key : Value,
  i : Int32,
  work : Work,
  depth : Int32,
) -> Unit raise EdnError {
  work.tick(depth)
  match scalar_key(key) {
    Some(k) => self.scalars[k] = i
    None => self.structural.push((key, i))
  }
}

///|
fn KeyIndex::find(
  self : KeyIndex,
  key : Value,
  work : Work,
  depth : Int32,
) -> Int32? raise EdnError {
  match scalar_key(key) {
    Some(k) => self.scalars.get(k)
    None => self.find_structural(key, work, depth)
  }
}
