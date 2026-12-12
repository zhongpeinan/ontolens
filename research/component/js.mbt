///|
#export_name("load")
pub fn load_for_js(
  section_json : String,
  sha256 : String,
  max_section_bytes : Int,
  max_records : Int,
  max_expression_depth : Int,
) -> String {
  let result : Json = match open_session(
    section_json,
    sha256,
    max_section_bytes,
    max_records,
    max_expression_depth,
  ) {
    Ok(id) => { "id": id }
    Err(diagnostics) => { "error": diagnostics }
  }
  result.stringify()
}

///|
#export_name("overview")
pub fn overview_for_js(id : Int) -> String {
  overview(id)
}

///|
#export_name("lookup")
pub fn lookup_for_js(id : Int, relation : Bool, key : String) -> String {
  match lookup(id, relation, key) {
    Ok(value) => value
    Err(error) => error
  }
}

///|
#export_name("drop")
pub fn drop_for_js(id : Int) -> Unit {
  close_session(id)
}
