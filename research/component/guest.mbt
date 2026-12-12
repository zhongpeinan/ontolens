///|
pub fn load(
  section_json : String,
  sha256 : String,
  max_section_bytes : Int32,
  max_records : Int32,
  max_expression_depth : Int32,
) -> Result[Session, String] {
  open_session(
    section_json, sha256, max_section_bytes, max_records, max_expression_depth,
  ).map(Session::new)
}

///|
pub fn Session::dtor(self : Session) -> Unit {
  let Session(id) = self
  close_session(id)
}

///|
pub fn Session::overview(self : Session) -> String {
  let Session(id) = self
  overview(id)
}

///|
pub fn Session::lookup(
  self : Session,
  kind : LookupKind,
  id : String,
) -> Result[String, String] {
  let Session(rep) = self
  lookup(rep, kind is RELATION, id)
}
