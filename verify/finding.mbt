///|
#derive(Eq, @debug.Debug)
pub(all) enum Verdict {
  Pass
  Fail
  Unknown
  NotApplicable
}

///|
#derive(Compare, Eq, @debug.Debug)
pub(all) enum EvidenceSource {
  Contract
  Model
}

///|
#derive(Eq, @debug.Debug)
pub(all) struct Evidence {
  source : EvidenceSource
  path : @model.JsonPointer
  reason : String?
}

///|
pub struct Finding {
  rule : String
  subject : @model.DatasetRef?
  verdict : Verdict
  required : Bool
  expected : Json
  observed : Json
  coverage : @model.Coverage
  evidence : ReadOnlyArray[Evidence]
}

///|
fn evidence_model(
  at : @model.EvidencePaths,
  reason? : String,
) -> Array[Evidence] {
  at.paths.iter().map(fn(path) { { source: Model, path, reason, } }).collect()
}

///|
fn evidence_contract(path : @model.JsonPointer, reason? : String) -> Evidence {
  { source: Contract, path, reason, }
}

///|
fn compare_evidence(a : Evidence, b : Evidence) -> Int32 {
  let source_order = Compare::compare(a.source, b.source)
  if source_order != 0 {
    return source_order
  }
  let path_order = Compare::compare(a.path, b.path)
  if path_order != 0 {
    return path_order
  }
  match (a.reason, b.reason) {
    (None, None) => 0
    (None, Some(_)) => -1
    (Some(_), None) => 1
    (Some(a), Some(b)) => @model.compare_utf8(a, b)
  }
}

///|
fn ordered_evidence(evidence : Array[Evidence]) -> ReadOnlyArray[Evidence] {
  let sorted = evidence.copy()
  sorted.sort_by(compare_evidence)
  let unique : Array[Evidence] = []
  for item in sorted {
    if unique.last() != Some(item) {
      unique.push(item)
    }
  }
  ReadOnlyArray::from_array(unique)
}

///|
fn make_finding(
  rule : Rule,
  subject : @model.DatasetRef?,
  verdict : Verdict,
  expected : Json,
  observed : Json,
  coverage : @model.Coverage,
  evidence : Array[Evidence],
) -> Finding {
  {
    rule: rule.id,
    subject,
    verdict,
    required: rule.required,
    expected,
    observed,
    coverage,
    evidence: ordered_evidence(evidence),
  }
}

///|
fn Verdict::tag(self : Verdict) -> String {
  match self {
    Pass => "pass"
    Fail => "fail"
    Unknown => "unknown"
    NotApplicable => "not_applicable"
  }
}

///|
fn coverage_tag(coverage : @model.Coverage) -> String {
  match coverage {
    Complete => "complete"
    Partial => "partial"
    Unavailable => "unavailable"
  }
}

///|
pub fn findings_json(findings : ReadOnlyArray[Finding]) -> Json {
  Json::array(
    findings
    .iter()
    .map(fn(finding) -> Json {
      let subject : Json = match finding.subject {
        Some(subject) => ["dataset", subject.dataset_id]
        None => Json::null()
      }
      let evidence = finding.evidence
        .iter()
        .map(fn(item) {
          let source = match item.source {
            Contract => "contract"
            Model => "model"
          }
          let properties : Map[String, Json] = {
            "source": Json::string(source),
            "path": Json::string(item.path.raw),
          }
          if item.reason is Some(reason) {
            properties["reason"] = Json::string(reason)
          }
          Json::object(properties)
        })
      {
        "rule": finding.rule,
        "subject": subject,
        "verdict": finding.verdict.tag(),
        "required": finding.required,
        "expected": finding.expected,
        "observed": finding.observed,
        "coverage": coverage_tag(finding.coverage),
        "evidence": Json::array(evidence.collect()),
      }
    })
    .collect(),
  )
}

///|
pub fn exit_code(findings : ReadOnlyArray[Finding]) -> Int32 {
  for finding in findings {
    if finding.required && finding.verdict is (Fail | Unknown) {
      return 1
    }
  }
  0
}
