///|
test "post-order transform validates keys and detaches callback output" {
  let original = read("{:x [#app/env \"HOST\" #_#app/env \"SECRET\"]}")
  let mut calls = 0
  let result = resolve_tag(original, "app/env", value => {
    calls += 1
    guard value is Text("HOST") else { raise Invalid("unexpected lookup") }
    Text("localhost")
  })
  assert_eq(calls, 1)
  assert_eq(write(result), "{:x [\"localhost\"]}")
  assert_eq(write(original), "{:x [#app/env \"HOST\"]}")
  let bad = try {
    let _ = transform(read("#{1 2}"), node => {
      match node {
        Integer(_) => Integer("0")
        _ => node
      }
    })
    false
  } catch {
    Invalid(_) => true
    _ => false
  }
  assert_true(bad)
  let external : Array[Value] = [Nil]
  let detached = transform(Nil, _ => Vector(external))
  external[0] = Bool(true)
  assert_eq(write(detached), "[nil]")
}

///|
test "map keys participate in post-order traversal, tag resolution and collision checks" {
  let original = read("{[k] #app/id [nil]}")
  let seen : Array[String] = []
  let result = transform(original, node => {
    seen.push(node.kind())
    match node {
      Symbol("k") => Symbol("new")
      Vector([Symbol("new")]) => Keyword("updated")
      _ => node
    }
  })
  assert_eq(seen, ["symbol", "vector", "nil", "vector", "tagged", "map"])
  assert_eq(write(result), "{:updated #app/id [nil]}")
  assert_eq(write(original), "{[k] #app/id [nil]}")
  let with_tag = read("{#app/key [1] :a (2) :b}")
  assert_eq(
    write(resolve_tag(with_tag, "app/key", key => key)),
    "{[1] :a (2) :b}",
  )
  let collision = try {
    ignore(resolve_tag(with_tag, "app/key", _ => Vector([Integer("2")])))
    false
  } catch {
    Invalid(_) => true
    _ => false
  }
  assert_true(collision)
  assert_eq(write(with_tag), "{#app/key [1] :a (2) :b}")
}
