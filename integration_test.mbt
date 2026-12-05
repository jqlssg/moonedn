///|
test "public application workflows" {
  let config = @moonedn.read("{:env #app/env \"HOST\" :port 8080}")
  let resolved = @moonedn.resolve_tag(config, "app/env", v => {
    match v {
      @moonedn.Text("HOST") => @moonedn.Text("localhost")
      _ => raise @moonedn.Invalid("unknown environment key")
    }
  })
  let updated = @moonedn.transact(resolved, [
    @moonedn.Put([], @moonedn.Keyword("port"), @moonedn.Integer("9090")),
  ])
  assert_eq(@moonedn.write(updated), "{:env \"localhost\" :port 9090}")
  assert_true(
    @moonedn.equivalent(
      updated,
      @moonedn.from_tagged_json(@moonedn.to_tagged_json(updated)),
    ),
  )
}

///|
test "public negative zero serialization preserves observable sign" {
  for text in ["-0.0", "-0e0", "-1e-9999"] {
    let value = @moonedn.read(text)
    assert_eq(@moonedn.write(value), "-0.0")
    for
      restored in [
        @moonedn.read(@moonedn.write(value)),
        @moonedn.read(@moonedn.pretty(value)),
        @moonedn.from_tagged_json(@moonedn.to_tagged_json(value)),
        @moonedn.from_plain_json(@moonedn.to_plain_json(value)),
      ] {
      guard restored is @moonedn.Float(x) else {
        fail("expected floating zero")
      }
      assert_true(x.reinterpret_as_int64() < 0L)
      assert_true((1.0 / x).is_neg_inf())
    }
  }
}
