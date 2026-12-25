///|
fn hits_limit(f : () -> Unit raise EdnError) -> Bool {
  try {
    f()
    false
  } catch {
    Limit(_) => true
    _ => false
  }
}

///|
fn check_same_budget(source : String, limits : Limits) -> Unit raise {
  let v = read(source, limits~)
  let copy = transact(v, [], limits~)
  for
    text in [
      write(copy, limits~),
      write(copy, canonical=true, limits~),
      pretty(copy, limits~),
    ] {
    assert_true(equivalent(v, read(text, limits~), limits~))
  }
  let json = to_tagged_json(copy, limits~)
  let decoded = from_tagged_json(@json.parse(json.stringify()), limits~)
  assert_eq(write(decoded, limits~), write(v, limits~))
}

///|
test "supplementary text survives editing, rendering and tagged transport" {
  let limits = { ..Limits::default(), token: 5, }
  let src = "{:s \"🙂🙂🙂\" :p 0}"
  let doc = read(src, limits~)
  assert_true(require_at(doc, [Key(Keyword("p"))], limits~) is Integer("0"))
  check_same_budget(src, limits)
  check_same_budget(
    "[:🙂🙂🙂🙂 🙂🙂🙂🙂🙂 #🙂🙂🙂🙂 nil]", limits,
  )
  check_same_budget("\"" + "🙂".repeat(32769) + "\"", Limits::default())
  assert_true(
    hits_limit(() => {
      validate_value(Text("🙂🙂🙂"), limits={ ..limits, input: 5, })
    }),
  )
  assert_true(
    hits_limit(() => validate_value(Text("🙂🙂🙂🙂🙂🙂"), limits~)),
  )
}

///|
test "EDN rendering respects the complete token including escapes and marks" {
  let base = Limits::default()
  check_same_budget("\"" + "\n".repeat(32768) + "\"", base)
  for
    source in [
      "\"\n\n\"", "\"\r\t\u{000c}\"", "\"\u{0001}\\\"\\\\\"", "1e2", "-1e4", "1e-5",
      "\\u000a", "\\u000d",
    ] {
    check_same_budget(source, { ..base, token: source.char_length(), })
  }
  for
    (v, n) in [
      (Nil, 2),
      (Bool(false), 4),
      (Keyword("abc"), 3),
      (BigInteger("123"), 3),
      (Decimal("1.0"), 3),
      (Set([]), 1),
      (Tagged("abc", Nil), 3),
      (Character('a'), 1),
      (Text("x"), 2),
      (Float(1.0), 2),
    ] {
    let limits = { ..base, token: n, }
    assert_true(hits_limit(() => ignore(write(v, limits~))), msg=v.kind())
    assert_true(hits_limit(() => ignore(write(v, canonical=true, limits~))))
    assert_true(hits_limit(() => ignore(pretty(v, limits~))))
  }
}

///|
test "diagnostics work above the default input limit without losing scalar locations" {
  let source = " ".repeat(1000000) + "]"
  let err = try {
    ignore(read(source, limits={ ..Limits::default(), input: 1000010, }))
    None
  } catch {
    e => Some(e)
  }
  guard err is Some(e) else { fail("accepted mismatched close") }
  let d = diagnose(source, e, context=2)
  assert_eq(d.line, Some(1))
  assert_eq(d.column, Some(1000001))
  assert_eq(d.excerpt, "  ]")
  assert_eq(
    diagnose("🙂\r\n🙂", Syntax(4, "end"), context=1).column,
    Some(2),
  )
  assert_eq(diagnose("🙂", Syntax(2147483647, "bad")).offset, None)
}

///|
test "diagnostics point to the offending form, not the closing delimiter" {
  for
    (source, line, column) in [
      ("{:port 8080\n :port 9090\n :other 123}", 2, 2),
      ("#{1 1}", 1, 5),
      ("1\n42", 2, 1),
      ("1 #_2,\r\n  [3]", 2, 3),
      ("{:x 1\n :y}", 2, 2),
      ("{:t\n #uuid \"bad\"}", 2, 2),
      ("{:t\n #inst \"2025-02-29T12:00:00Z\"}", 2, 2),
      ("#{🙂 [1] #_0 (1)}", 1, 13),
    ] {
    let err = try {
      ignore(read(source))
      None
    } catch {
      e => Some(e)
    }
    guard err is Some(e) else { fail(source) }
    let d = diagnose(source, e)
    assert_eq(d.line, Some(line), msg=source)
    assert_eq(d.column, Some(column), msg=source)
  }
}

///|
test "path keys and preconditions cannot bypass value budgets" {
  let limits = { ..Limits::default(), token: 4, }
  let doc = read("{1M 42}", limits~)
  let k = Decimal("1.000000")
  let p = [Key(k)]
  assert_true(hits_limit(() => ignore(lookup(doc, p, limits~))))
  for
    edit in [
      Replace(p, Nil),
      Remove(p),
      Check(p, Integer("42")),
      Put([], k, Nil),
      Check([], Mapping([(k, Integer("42"))])),
    ] {
    assert_true(hits_limit(() => ignore(transact(doc, [edit], limits~))))
    assert_eq(write(doc), "{1M 42}")
  }
  assert_true(
    hits_limit(() => ignore(transact(Decimal("1"), [Check([], k)], limits~))),
  )
  assert_true(require_at(doc, [Key(Decimal("1.00"))], limits~) is Integer("42"))
}

