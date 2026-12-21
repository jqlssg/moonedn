///|
fn main raise {
  let message = @edn.read(
    "{:id 123456789012345678901234567890N :amount 12.3400M :angle -0.0 :route (service/send) [1 2] #app/result #{:ok :cached}}",
  )
  let transport = @edn.to_tagged_json(message).stringify()
  let restored = @edn.from_tagged_json(@json.parse(transport))
  let angle = @edn.require_at(restored, [@edn.Key(@edn.Keyword("angle"))])
  guard angle is @edn.Float(x) else { fail("expected a floating angle") }
  assert_eq(x.reinterpret_as_int64(), -9223372036854775808L)
  assert_eq(@edn.write(restored), @edn.write(message))
  println(transport)
  println(@edn.write(restored, canonical=true))
  let ordinary = @edn.to_plain_json(
    @edn.read("{:status \"ok\" :retries 3}"),
    keyword_keys=true,
  )
  println(ordinary.stringify())
}
