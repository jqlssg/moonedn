///|
test "typed paths and presence distinct from nil" {
  let value = read("{:a [nil #app/x {:k 42}] [1 2] :complex}")
  assert_true(lookup(value, [Key(Keyword("a")), Index(0)]) is Some(Nil))
  assert_true(lookup(value, [Key(Keyword("missing"))]) is None)
  assert_true(
    require_at(value, [
      Key(Keyword("a")),
      Index(1),
      TaggedValue,
      Key(Keyword("k")),
    ])
    is Integer("42"),
  )
  assert_true(
    require_at(value, [Key(List([Integer("1"), Integer("2")]))])
    is Keyword("complex"),
  )
  let bad = try {
    let _ = lookup(value, [Index(0)])
    false
  } catch {
    PathError(_) => true
    _ => false
  }
  assert_true(bad)
}

///|
test "query results are independent even inside tagged payloads and at the root" {
  let root = read("{:x #app/ref [[nil]]}")
  let path : Path = [Key(Keyword("x")), TaggedValue, Index(0)]
  guard lookup(root, path) is Some(Vector(items)) else {
    fail("missing nested vector")
  }
  items[0] = Bool(true)
  guard require_at(root, []) is Mapping(entries) else { fail("missing root") }
  entries.clear()
  assert_eq(write(root), "{:x #app/ref [[nil]]}")
  assert_true(contains_path(root, path))
  path.push(Index(0))
  assert_true(contains_path(root, path))
  assert_true(require_at(root, path) is Nil)
  path[3] = Index(1)
  assert_false(contains_path(root, path))
  let missing = try {
    ignore(require_at(root, path))
    false
  } catch {
    PathError(_) => true
    _ => false
  }
  assert_true(missing)
  let mismatch = try {
    ignore(contains_path(root, [TaggedValue]))
    false
  } catch {
    PathError(_) => true
    _ => false
  }
  assert_true(mismatch)
}
