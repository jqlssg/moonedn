///|
test "tokens and Unicode escapes" {
  let r = Reader::new(
    "; comment\n\"a\\n\\uD83D\\uDE42\" \\space \\] #foo/x #_ #{",
  )
  assert_true(r.next_token() is Some({ token: Quoted("a\n🙂"), .. }))
  assert_true(r.next_token() is Some({ token: CharLiteral(' '), .. }))
  assert_true(r.next_token() is Some({ token: CharLiteral(']'), .. }))
  assert_true(r.next_token() is Some({ token: Tag("foo/x"), .. }))
  assert_true(r.next_token() is Some({ token: Discard, .. }))
  assert_true(r.next_token() is Some({ token: SetOpen, .. }))
  assert_true(r.next_token() is None)
  for
    source in [
      "\"\\uD800\"", "\"\\uDC00\"", "\\uD800", "\\wat", "#", "#1x", "\"\\q\"",
    ] {
    let bad = try {
      let _ = Reader::new(source).next_token()
      false
    } catch {
      _ => true
    }
    assert_true(bad, msg=source)
  }
}

///|
test "token failures invalidate all subsequent reads, but EOF is stable" {
  for source in ["\\bad true", "\"\\q\" false", "#1 2", "toolong ok"] {
    let reader = Reader::new(source, limits={ ..Limits::default(), token: 5, })
    let failed = try {
      ignore(reader.next_token())
      false
    } catch {
      Syntax(_, _) => source != "toolong ok"
      Limit(_) => source == "toolong ok"
      _ => false
    }
    assert_true(failed, msg=source)
    let pos = reader.offset()
    let blocked = try {
      ignore(reader.next_token())
      false
    } catch {
      Invalid(_) => true
      _ => false
    }
    assert_true(blocked)
    let blocked_value = try {
      ignore(reader.read_next())
      false
    } catch {
      Invalid(_) => true
      _ => false
    }
    assert_true(blocked_value)
    assert_eq(reader.offset(), pos)
  }
  let complete = Reader::new("true ; end")
  assert_true(complete.next_token() is Some(_))
  assert_true(complete.next_token() is None)
  assert_true(complete.next_token() is None)
}
