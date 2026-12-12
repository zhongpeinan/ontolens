///|
let sessions : Map[Int, @index.SemanticIndex] = Map([])

///|
let next_session : Ref[Int] = Ref(0)

///|
fn open_session(
  section_json : String,
  sha256 : String,
  max_section_bytes : Int,
  max_records : Int,
  max_expression_depth : Int,
) -> Result[Int, String] {
  let limits = @telora.Limits::new(
    max_section_bytes~,
    max_records~,
    max_expression_depth~,
  )
  match @telora.adapt_telora_str(section_json, sha256~, limits~) {
    Adapted(validated) => {
      let id = next_session.val
      next_session.val += 1
      sessions[id] = @index.SemanticIndex::new(validated)
      Ok(id)
    }
    Failed(diagnostics) => Err(diagnostics_to_json(diagnostics).stringify())
  }
}

///|
fn overview(id : Int) -> String {
  @codec.encode_inspection_overview(sessions[id])
}

///|
fn lookup(id : Int, relation : Bool, key : String) -> Result[String, String] {
  let index = sessions[id]
  try {
    if relation {
    Ok(@codec.encode_inspection_relation(index, @model.RelationRef::new(key)))
  } else {
    Ok(@codec.encode_inspection_entity(index, @model.DatasetRef::new(key)))
    }
  } catch {
    _ => {
      let diagnostics : Json = [
        {
          "stage": "args",
          "severity": "error",
          "code": "invalid_selector",
          "path": "",
          "subject": Json::null(),
          "message": "Expected overview with no ID, or entity/relation with a nonempty ID",
        },
      ]
      Err(diagnostics.stringify())
    }
  }
}

///|
fn close_session(id : Int) -> Unit {
  sessions.remove(id)
}
