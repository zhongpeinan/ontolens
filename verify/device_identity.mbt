///|
fn eval_device_identity(
  index : @index.SemanticIndex,
  rule : Rule,
  subject : @model.DatasetRef,
  binding : Binding?,
) -> Finding {
  guard rule.kind is DeviceIdentity(spec) else {
    abort("expected device_identity rule")
  }
  let id_binding_opt = binding.bind(b => b.identity)
  let expected : Json = {
    "canonical_field": spec.canonical_field.map_or(Json::null(), Json::string),
    "canonical_column": spec.canonical_column.map_or(Json::null(), Json::string),
    "canonical_filter_dimension": spec.canonical_filter_dimension.map_or(
      Json::null(),
      Json::string,
    ),
    "expected_key_arity": Json::number(spec.expected_key_arity.to_double()),
    "require_non_null": spec.require_non_null,
    "require_subject_anchor": spec.require_subject_anchor,
    "require_filter_dimension": spec.require_filter_dimension,
    "enforce_canonical_name": spec.enforce_canonical_name,
    "local_field": id_binding_opt.map_or(Json::null(), b => {
      Json::string(b.field)
    }),
    "subject_entity": id_binding_opt
    .bind(b => b.subject_entity)
    .map_or(Json::null(), Json::string),
    "reference_type": id_binding_opt
    .bind(b => b.reference_type)
    .map_or(Json::null(), Json::string),
    "filter_dimension": id_binding_opt
    .bind(b => b.filter_dimension)
    .map_or(Json::null(), Json::string),
  }
  guard id_binding_opt is Some(id_binding) else {
    return dimension_unbound(rule, subject, expected, binding, "identity")
  }
  let dataset = match index.dataset(subject) {
    Found(ds, ..) => ds
    Absent(coverage) =>
      return dimension_missing(rule, subject, expected, coverage, true)
    Unobserved(coverage) =>
      return dimension_missing(rule, subject, expected, coverage, false)
  }

  let evidence : Array[Evidence] = []
  if binding is Some(b) {
    evidence.push(evidence_contract(b.at))
  }
  let issues : Array[String] = []
  let advisories : Array[String] = []
  let mut has_unknown = false
  let mut observed_physical_column : Json = Json::null()
  let mut observed_logical_type : Json = Json::null()
  let mut observed_nullable : Json = Json::null()
  let mut observed_grain_arity : Json = Json::null()

  let field_ref_opt = symmetry_field_ref(subject, id_binding.field)
  match field_ref_opt {
    None => issues.push("identity_field_absent")
    Some(field_ref) =>
      match index.field(field_ref) {
        Absent(cov) => {
          append_coverage_evidence(evidence, cov)
          issues.push("identity_field_absent")
        }
        Unobserved(cov) => {
          append_coverage_evidence(evidence, cov)
          has_unknown = true
        }
        Found(field, ..) => {
          append_fact_evidence(evidence, field.physical_column)
          match field.physical_column.value() {
            None => if spec.canonical_column is Some(_) { has_unknown = true }
            Some(None) =>
              if spec.canonical_column is Some(_) {
                issues.push("column_absent")
              }
            Some(Some(actual_col)) => {
              observed_physical_column = Json::string(actual_col)
              if spec.canonical_column is Some(col) && actual_col != col {
                issues.push("column_mismatch")
              }
            }
          }

          append_fact_evidence(evidence, field.nullable)
          match field.nullable.value() {
            None => if spec.require_non_null { has_unknown = true }
            Some(is_nullable) => {
              observed_nullable = Json::boolean(is_nullable)
              if spec.require_non_null && is_nullable {
                issues.push("nullable_identity")
              }
            }
          }

          if field.key is Some(key_fact) {
            append_fact_evidence(evidence, key_fact)
            if key_fact.value() is Some(false) {
              issues.push("identity_not_key")
            }
          }

          append_fact_evidence(evidence, field.logical_type)
          match field.logical_type.value() {
            None =>
              if id_binding.reference_type is Some(_) {
                has_unknown = true
              }
            Some(desc) => {
              let label = type_descriptor_label(desc)
              observed_logical_type = Json::string(label)
              if id_binding.reference_type is Some(expected_ref_type) &&
                label != expected_ref_type {
                issues.push("incompatible_reference_type")
              }
            }
          }
        }
      }
  }

  append_fact_evidence(evidence, dataset.grain)
  match dataset.grain.value() {
    None => has_unknown = true
    Some(grain_refs) => {
      observed_grain_arity = Json::number(grain_refs.length().to_double())
      if grain_refs.length() != spec.expected_key_arity {
        issues.push("key_arity_mismatch")
      }
      let in_grain = match field_ref_opt {
        Some(fr) => grain_refs.contains(fr)
        None => false
      }
      if !in_grain {
        issues.push("identity_not_in_grain")
      }
    }
  }

  if spec.require_subject_anchor {
    append_fact_evidence(evidence, dataset.subjects)
    match dataset.subjects.value() {
      None => has_unknown = true
      Some(subjects) => {
        let matches : Array[@model.SubjectBinding] = []
        for s in subjects {
          let matched = match id_binding.subject_entity {
            Some(entity) => s.entity == entity
            None => field_ref_opt is Some(fr) && s.field == Some(fr)
          }
          if matched {
            matches.push(s)
          }
        }
        if matches.is_empty() {
          issues.push("missing_subject_anchor")
        } else if matches.length() > 1 {
          issues.push("ambiguous_subject_anchor")
        } else if field_ref_opt is None || matches[0].field != field_ref_opt {
          issues.push("subject_field_mismatch")
        }
      }
    }
  }

  if spec.require_filter_dimension && id_binding.filter_dimension is None {
    issues.push("missing_filter_dimension_binding")
  }
  if spec.require_filter_dimension &&
    id_binding.filter_dimension is Some(dim_id) {
    match symmetry_dimension_ref(subject, dim_id) {
      None => issues.push("filter_dimension_absent")
      Some(dim_ref) =>
        match index.dimension(dim_ref) {
          Absent(cov) => {
            append_coverage_evidence(evidence, cov)
            issues.push("filter_dimension_absent")
          }
          Unobserved(cov) => {
            append_coverage_evidence(evidence, cov)
            has_unknown = true
          }
          Found(dim, ..) => {
            append_fact_evidence(evidence, dim.source_field)
            match dim.source_field.value() {
              None => has_unknown = true
              Some(None) => issues.push("filter_source_absent")
              Some(Some(sf)) =>
                if field_ref_opt != Some(sf) {
                  issues.push("filter_source_mismatch")
                }
            }
            append_fact_evidence(evidence, dim.filterable)
            match dim.filterable.value() {
              None => has_unknown = true
              Some(false) => issues.push("filter_not_filterable")
              Some(true) => ()
            }
          }
        }
    }
  }

  if spec.canonical_field is Some(cf) && id_binding.field != cf {
    advisories.push("noncanonical_local_name")
  }
  if spec.canonical_filter_dimension is Some(cfd) &&
    id_binding.filter_dimension is Some(fd) &&
    fd != cfd {
    advisories.push("noncanonical_filter_dimension")
  }
  if spec.enforce_canonical_name && !advisories.is_empty() {
    for adv in advisories {
      issues.push(adv)
    }
  }

  let sorted_advisories = sort_unique_strings(advisories)
  let sorted_issues = sort_unique_strings(issues)
  let verdict : Verdict = if !sorted_issues.is_empty() {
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
      "status": "present",
      "local_field": id_binding.field,
      "physical_column": observed_physical_column,
      "logical_type": observed_logical_type,
      "nullable": observed_nullable,
      "grain_arity": observed_grain_arity,
      "filter_dimension": id_binding.filter_dimension.map_or(
        Json::null(),
        Json::string,
      ),
      "advisories": Json::array(
        sorted_advisories.iter().map(Json::string).collect(),
      ),
      "issues": Json::array(sorted_issues.iter().map(Json::string).collect()),
    },
    coverage,
    evidence,
  )
}
