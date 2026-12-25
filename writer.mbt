///|
priv struct Output {
  builder : StringBuilder
  limit : Int32
  tight : Bool
  mut size : Int32
  spans : Array[CompactSpan]?
}

///|
fn Output::new(
  limit : Int32,
  tight~ : Bool = false,
  spans~ : Array[CompactSpan]? = None,
) -> Output {
  { builder: StringBuilder(), limit, tight, spans, size: 0, }
}

///|
fn Output::put(self : Output, text : String) -> Unit raise EdnError {
  guard text.length() <= self.limit - self.size else {
    raise Limit("output units")
  }
  self.size += text.length()
  self.builder.write_string(text)
}

///|
fn Output::char(self : Output, c : Char) -> Unit raise EdnError {
  self.put(c.to_string())
}

///|
fn Output::token(
  self : Output,
  text : String,
  limit : Int32,
) -> Unit raise EdnError {
  guard text.length() <= limit || text.char_length() <= limit else {
    raise Limit("output token length")
  }
  self.put(text)
}

///|
// Prefer escaped control characters. Literal controls are also valid inside
// EDN strings, and may be the only spelling that fits the original budget.
fn quoted_output(
  text : String,
  out : Output,
  limit : Int32,
) -> Unit raise EdnError {
  let mut room = limit - text.char_length()
  guard room >= 2 else { raise Limit("output string token") }
  room -= 2
  let mut extra = 0
  let mut escape = !out.tight
  for c in text {
    if c == '"' || c == '\\' {
      guard room > 0 else { raise Limit("output string token") }
      room -= 1
    } else if escape && c.to_int() < 32 {
      let cost = match c {
        '\n' | '\r' | '\t' | '\b' | '\u{000c}' => 1
        _ => 5
      }
      if cost > room - extra {
        escape = false
      } else {
        extra += cost
      }
    }
  }
  escape = escape && extra <= room
  out.put("\"")
  for c in text {
    if !escape && c.to_int() < 32 {
      out.char(c)
      continue
    }
    match c {
      '"' => out.put("\\\"")
      '\\' => out.put("\\\\")
      '\n' => out.put("\\n")
      '\r' => out.put("\\r")
      '\t' => out.put("\\t")
      '\b' => out.put("\\b")
      '\u{000c}' => out.put("\\f")
      _ =>
        if c.to_int() < 32 {
          let n = c.to_int()
          let digits = "0123456789abcdef".to_array()
          out.put("\\u00")
          out.char(digits[n / 16])
          out.char(digits[n % 16])
        } else {
          out.char(c)
        }
    }
  }
  out.put("\"")
}

///|
fn float_text(x : Double) -> String {
  if is_negative_zero(x) {
    return "-0.0"
  }
  let text = x.to_string()
  if text.contains(".") || text.contains("e") || text.contains("E") {
    text
  } else {
    text + ".0"
  }
}

///|
// Shift the decimal point without rounding again. Keep the ordinary spelling
// whenever possible, including the sign of a floating zero.
fn bounded_float_text(
  x : Double,
  limit : Int32,
  tight~ : Bool = false,
) -> String raise EdnError {
  let text = float_text(x)
  if x != 0.0 && (tight || text.length() > limit) {
    let shorter = decimal_key(text)
    if shorter.length() < text.length() && shorter.length() <= limit {
      return shorter
    }
  }
  if text.length() <= limit {
    return text
  }
  raise Limit("output float token")
}

///|
fn character_text(c : Char, limit : Int32) -> String {
  match c {
    ' ' => "\\space"
    '\t' => "\\tab"
    '\n' if limit >= 8 => "\\newline"
    '\r' if limit >= 7 => "\\return"
    _ => {
      if !c.is_whitespace() && (!c.is_control() || limit < 6) {
        return "\\" + c.to_string()
      }
      let n = c.to_int()
      let digits = "0123456789abcdef".to_array()
      let result = StringBuilder()
      result.write_string("\\u")
      for shift in [12, 8, 4, 0] {
        result.write_char(digits[(n >> shift) & 15])
      }
      result.to_string()
    }
  }
}

