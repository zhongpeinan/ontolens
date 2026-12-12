///|
#export_name("lint_telora_to_json")
pub fn lint_telora_to_json(
  section_json : String,
  sha256 : String,
  max_section_bytes : Int32,
  max_records : Int32,
  max_expression_depth : Int32,
  contract_json : String,
) -> String {
  let contract = match @verify.parse_contract(contract_json) {
    Parsed(value) => value
    Invalid(errors) => {
      let failure : Json = {
        "ok": false,
        "diagnostics": @verify.contract_diagnostics_json(errors),
      }
      return failure.stringify()
    }
  }
  let limits = @telora.Limits::new(
    max_section_bytes~,
    max_records~,
    max_expression_depth~,
  )
  let result : Json = match
    @telora.adapt_telora_str(section_json, sha256~, limits~) {
    Failed(errors) =>
      { "ok": false, "diagnostics": diagnostics_to_json(errors) }
    Adapted(validated) => {
      let findings = @verify.evaluate(
        @index.SemanticIndex::new(validated),
        contract,
      )
      let source = validated.as_snapshot().source
      {
        "ok": true,
        "report": {
          "source": {
            "sha256": source.sha256,
            "profile": source.profile,
            "revision": match source.revision {
              Some(value) => Json::string(value)
              None => Json::null()
            },
            "adapter": source.adapter,
          },
          "findings": @verify.findings_json(findings),
          "blocking": @verify.exit_code(findings) != 0,
        },
      }
    }
  }
  result.stringify()
}
