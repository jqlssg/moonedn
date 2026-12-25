///|
fn main raise {
  let reader = @edn.Reader::new(
    "; events\n#app/event {:kind :start :seq 1}\n#_[:ignored] #app/event {:kind :stop :seq 2}",
  )
  let mut count = 0
  while reader.read_next() is Some(event) {
    let payload = @edn.resolve_tag(event, "app/event", value => value)
    let stats = @edn.inspect_value(payload)
    assert_eq(stats.map_entries, 2)
    println(@edn.pretty(payload))
    count += 1
  }
  assert_eq(count, 2)
  let invalid = "{:x [1 2}"
  let result = try {
    ignore(@edn.read(invalid))
    None
  } catch {
    error => Some(@edn.diagnose(invalid, error))
  }
  guard result is Some(diagnostic) &&
    diagnostic.line is Some(line) &&
    diagnostic.column is Some(column) else {
    fail("expected a diagnostic with source location")
  }
  assert_eq((line, column), (1, 9))
  println("\{line}:\{column} " + diagnostic.message)
  println("events=" + count.to_string())
}