///|
fn write_items(
  items : Array[Value],
  out : Output,
  work : Work,
  depth : Int32,
  canonical : Bool,
) -> Unit raise EdnError {
  for i in 0..<items.length() {
    if i > 0 {
      out.put(" ")
    }
    write_inner(items[i], out, work, depth + 1, canonical)
  }
}

///|
fn render_inner(
  value : Value,
  work : Work,
  depth : Int32,
  canonical : Bool,
  tight~ : Bool = false,
) -> String raise EdnError {
  let out = Output::new(work.limits.input, tight~)
  write_inner(value, out, work, depth, canonical)
  out.builder.to_string()
}

///|
fn write_inner(
  value : Value,
  out : Output,
  work : Work,
  depth : Int32,
  canonical : Bool,
) -> Unit raise EdnError {
  work.tick(depth)
  // Only pretty requests a preorder index into the compact document.
  let start = out.size
  let index = match out.spans {
    Some(spans) => {
      let i = spans.length()
      spans.push({ start, stop: start, next: i, })
      i
    }
    None => 0
  }
  let limit = work.limits.token
  match value {
    Nil => out.token("nil", limit)
    Bool(x) => out.token(if x { "true" } else { "false" }, limit)
    Integer(x) | Symbol(x) => out.token(x, limit)
    BigInteger(x) => out.token(x + "N", limit)
    Decimal(x) => out.token(x + "M", limit)
    Float(x) => out.put(bounded_float_text(x, limit, tight=out.tight))
    Text(x) => quoted_output(x, out, limit)
    Keyword(x) => out.token(":" + x, limit)
    Character(c) =>
      out.token(character_text(c, if out.tight { 2 } else { limit }), limit)
    Tagged(name, child) => {
      out.token("#" + name, limit)
      out.put(" ")
      write_inner(child, out, work, depth + 1, canonical)
    }
    List(items) => {
      out.put("(")
      write_items(items, out, work, depth, canonical)
      out.put(")")
    }
    Vector(items) => {
      out.put("[")
      write_items(items, out, work, depth, canonical)
      out.put("]")
    }
    Set(items) => {
      out.token("#{", limit)
      if canonical {
        let rendered = items.map(item => {
          render_inner(item, work, depth + 1, true, tight=out.tight)
        })
        rendered.sort_by((a, b) => a.lexical_compare(b))
        for i in 0..<rendered.length() {
          if i > 0 {
            out.put(" ")
          }
          out.put(rendered[i])
        }
      } else {
        write_items(items, out, work, depth, false)
      }
      out.put("}")
    }
    Mapping(entries) => {
      out.put("{")
      if canonical {
        let rendered = entries.map(entry => {
          let (key, item) = entry
          (render_inner(key, work, depth + 1, true, tight=out.tight), item)
        })
        rendered.sort_by((a, b) => a.0.lexical_compare(b.0))
        for i in 0..<rendered.length() {
          if i > 0 {
            out.put(" ")
          }
          let (key, item) = rendered[i]
          out.put(key)
          out.put(" ")
          write_inner(item, out, work, depth + 1, true)
        }
      } else {
        for i in 0..<entries.length() {
          if i > 0 {
            out.put(" ")
          }
          let (key, item) = entries[i]
          write_inner(key, out, work, depth + 1, false)
          out.put(" ")
          write_inner(item, out, work, depth + 1, false)
        }
      }
      out.put("}")
    }
  }
  if out.spans is Some(spans) {
    spans[index] = { start, stop: out.size, next: spans.length(), }
  }
}

///|
/// Deterministic compact EDN for a given representation. canonical=true sorts
/// map keys and set elements lexically by serialized text; this is not an EDN hash.
pub fn write(
  value : Value,
  canonical~ : Bool = false,
  limits~ : Limits = Limits::default(),
) -> String raise EdnError {
  validate_value(value, limits~)
  // A locally affordable escape can leave too little room for later items.
  // Retry the whole document once, without relaxing any budget or precision.
  render_inner(value, Work::new(limits), 0, canonical) catch {
    Limit("output units") =>
      render_inner(value, Work::new(limits), 0, canonical, tight=true)
    e => raise e
  }
}
