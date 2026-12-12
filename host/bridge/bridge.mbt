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
      let arr : Array[Json] = []
      for d in diags {
        arr.push(diagnostic_to_json(d))
      }
      let env : Map[String, Json] = Map([])
      env["ok"] = Json::boolean(false)
      env["diagnostics"] = Json::array(arr)
      Json::object(env).stringify()
    }
  }
}