///|
test "plain JSON integral numbers charge per-token and cumulative text units" {
  let limits = { ..Limits::default(), token: 4, }
  assert_true(
    hits_limit(() => ignore(from_plain_json(Json::number(12345.0), limits~))),
  )
  let input = @json.parse("{\"a\":[12,-34]}")
  assert_true(
    hits_limit(() => {
      ignore(from_plain_json(input, limits={ ..limits, input: 5, }))
    }),
  )
  let exact = { ..limits, input: 6, }
  validate_value(from_plain_json(input, limits=exact), limits=exact)
}

///|
test "configurable token budgets reach large numbers and fractional seconds" {
  let limits = { ..Limits::default(), token: 70000, }
  for
    s in [
      "1".repeat(65536) + "N",
      "0." + "1".repeat(65534) + "M",
      "#inst \"2000-01-01T00:00:00." + "2".repeat(65516) + "Z\"",
    ] {
    assert_true(hits_limit(() => ignore(read(s))))
    check_same_budget(s, limits)
  }
}

///|
test "large scalar-key maps and sets remain usable in either order" {
  let body = StringBuilder()
  let items = StringBuilder()
  let obj : Map[String, Json] = Map([])
  for i in 0..<1000 {
    let k = "k" + i.to_string()
    body.write_string(":" + k + " 0 ")
    items.write_string(k + " ")
    obj[k] = Json::null()
  }
  let plain = from_plain_json(Json::object(obj))
  ignore(to_plain_json(plain))
  let a = read("{:port 8080 " + body.to_string() + "}")
  let b = read("{" + body.to_string() + ":port 8080}")
  assert_true(equivalent(a, b))
  let path = [Key(Keyword("port"))]
  for doc in [a, b] {
    let edited = transact(doc, [
      Check(path, Integer("8080")),
      Replace(path, Integer("9090")),
    ])
    assert_true(require_at(edited, path) is Integer("9090"))
    assert_true(require_at(doc, path) is Integer("8080"))
  }
  let set = read("#{" + items.to_string() + "}")
  assert_true(equivalent(set, read(write(set, canonical=true))))
}

///|
test "key indexing preserves precision categories and structural duplicates" {
  let v = read(
    "#{nil false true :one 1 1N 1M 1.0 a :a \"a\" \\a #a 1 [1] {:a 2}}",
  )
  assert_true(equivalent(v, read(write(v, canonical=true))))
  for
    s in [
      "#{-0.0 0.0}", "{1.00M 1 1e0M 2}", "#{(1) [1]}", "#{#a (1) #a [1]}", "#{#{1 2} #{2 1}}",
      "#{{:x 1 :y 2} {:y 2 :x 1}}",
    ] {
    let bad = try {
      ignore(read(s))
      false
    } catch {
      Syntax(_, _) => true
      _ => false
    }
    assert_true(bad, msg=s)
  }
}

///|
test "pretty accounts for map prefixes, canonical order only depends on the key" {
  let layout = Layout::{ width: 16, indent: 2, }
  let value = read("{:timeout [1 2 3 4 5]}")
  let text = pretty(value, layout~)
  for line in text.split("\n") {
    assert_true(line.length() <= layout.width)
  }
  assert_eq(pretty(read(text), layout~), text)
  assert_eq(write(read("{:b 1 :a 200}"), canonical=true), "{:a 200 :b 1}")
  assert_eq(write(read("#{z ab a}"), canonical=true), "#{a ab z}")
}

///|
test "tight total output budgets retry shorter spellings across the whole tree" {
  for
    s in [
      "1e2", "-143e-5", "\\u000a", "\\u000d", "\"\n\\\"\"", "\"\r🙂\\\\\"", "[\"\n\" 123]",
      "[:b 1e7]", "#{\"\n\" 123}", "{\"a\" 1e4}", "{:x [1e8 \"\n\" \\u000a]}",
    ] {
    let limits = { ..Limits::default(), input: s.length(), }
    let v = read(s, limits~)
    for
      output in [
        write(v, limits~),
        write(v, limits~, canonical=true),
        pretty(v, limits~, layout={ width: 16, indent: 2, }),
      ] {
      assert_eq(write(read(output, limits~)), write(v), msg=s)
      assert_true(output.length() <= limits.input)
    }
  }
  let short = { ..Limits::default(), input: 3, }
  assert_true(hits_limit(() => ignore(write(read("-0.0"), limits=short))))
  assert_true(hits_limit(() => ignore(pretty(Text("\""), limits=short))))
}

///|
test "tagged JSON retries a shorter lossless float spelling at the wire limit" {
  for
    wire in [
      "[\"float\",\"1e2\"]", "[\"vector\",[[\"float\",\"-0.0\"],[\"float\",\"1e2\"]]]",
      "[\"map\",[[[\"float\",\"1e2\"],[\"tagged\",\"a\",[\"float\",\"1e2\"]]]]]",
    ] {
    let limits = { ..Limits::default(), input: wire.length(), }
    let value = from_tagged_json(@json.parse(wire), limits~)
    let output = to_tagged_json(value, limits~).stringify()
    assert_eq(output, wire)
    let decoded = from_tagged_json(@json.parse(output), limits~)
    assert_eq(write(decoded), write(value))
    assert_true(
      hits_limit(() => {
        ignore(
          to_tagged_json(value, limits={ ..limits, input: wire.length() - 1, }),
        )
      }),
    )
  }
  assert_eq(to_tagged_json(Float(100.0)).stringify(), "[\"float\",\"100.0\"]")
}
