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
  let declaration = match dataset.clock.value() {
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
    Some(Some(value)) => value
  }
  match index.dimension(bound_dimension_ref(subject, local_id)) {
    Found(record, ..) => {
      let evidence = evidence_model(dataset.clock.at())
      fn stop(verdict : Verdict, observed : Json) -> Finding {
        make_finding(
          rule,
          Some(subject),
          verdict,
          expected,
          observed,
          if verdict == Unknown {
            Partial
          } else {
            Complete
          },
          evidence,
        )
      }
      guard declaration.profile == "telora/ontology-knowledge-javascript-v1" &&
        declaration.raw is String(clock) &&
        !clock.is_empty() else {
        return stop(Unknown, { "status": "unsupported_clock" })
      }
      add_clock_fact(evidence, record.source_field)
      guard record.source_field.value() is Some(source) else {
        return stop(Unknown, { "status": "source_unobserved" })
      }
      guard source is Some(id) else {
        return stop(Fail, { "status": "source_absent" })
      }
      if id.owner() != subject || id.local_id != clock {
        return stop(Fail, {
          "status": "clock_source_mismatch",
          "clock": clock,
          "source": id.local_id,
        })
      }
      add_clock_fact(evidence, record.utc_bucket)
      guard record.utc_bucket.value() is Some(bucket) else {
        return stop(Unknown, { "status": "bucket_unobserved" })
      }
      if bucket is Some(unit) {
        return stop(Fail, { "status": "bucketed_clock", "unit": unit })
      }
      guard record.computed is Some(computed) else {
        for item in evidence_model(record.at, reason="omitted") {
          evidence.push(item)
        }
        return stop(Unknown, { "status": "computed_unobserved" })
      }
      add_clock_fact(evidence, computed)
      guard computed.value() is Some(derived) else {
        return stop(Unknown, { "status": "computed_unobserved" })
      }
      if derived {
        return stop(Fail, { "status": "computed_clock" })
      }
      add_clock_fact(evidence, record.filterable)
      guard record.filterable.value() is Some(filterable) else {
        return stop(Unknown, { "status": "filterability_unobserved" })
      }
      if !filterable {
        return stop(Fail, { "status": "clock_not_filterable" })
      }
      let field = match index.field(id) {
        Found(field, ..) => field
        Absent(c) | Unobserved(c) => {
          for
            item in evidence_model(
              c.at,
              reason?=c.reason.map(observation_reason),
            ) {
            evidence.push(item)
          }
          return stop(if c.coverage == Complete { Fail } else { Unknown }, {
            "status": "clock_field_missing",
          })
        }
      }
      add_clock_fact(evidence, field.logical_type)
      add_clock_fact(evidence, record.output_type)
      guard field.logical_type.value() is Some(Nominal(logical)) &&
        record.output_type.value() is Some(Nominal(output)) else {
        return stop(Unknown, { "status": "clock_type_unobserved" })
      }
      if !compatible_clock_type(logical, output) {
        return stop(Fail, {
          "status": "clock_type_mismatch",
          "logical": logical,
          "output": output,
        })
      }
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
      add_clock_fact(evidence, record.operators)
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

///|
fn compatible_clock_type(logical : String, output : String) -> Bool {
  match logical {
    "ontology/scalars::DateTimeUtc" | "DateTimeUtc" =>
      output == "Text" || output == "DateTimeUtc" || output == logical
    "ontology/scalars::EpochMillis" | "EpochMillis" =>
      output == "Integer" || output == "EpochMillis" || output == logical
    _ => false
  }
}

///|
fn[T] add_clock_fact(evidence : Array[Evidence], fact : @model.Fact[T]) -> Unit {
  for
    item in evidence_model(
      fact.at(),
      reason?=fact.reason().map(observation_reason),
    ) {
    evidence.push(item)
  }
}
