///|
fn eval_sample_statistics(
  index : @index.SemanticIndex,
  rule : Rule,
  subject : @model.DatasetRef,
  binding : Binding?,
) -> Finding {
  guard rule.kind is SampleStatistics(spec) else {
    abort("expected sample_statistics rule")
  }
  let sample_field = binding.bind(b => b.sample_field)
  let requires_latest = spec.required_summaries.contains("Latest")
  let expected : Json = {
    "field": sample_field.map_or(Json::null(), Json::string),
    "required_primary": spec.required_primary.map_or(Json::null(), Json::string),
    "required_summaries": token_json(spec.required_summaries),
    "requires_latest_prerequisites": requires_latest,
  }
  guard sample_field is Some(field_name) else {
    return dimension_unbound(rule, subject, expected, binding, "sample_field")
  }
  let dataset = match index.dataset(subject) {
    Found(ds, ..) => ds
    Absent(coverage) =>
      return dimension_missing(rule, subject, expected, coverage, true)
    Unobserved(coverage) =>
      return dimension_missing(rule, subject, expected, coverage, false)
  }

  let evidence : Array[Evidence] = []
  let issues : Array[String] = []
  let mut has_unknown = false
  let mut status = "present"
  let mut observed_primary : Json = Json::null()
  let mut observed_summaries : Json = Json::null()
  let mut missing_summaries : Array[String] = []

  match dataset.samples {
    None => {
      has_unknown = true
      status = "samples_unobserved"
      for item in evidence_model(dataset.at, reason="omitted") {
        evidence.push(item)
      }
    }
    Some(samples_fact) => {
      append_fact_evidence(evidence, samples_fact)
      match samples_fact.value() {
        None => {
          has_unknown = true
          status = "samples_unobserved"
        }
        Some(payload) =>
          if payload.profile != telora_v1_profile {
            has_unknown = true
            status = "unsupported_samples"
          } else if payload.raw is Array(items) {
            let matched = []
            for item in items {
              if item is Object(obj) &&
                obj.get("field") is Some(String(f)) &&
                f == field_name {
                matched.push(obj)
              }
            }
            if matched.is_empty() {
              status = "sample_absent"
              issues.push("sample_absent")
            } else if matched.length() > 1 {
              status = "ambiguous_sample"
              issues.push("ambiguous_sample")
            } else {
              let entry = matched[0]
              match entry.get("definition") {
                Some(Object(def_obj)) =>
                  match
                    (
                      def_obj.get("primary"),
                      def_obj.get("summaries").bind(extract_json_string_array),
                    ) {
                    (Some(String(p)), Some(sums)) => {
                      observed_primary = Json::string(p)
                      let sorted_sums = sort_unique_strings(sums)
                      observed_summaries = Json::array(
                        sorted_sums.iter().map(Json::string).collect(),
                      )
                      if spec.required_primary is Some(req_p) && p != req_p {
                        issues.push("primary_mismatch")
                      }
                      missing_summaries = spec.required_summaries.items
                        .iter()
                        .filter(s => !sums.contains(s))
                        .collect()
                      if !missing_summaries.is_empty() {
                        issues.push("missing_summaries")
                      }
                    }
                    _ => {
                      has_unknown = true
                      status = "unsupported_samples"
                    }
                  }
                _ => {
                  has_unknown = true
                  status = "unsupported_samples"
                }
              }
            }
          } else {
            has_unknown = true
            status = "unsupported_samples"
          }
      }
    }
  }

  if requires_latest {
    append_fact_evidence(evidence, dataset.clock)
    match dataset.clock.value() {
      None => has_unknown = true
      Some(None) => issues.push("clock_absent")
      Some(Some(cp)) =>
        if cp.profile == telora_v1_profile &&
          cp.raw is String(clk) &&
          !clk.is_empty() {
          match local_field_ref(subject, clk) {
            None => issues.push("clock_field_absent")
            Some(clk_ref) =>
              match index.field(clk_ref) {
                Absent(cov) => {
                  append_coverage_evidence(evidence, cov)
                  issues.push("clock_field_absent")
                }
                Unobserved(cov) => {
                  append_coverage_evidence(evidence, cov)
                  has_unknown = true
                }
                Found(cf, ..) =>
                  match cf.time {
                    None => {
                      has_unknown = true
                      for item in evidence_model(cf.at, reason="omitted") {
                        evidence.push(item)
                      }
                    }
                    Some(time_fact) => {
                      append_fact_evidence(evidence, time_fact)
                      match time_fact.value() {
                        None => has_unknown = true
                        Some(None) => issues.push("clock_time_absent")
                        Some(Some(tp)) =>
                          if tp.profile == telora_v1_profile &&
                            tp.raw is Object(tmap) &&
                            tmap.get("semantics") is Some(String(sem)) {
                            if sem != "Utc" {
                              issues.push("non_utc_clock")
                            }
                          } else {
                            has_unknown = true
                          }
                      }
                    }
                  }
              }
          }
        } else {
          has_unknown = true
        }
    }

    append_fact_evidence(evidence, dataset.grain)
    match dataset.grain.value() {
      None => has_unknown = true
      Some(grain_refs) => {
        if grain_refs.is_empty() {
          issues.push("empty_grain")
        }
        for g_ref in grain_refs {
          match index.field(g_ref) {
            Absent(cov) => {
              append_coverage_evidence(evidence, cov)
              issues.push("grain_field_absent")
            }
            Unobserved(cov) => {
              append_coverage_evidence(evidence, cov)
              has_unknown = true
            }
            Found(gf, ..) => {
              append_fact_evidence(evidence, gf.nullable)
              match gf.nullable.value() {
                Some(false) => ()
                Some(true) => issues.push("nullable_grain_field")
                None => has_unknown = true
              }
            }
          }
        }
      }
    }
  }

  let sorted_issues = sort_unique_strings(issues)
  let verdict = if !sorted_issues.is_empty() {
    Fail
  } else if has_unknown {
    Unknown
  } else {
    Pass
  }
  let coverage : @model.Coverage = if has_unknown { Partial } else { Complete }
  make_finding(
    rule,
    Some(subject),
    verdict,
    expected,
    {
      "status": status,
      "primary": observed_primary,
      "summaries": observed_summaries,
      "missing_summaries": Json::array(
        missing_summaries.iter().map(Json::string).collect(),
      ),
      "issues": Json::array(sorted_issues.iter().map(Json::string).collect()),
    },
    coverage,
    evidence,
  )
}
