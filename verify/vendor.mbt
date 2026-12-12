///|
fn eval_vendor_groupable(
  index : @index.SemanticIndex,
  rule : Rule,
  subject : @model.DatasetRef,
  binding : Binding?,
) -> Finding {
  let dimension = binding.bind(b => b.vendor_dimension)
  let expected : Json = {
    "dimension": dimension.map_or(Json::null(), Json::string),
    "groupable": true,
  }
  match dimension {
    None =>
      dimension_unbound(rule, subject, expected, binding, "vendor_dimension")
    Some(local_id) =>
      match index.dimension(bound_dimension_ref(subject, local_id)) {
        Found(record, ..) => {
          let verdict = match record.groupable.value() {
            Some(true) => Pass
            Some(false) => Fail
            None => Unknown
          }
          make_finding(
            rule,
            Some(subject),
            verdict,
            expected,
            {
              "status": "present",
              "groupable": record.groupable
              .value()
              .map_or(Json::null(), Json::boolean),
            },
            if verdict == Unknown {
              Partial
            } else {
              Complete
            },
            evidence_model(
              record.groupable.at(),
              reason?=record.groupable.reason().map(observation_reason),
            ),
          )
        }
        Absent(coverage) =>
          dimension_missing(rule, subject, expected, coverage, true)
        Unobserved(coverage) =>
          dimension_missing(rule, subject, expected, coverage, false)
      }
  }
}

///|
fn bound_dimension_ref(
  subject : @model.DatasetRef,
  local_id : String,
) -> @model.DimensionRef {
  // Both identifiers were validated when the contract was parsed.
  @model.DimensionRef::new(dataset_id=subject.dataset_id, local_id~) catch {
    _ => abort("invalid bound dimension reference")
  }
}

///|
fn dimension_unbound(
  rule : Rule,
  subject : @model.DatasetRef,
  expected : Json,
  binding : Binding?,
  slot : String,
) -> Finding {
  make_finding(
    rule,
    Some(subject),
    Fail,
    expected,
    { "status": "missing_binding", "slot": Json::string(slot) },
    Complete,
    [
      evidence_contract(
        binding.map_or(rule.at, b => b.at),
        reason="missing_binding",
      ),
    ],
  )
}

///|
fn dimension_missing(
  rule : Rule,
  subject : @model.DatasetRef,
  expected : Json,
  coverage : @index.CoverageEvidence,
  absent : Bool,
) -> Finding {
  make_finding(
    rule,
    Some(subject),
    if absent {
      Fail
    } else {
      Unknown
    },
    expected,
    { "status": if absent { "absent" } else { "unobserved" } },
    coverage.coverage,
    evidence_model(coverage.at, reason?=coverage.reason.map(observation_reason)),
  )
}

///|
fn observation_reason(reason : @model.UnavailableReason) -> String {
  match reason {
    Omitted => "omitted"
    Unsupported => "unsupported"
    Redacted => "redacted"
  }
}
