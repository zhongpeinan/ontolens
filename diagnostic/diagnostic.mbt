///|
/// Pipeline stage responsible for a diagnostic.
#derive(Eq, Hash, Compare, Debug)
pub(all) enum Stage {
  Extract
  Utf8
  JsonParse
  Adapt
  Decode
  Version
  Validate
}

///|
/// Diagnostic severity level.
#derive(Eq, Hash, Compare, Debug)
pub(all) enum Severity {
  Error
  Warning
}

///|
/// Stage-specific diagnostic anchored to an input JSON Pointer and optional
/// subject reference.
#derive(Eq, Debug)
pub struct Diagnostic {
  stage : Stage
  severity : Severity
  code : String
  path : @model.JsonPointer
  subject : @model.ScopedRef?
  message : String
}

///|
/// Constructs an error `Diagnostic`.
pub fn Diagnostic::error(
  stage~ : Stage,
  code~ : String,
  path~ : @model.JsonPointer,
  subject? : @model.ScopedRef,
  message~ : String,
) -> Diagnostic {
  { stage, severity: Error, code, path, subject, message, }
}

///|
/// Constructs a warning `Diagnostic`.
pub fn Diagnostic::warning(
  stage~ : Stage,
  code~ : String,
  path~ : @model.JsonPointer,
  subject? : @model.ScopedRef,
  message~ : String,
) -> Diagnostic {
  { stage, severity: Warning, code, path, subject, message, }
}

///|
fn escape_pointer_token(token : String) -> String {
  let buf = StringBuilder()
  for c in token {
    match c {
      '~' => buf.write_string("~0")
      '/' => buf.write_string("~1")
      _ => buf.write_char(c)
    }
  }
  buf.to_string()
}

///|
/// Appends an RFC 6901 escaped object key token to `base`.
pub fn pointer_child(
  base : @model.JsonPointer,
  token : String,
) -> @model.JsonPointer {
  let raw = base.raw + "/" + escape_pointer_token(token)
  @model.JsonPointer::parse(raw) catch {
    _ => abort("unreachable: escaped pointer token produced invalid pointer")
  }
}

///|
/// Appends a zero-based array index segment to `base`.
pub fn pointer_index(
  base : @model.JsonPointer,
  index : Int32,
) -> @model.JsonPointer {
  pointer_child(base, index.to_string())
}
