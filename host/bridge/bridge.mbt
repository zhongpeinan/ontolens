///|
fn stage_name(stage : @diagnostic.Stage) -> String {
  match stage {
    Extract => "extract"
    Utf8 => "utf8"
    JsonParse => "json_parse"
    Adapt => "adapt"
    Decode => "decode"
    Version => "version"
    Validate => "validate"
  }
}

///|
fn severity_name(sev : @diagnostic.Severity) -> String {
  match sev {
    Error => "error"
    Warning => "warning"
  }
}

///|
fn diagnostic_to_json(d : @diagnostic.Diagnostic) -> Json {
  let obj : Map[String, Json] = Map([])
  obj["stage"] = Json::string(stage_name(d.stage))
  obj["severity"] = Json::string(severity_name(d.severity))
  obj["code"] = Json::string(d.code)
  obj["path"] = Json::string(d.path.raw)
  obj["message"] = Json::string(d.message)
  match d.subject {
    Some(s) => obj["subject"] = Json::string(repr(s))
    None => obj["subject"] = Json::null()
  }
  Json::object(obj)
}

///|
fn diagnostics_to_json(diags : ReadOnlyArray[@diagnostic.Diagnostic]) -> Json {
  let entries = []
  for diagnostic in diags {
    entries.push(diagnostic_to_json(diagnostic))
  }
  Json::array(entries)
}

///|
/// JS host bridge entrypoint: adapts `telora.build.information` JSON into a
/// serialized Model IR snapshot or structured diagnostics JSON envelope.
#export_name("adapt_telora_to_json")
pub fn adapt_telora_to_json(
  section_json : String,
  sha256 : String,
  max_section_bytes : Int32,
  max_records : Int32,
  max_expression_depth : Int32,
) -> String {
  let limits = @telora.Limits::new(
    max_section_bytes~,
    max_records~,
    max_expression_depth~,
  )
  match @telora.adapt_telora_str(section_json, sha256~, limits~) {
    Adapted(validated) =>
      "{\"ok\":true,\"snapshot\":" +
      @codec.encode_validated_str(validated) +
      "}"
    Failed(diags) => {
      let env : Map[String, Json] = Map([])
      env["ok"] = Json::boolean(false)
      env["diagnostics"] = diagnostics_to_json(diags)
      Json::object(env).stringify()
    }
  }
}

///|
priv enum InspectionSelector {
  Overview
  Entity(@model.DatasetRef)
  Relation(@model.RelationRef)
}

///|
fn inspection_selector(kind : String, id : String) -> InspectionSelector? {
  match kind {
    "overview" if id == "" => Some(Overview)
    "entity" => Some(Entity(@model.DatasetRef::new(id))) catch { _ => None }
    "relation" =>
      Some(Relation(@model.RelationRef::new(id))) catch {
        _ => None
      }
    _ => None
  }
}

///|
/// JS host bridge entrypoint for inspecting validated Telora observations.
#export_name("inspect_telora_to_json")
pub fn inspect_telora_to_json(
  section_json : String,
  sha256 : String,
  max_section_bytes : Int32,
  max_records : Int32,
  max_expression_depth : Int32,
  kind : String,
  id : String,
) -> String {
  guard inspection_selector(kind, id) is Some(selector) else {
    let diagnostic : Json = {
      "stage": "args",
      "severity": "error",
      "code": "invalid_selector",
      "path": "",
      "subject": Json::null(),
      "message": "Expected overview with no ID, or entity/relation with a nonempty ID",
    }
    let envelope : Json = {
      "ok": false,
      "diagnostics": [diagnostic],
      "inspection": Json::null(),
    }
    return envelope.stringify()
  }
  let limits = @telora.Limits::new(
    max_section_bytes~,
    max_records~,
    max_expression_depth~,
  )
  match @telora.adapt_telora_str(section_json, sha256~, limits~) {
    Adapted(validated) => {
      let index = @index.SemanticIndex::new(validated)
      let inspection = match selector {
        Overview => @codec.encode_inspection_overview(index)
        Entity(dataset) => @codec.encode_inspection_entity(index, dataset)
        Relation(relation) => @codec.encode_inspection_relation(index, relation)
      }
      "{\"ok\":true,\"diagnostics\":[],\"inspection\":" + inspection + "}"
    }
    Failed(diags) => {
      let envelope : Json = {
        "ok": false,
        "diagnostics": diagnostics_to_json(diags),
        "inspection": Json::null(),
      }
      envelope.stringify()
    }
  }
}
