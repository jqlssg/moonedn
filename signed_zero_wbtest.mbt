///|
fn expect_float_bits(value : Value, expected : Int64) -> Unit raise {
  guard value is Float(x) else { fail("expected Float") }
  assert_eq(x.reinterpret_as_int64(), expected)
}

///|
test "negative zero write pretty and tagged JSON retain bits and signed angle" {
  let negative = @string.parse_double("-0.0")
  let bits = negative.reinterpret_as_int64()
  assert_true(bits < 0L)
  let angle = @math.atan2(negative, -1.0)
  assert_true(angle < -3.0)
  for text in ["-0.0", "-0.00", "-0e0", "-0E+12", "-0.000e-99", "-1e-9999"] {
    let v = read(text)
    expect_float_bits(v, bits)
    assert_eq(write(v), "-0.0")
    assert_eq(pretty(v), "-0.0")
    let tagged = to_tagged_json(v)
    assert_eq(tagged.stringify(), "[\"float\",\"-0.0\"]")
    for
      restored in [
        read(write(v)),
        read(write(v, canonical=true)),
        read(pretty(v)),
        from_tagged_json(@json.parse(tagged.stringify())),
        clone_value(v),
        transact(v, []),
      ] {
      expect_float_bits(restored, bits)
      guard restored is Float(x) else { fail("expected Float") }
      assert_true((1.0 / x).is_neg_inf())
      assert_eq(@math.atan2(x, -1.0), angle)
    }
  }
  for text in ["0.0", "+0.0", "0e0", "1e-9999"] {
    let v = read(text)
    expect_float_bits(v, 0L)
    assert_eq(write(v), "0.0")
    expect_float_bits(from_tagged_json(to_tagged_json(v)), 0L)
  }
}

///|
test "nested collections paths tags and transforms retain negative zero" {
  let v = read("{:long-key [#app/angle -0.0 (-0e0) #{-0.0} {-0.0 -0.0}]}")
  for
    restored in [
      read(write(v)),
      read(write(v, canonical=true)),
      read(pretty(v, layout={ width: 16, indent: 2, })),
      from_tagged_json(@json.parse(to_tagged_json(v).stringify())),
      transact(v, []),
      transform(v, x => x),
    ] {
    assert_eq(write(restored), write(v))
    let tagged = require_at(restored, [Key(Keyword("long-key")), Index(0)])
    guard tagged is Tagged("app/angle", Float(x)) else {
      fail("missing tagged float")
    }
    assert_true(is_negative_zero(x))
  }
  // EDN numeric equality intentionally treats signs as equal, including keys.
  assert_true(equivalent(read("0.0"), read("-0.0")))
  for source in ["#{-0.0 0.0}", "{-0.0 :negative 0.0 :positive}"] {
    let rejected = try {
      let _ = read(source)
      false
    } catch {
      _ => true
    }
    assert_true(rejected)
  }
}

///|
test "plain JSON zero sign survives DOM text and nested imports" {
  let negative = @string.parse_double("-0.0")
  let bits = negative.reinterpret_as_int64()
  let j = to_plain_json(Float(negative))
  assert_eq(j.stringify(), "-0.0")
  expect_float_bits(from_plain_json(j), bits)
  expect_float_bits(from_plain_json(Json::number(negative)), bits)
  for text in ["-0", "-0.0", "-0e0"] {
    expect_float_bits(from_plain_json(@json.parse(text)), bits)
  }
  let nested = to_plain_json(read("{\"x\" [-0.0 0.0]}"))
  assert_eq(nested.stringify(), "{\"x\":[-0.0,0]}")
  let restored = from_plain_json(@json.parse(nested.stringify()))
  expect_float_bits(require_at(restored, [Key(Text("x")), Index(0)]), bits)
  assert_true(require_at(restored, [Key(Text("x")), Index(1)]) is Integer("0"))
}

///|
test "integer decimal zero and output limit contracts remain explicit" {
  for text in ["0", "-0", "+0"] {
    assert_eq(write(read(text)), "0")
  }
  for text in ["0N", "-0N", "+0N"] {
    assert_eq(write(read(text)), "0N")
  }
  for text in ["-0M", "-0.00M", "-0e3M"] {
    assert_eq(write(read(text)), text)
    assert_eq(write(from_tagged_json(to_tagged_json(read(text)))), text)
  }
  let limits = { ..Limits::default(), input: 3, }
  let rejected = try {
    let _ = write(read("-0.0"), limits~)
    false
  } catch {
    Limit(_) => true
    _ => false
  }
  assert_true(rejected)
  assert_eq(write(read("-0.0"), limits={ ..limits, input: 4, }), "-0.0")
}
