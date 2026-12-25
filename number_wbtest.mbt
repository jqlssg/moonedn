///|
test "precise numeric grammar and boundaries" {
  assert_true(parse_number("-0") is Integer("0"))
  assert_true(parse_number("9223372036854775807") is Integer(_))
  assert_true(parse_number("999999999999999999999N") is BigInteger(_))
  assert_true(parse_number("1e2") is Float(100.0))
  assert_eq(decimal_key("100.00"), decimal_key("1e2"))
  for
    s in [
      "01", "-01", ".3", "1.", "1e", "1.5N", "9223372036854775808", "1e9999", "1e1000001M",
    ] {
    let bad = try {
      let _ = parse_number(s)
      false
    } catch {
      _ => true
    }
    assert_true(bad, msg=s)
  }
}

///|
test "large exponents cannot alias finite numbers during EDN or JSON reads" {
  let prefix = "0." + "0".repeat(65499) + "1e"
  let src = prefix + "655360"
  let edge = "0." + "0".repeat(65499)
  guard parse_number(edge + "17976931348623157e65808") is Float(top) else {
    fail("expected finite")
  }
  assert_eq(top.reinterpret_as_int64(), 9218868437227405311L)
  assert_true(
    try {
      ignore(parse_number(edge + "17976931348623159e65808"))
      false
    } catch {
      Invalid(_) => true
      _ => false
    },
  )
  assert_eq(src.length(), 65509)
  assert_true(read(prefix + "65536") is Float(1.0e36))
  assert_true(
    try {
      ignore(parse_number(src))
      false
    } catch {
      Invalid(_) => true
      _ => false
    },
  )
  for text in [src, "#{1e36 " + src + "}", "{" + src + " nil}"] {
    assert_true(
      try {
        ignore(read(text))
        false
      } catch {
        Syntax(_, _) => true
        _ => false
      },
    )
  }
  let wire = @json.parse("[\"float\",\"" + src + "\"]")
  assert_true(
    try {
      ignore(from_tagged_json(wire))
      false
    } catch {
      Invalid(_) => true
      _ => false
    },
  )
  assert_eq(decimal_key(src), "1e589860")
}

///|
test "opposite decimal scales cancel before binary64 range checks" {
  let fraction = "0." + "0".repeat(699999)
  assert_true(parse_number(fraction + "1E+700000") is Float(1.0))
  assert_true(parse_number("1" + "0".repeat(700000) + "e-700000") is Float(1.0))
  guard parse_number("-" + fraction + "1e699676") is Float(z) else {
    fail("expected double")
  }
  assert_true(is_negative_zero(z))
  guard parse_number(fraction + "5e699676") is Float(x) else {
    fail("expected double")
  }
  assert_eq(x.reinterpret_as_int64(), 1L)
  assert_true(parse_number("-0.0e1000000") is Float(y) && is_negative_zero(y))
}
