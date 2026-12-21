///|
test "lossless JSON transport and malformed schema" {
  let value = read(
    "{:x (1 123456789012345678901234567890N 1.2300M) [true] #{\\space #app/id :v}}",
  )
  let encoded = to_tagged_json(value)
  let decoded = from_tagged_json(encoded)
  assert_eq(write(decoded), write(value))
  assert_true(equivalent(value, decoded))
  for
    j in [
      Json::array([]),
      Json::array([Json::string("nil"), Json::null()]),
      Json::array([Json::string("float"), Json::string("1")]),
      Json::array([Json::string("character"), Json::string("ab")]),
    ] {
    let bad = try {
      let _ = from_tagged_json(j)
      false
    } catch {
      _ => true
    }
    assert_true(bad)
  }
}

///|
test "tagged JSON applies token limits to original float and character spellings" {
  for
    (wire, size) in [
      ("[\"float\",\"1.00\"]", 4),
      ("[\"float\",\"-0e000\"]", 6),
      ("[\"character\",\"🙂\"]", 2),
    ] {
    let json = @json.parse(wire)
    let exact = { ..Limits::default(), token: size, }
    let value = from_tagged_json(json, limits=exact)
    assert_true(value is Float(_) || value is Character('🙂'))
    let blocked = try {
      ignore(from_tagged_json(json, limits={ ..exact, token: size - 1, }))
      false
    } catch {
      Limit(_) => true
      _ => false
    }
    assert_true(blocked, msg=wire)
  }
  for (value, size) in [(read("-0.0"), 4), (Character('🙂'), 2)] {
    let exact = { ..Limits::default(), token: size, }
    let wire = to_tagged_json(value, limits=exact)
    assert_eq(write(from_tagged_json(wire, limits=exact)), write(value))
    let blocked = try {
      ignore(to_tagged_json(value, limits={ ..exact, token: size - 1, }))
      false
    } catch {
      Limit(_) => true
      _ => false
    }
    assert_true(blocked)
  }
}

///|
test "tagged JSON shares the input budget across scalar kinds and nested tags" {
  for
    (wire, size, expected) in [
      ("[\"vector\",[[\"float\",\"1.0\"],[\"float\",\"2.0\"]]]", 6, "[1.0 2.0]"),
      (
        "[\"tagged\",\"a\",[\"list\",[[\"string\",\"x\"],[\"character\",\"🙂\"],[\"float\",\"-0.0\"]]]]",
        8, "#a (\"x\" \\🙂 -0.0)",
      ),
    ] {
    let json = @json.parse(wire)
    let exact = { ..Limits::default(), input: size, }
    assert_eq(write(from_tagged_json(json, limits=exact)), expected)
    let blocked = try {
      ignore(from_tagged_json(json, limits={ ..exact, input: size - 1, }))
      false
    } catch {
      Limit(_) => true
      _ => false
    }
    assert_true(blocked)
  }
}
