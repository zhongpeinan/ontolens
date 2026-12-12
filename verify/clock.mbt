///|
fn token_json(tokens : @model.TokenSet) -> Json {
  Json::array(tokens.items.iter().map(Json::string).collect())
}

///|
fn eval_kpi_clock(
  index : @index.SemanticIndex,
  rule : Rule,
  subject : @model.DatasetRef,
  binding : Binding?,
) -> Finding {
  guard rule.kind is KpiClock(required) else {
    abort("expected KPI clock rule")
  }
  let dimension = binding.bind(b => b.clock_dimension)
  let expected : Json = {
    "dimension": dimension.map_or(Json::null(), Json::string),
    "required_operators": token_json(required),
  }
  guard dimension is Some(local_id) else {
    return dimension_unbound(
      rule, subject, expected, binding, "clock_dimension",
    )
  }
  let dataset = match index.dataset(subject) {
    Found(dataset, ..) => dataset
    Absent(coverage) =>
      return dimension_missing(rule, subject, expected, coverage, true)
    Unobserved(coverage) =>
      return dimension_missing(rule, subject, expected, coverage, false)
  }
  match dataset.clock.value() {
    None =>
      return make_finding(
        rule,
        Some(subject),
        Unknown,
        expected,
        { "status": "clock_unobserved" },
        Partial,
        evidence_model(
          dataset.clock.at(),
          reason?=dataset.clock.reason().map(observation_reason),
        ),
      )
    Some(None) =>
      return make_finding(
        rule,
        Some(subject),
        Fail,
        expected,
        { "status": "clock_absent" },
        Complete,
        evidence_model(dataset.clock.at()),
      )
    Some(Some(_)) => ()
  }
  match index.dimension(bound_dimension_ref(subject, local_id)) {
    Found(record, ..) => {
      let result : (Verdict, Json, @model.Coverage) = match
        record.operators.value() {
        None => (Unknown, { "status": "operators_unobserved" }, Partial)
        Some(actual) => {
          let missing = required.items
            .iter()
            .filter(op => !actual.contains(op))
            .map(Json::string)
            .collect()
          (
            if missing.is_empty() {
              Pass
            } else {
              Fail
            },
            {
              "status": "present",
              "operators": token_json(actual),
              "missing_operators": Json::array(missing),
            },
            Complete,
          )
        }
      }
      let (verdict, observed, coverage) = result
      let evidence = evidence_model(dataset.clock.at())
      for
        item in evidence_model(
          record.operators.at(),
          reason?=record.operators.reason().map(observation_reason),
        ) {
        evidence.push(item)
      }
      make_finding(
        rule,
        Some(subject),
        verdict,
        expected,
        observed,
        coverage,
        evidence,
      )
    }
    Absent(coverage) =>
      dimension_missing(rule, subject, expected, coverage, true)
    Unobserved(coverage) =>
      dimension_missing(rule, subject, expected, coverage, false)
  }
}
