///|
pub(all) struct Layout {
  width : Int32
  indent : Int32
}

///|
pub fn Layout::default() -> Layout {
  { width: 80, indent: 2, }
}

///|
fn newline_indent(
  out : Output,
  level : Int32,
  layout : Layout,
) -> Unit raise EdnError {
  out.put("\n")
  for _ in 0..<(level * layout.indent) {
    out.put(" ")
  }
}

///|
// Offsets are UTF-16 boundaries from Output. next skips every descendant
// when the whole subtree fits on a line.
priv struct CompactSpan {
  start : Int32
  stop : Int32
  next : Int32
}

///|
priv struct PrettyPlan {
  text : String
  spans : Array[CompactSpan]
  mut cursor : Int32
}

///|
fn pretty_inner(
  value : Value,
  out : Output,
  plan : PrettyPlan,
  level : Int32,
  layout : Layout,
  key_width~ : Int32 = 0,
) -> Unit raise EdnError {
  let span = plan.spans[plan.cursor]
  plan.cursor += 1
  let compact = plan.text[span.start:span.stop]
  let space = layout.width - level * layout.indent
  if key_width > 0 {
    if compact.length() < space - key_width {
      out.put(" ")
    } else {
      newline_indent(out, level, layout)
    }
  }
  if compact.length() <= space {
    out.put(compact.to_owned())
    plan.cursor = span.next
    return
  }
  match value {
    List(items) | Vector(items) | Set(items) => {
      let (open, close) = match value {
        List(_) => ("(", ")")
        Vector(_) => ("[", "]")
        _ => ("#{", "}")
      }
      out.put(open)
      for item in items {
        newline_indent(out, level + 1, layout)
        pretty_inner(item, out, plan, level + 1, layout)
      }
      if !items.is_empty() {
        newline_indent(out, level, layout)
      }
      out.put(close)
    }
    Mapping(entries) => {
      out.put("{")
      for (key, item) in entries {
        newline_indent(out, level + 1, layout)
        let start = out.size
        pretty_inner(key, out, plan, level + 1, layout)
        pretty_inner(
          item,
          out,
          plan,
          level + 1,
          layout,
          key_width=out.size - start,
        )
      }
      if !entries.is_empty() {
        newline_indent(out, level, layout)
      }
      out.put("}")
    }
    Tagged(name, child) => {
      out.put("#" + name)
      newline_indent(out, level + 1, layout)
      pretty_inner(child, out, plan, level + 1, layout)
    }
    _ => out.put(compact.to_owned())
  }
}

///|
/// Width is a preferred line width; long indivisible scalars are never split.
/// Comments and original whitespace are intentionally not preserved.
pub fn pretty(
  value : Value,
  layout~ : Layout = Layout::default(),
  limits~ : Limits = Limits::default(),
) -> String raise EdnError {
  guard layout.width >= 16 &&
    layout.width <= 240 &&
    layout.indent >= 1 &&
    layout.indent <= 8 else {
    raise Invalid("layout range")
  }
  validate_value(value, limits~)
  let out = Output::new(limits.input)
  try {
    let spans = []
    let flat = Output::new(limits.input, spans=Some(spans))
    write_inner(value, flat, Work::new(limits), 0, false)
    let plan = PrettyPlan::{ text: flat.builder.to_string(), spans, cursor: 0, }
    pretty_inner(value, out, plan, 0, layout)
  } catch {
    // Width is a preference; an oversized layout can still fit compactly.
    Limit("output units") => return write(value, limits~)
    e => raise e
  }
  out.builder.to_string()
}
