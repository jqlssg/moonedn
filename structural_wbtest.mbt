///|
test "canonical output of records survives a same-budget reread" {
  for n in [134, 135, 150, 1000] {
    for map_keys in [false, true] {
      let b = StringBuilder()
      b.write_string(if map_keys { "{" } else { "#{" })
      for i in 0..<n {
        b.write_string("{:z \{i} :a 0 :b 0 :c 0 :d 0} ")
        if map_keys {
          b.write_string("-0.0 ")
        }
      }
      b.write_string("}")
      let value = read(b.to_string())
      let compact = write(value)
      assert_eq(write(read(compact)), compact)
      let sorted = write(value, canonical=true)
      let restored = read(sorted)
      assert_true(equivalent(value, restored))
      assert_eq(write(restored, canonical=true), sorted)
    }
  }
}

///|
test "structural keys ignore spelling and order but preserve associations" {
  for
    (a, b) in [
      ("#app/k (1.00M -0.0)", "#app/k [1e0M 0.0]"),
      ("{[1] #{:b :a} :x 2}", "{:x 2 (1) #{:a :b}}"),
      (
        "[#inst \"2000-01-01T01:00:00+01:00\"]", "(#inst \"2000-01-01T00:00:00Z\")",
      ),
      (
        "#{#uuid \"DEADBEEF-0000-0000-0000-000000000000\"}", "#{#uuid \"deadbeef-0000-0000-0000-000000000000\"}",
      ),
    ] {
    let x = read("{\{a} true}")
    let y = read("{\{b} true}")
    assert_true(equivalent(x, y))
    assert_true(require_at(x, [Key(read(b))]) is Bool(true))
    for s in ["#{\{a} \{b}}", "{\{b} 1 \{a} 2}"] {
      let dup = try {
        ignore(read(s))
        false
      } catch {
        Syntax(_, _) => true
        _ => false
      }
      assert_true(dup, msg=s)
    }
  }
  let distinct = read(
    "#{{:a 1 :b 2} {:a 2 :b 1} [1 2] (2 1) #{1 2} #a [1] #b [1] [1] [1N] [1M] [1.0]}",
  )
  assert_true(equivalent(distinct, read(write(distinct, canonical=true))))
}

///|
test "wide pretty output does not charge compact subtrees repeatedly" {
  for n in [9090, 9091, 10000] {
    let value = read("[" + "{:id 1 :ok true} ".repeat(n) + "]")
    let text = pretty(value)
    assert_true(text.contains("\n"))
    assert_eq(write(read(text)), write(value))
  }
}

///|
test "pretty tracks unicode, tags and siblings under exact node limits" {
  let value = read("{:k [#t [\"🙂\" -0.0] []] :q (true false nil)}")
  let n = inspect_value(value).nodes
  let limits = { ..Limits::default(), nodes: n, }
  let layout = Layout::{ width: 16, indent: 2, }
  let text = pretty(value, limits~, layout~)
  assert_eq(write(read(text, limits~)), write(value))
  assert_eq(pretty(read(text), limits~, layout~), text)
  let rejected = try {
    ignore(pretty(value, limits={ ..limits, nodes: n - 1, }))
    false
  } catch {
    Limit(_) => true
    _ => false
  }
  assert_true(rejected)
}

///|
test "decimal exponent guard is independent of token size" {
  assert_eq(write(read("1e1000000M")), "1e1000000M")
  assert_eq(write(read("-1e-1000000")), "-0.0")
  for s in ["1e1000001M", "-1e-1000001"] {
    let limited = try {
      ignore(read(s))
      false
    } catch {
      Limit(_) => true
      _ => false
    }
    assert_true(limited)
  }
}

///|
test "a lone structural member needs no duplicate comparison" {
  for (text, nodes) in [("#{[1]}", 3), ("{[1] nil}", 4), ("#{:x [1] :y}", 5)] {
    let limits = { ..Limits::default(), nodes, }
    let v = read(text, limits~)
    let canonical = write(v, canonical=true, limits~)
    let restored = read(canonical, limits~)
    assert_true(equivalent(v, restored, limits~))
  }
  let nested = "#{".repeat(16) + "[" + "1 ".repeat(8000) + "]" + "}".repeat(16)
  let v = read(nested)
  assert_true(equivalent(v, read(write(v, canonical=true))))
}

///|
test "compound key work is bounded and independent of field order" {
  let a = "#{{:z 1 :a 0} {:z 2 :a 0}}"
  let b = "#{{:a 0 :z 2} {:a 0 :z 1}}"
  // 11 nodes plus four child visits per record, irrespective of order.
  for s in [a, b] {
    let limited = try {
      ignore(read(s, limits={ ..Limits::default(), nodes: 18, }))
      false
    } catch {
      Limit("operation work") => true
      _ => false
    }
    assert_true(limited)
    let limits = { ..Limits::default(), nodes: 19, }
    let v = read(s, limits~)
    let text = write(v, canonical=true, limits~)
    assert_true(equivalent(v, read(text, limits~), limits~))
  }
}
