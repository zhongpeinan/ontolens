///|
fn eval_device_property(
  index : @index.SemanticIndex,
  rule : Rule,
  subject : @model.DatasetRef,
  binding : Binding?,
) -> Finding {
  guard rule.kind is DeviceProperty(spec) else {
    abort("expected device_property rule")
  }
  let prop_binding_opt = find_property_binding(binding, spec.property_role)
  let is_extension = match binding {
    Some(b) =>
      match b.extensions {
        Some(ext) => ext.contains(spec.property_role)
        None => false
      }
    None => false
  }
  let expected : Json = {
    "property_role": spec.property_role,
    "expected_type": spec.expected_type.map_or(Json::null(), Json::string),
    "expected_output_type": spec.expected_output_type.map_or(
      Json::null(),
      Json::string,
    ),
    "expected_unit": spec.expected_unit.map_or(Json::null(), Json::string),
    "check_unit": spec.check_unit,
    "allow_conversion": spec.allow_conversion,
    "require_groupable": spec.require_groupable,
    "require_filterable": spec.require_filterable,
    "require_projectable": spec.require_projectable,
    "required_operators": match spec.required_operators {
      Some(ops) => token_json(ops)
      None => Json::null()
    },
    "canonical_field": spec.canonical_field.map_or(Json::null(), Json::string),
    "canonical_dimension": spec.canonical_dimension.map_or(
      Json::null(),
      Json::string,
    ),
    "enforce_canonical_name": spec.enforce_canonical_name,
    "bound_field": prop_binding_opt
    .bind(p => p.field)
    .map_or(Json::null(), Json::string),
    "bound_dimension": prop_binding_opt
    .bind(p => p.dimension)
    .map_or(Json::null(), Json::string),
    "conversion": prop_binding_opt
    .bind(p => p.conversion)
    .map_or(Json::null(), Json::string),
  }
  guard prop_binding_opt is Some(prop) && !is_extension else {
    return dimension_unbound(rule, subject, expected, binding, "properties")
  }
  match index.dataset(subject) {
    Found(_, ..) => ()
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
  let mut field_ref_opt : @model.FieldRef? = None
  let mut field_rec_opt : @model.Field? = None
  let mut field_logical_type : String? = None
  let mut observed_physical_column : Json = Json::null()
  let mut observed_logical_type : Json = Json::null()
  let mut observed_unit : Json = Json::null()
  let mut dim_rec_opt : @model.Dimension? = None
  let mut dim_output_type : String? = None
  let mut observed_output_type : Json = Json::null()
  let mut observed_groupable : Json = Json::null()
  let mut observed_filterable : Json = Json::null()
  let mut observed_projectable : Json = Json::null()
  let mut observed_operators : Json = Json::null()
  let mut missing_operators : Array[String] = []
  let mut extra_operators : Array[String] = []

  if prop.field is None && prop.dimension is None {
    issues.push("missing_property_target")
  }

  if prop.field is Some(f_name) {
    match symmetry_field_ref(subject, f_name) {
      None => issues.push("property_field_absent")
      Some(f_ref) => {
        field_ref_opt = Some(f_ref)
        match index.field(f_ref) {
          Absent(cov) => {
            append_coverage_evidence(evidence, cov)
            issues.push("property_field_absent")
          }
          Unobserved(cov) => {
            append_coverage_evidence(evidence, cov)
            has_unknown = true
          }
          Found(f, ..) => {
            field_rec_opt = Some(f)
            append_fact_evidence(evidence, f.physical_column)
            observed_physical_column = match f.physical_column.value() {
              Some(Some(col)) => Json::string(col)
              _ => Json::null()
            }
            append_fact_evidence(evidence, f.logical_type)
            match f.logical_type.value() {
              Some(desc) => {
                let lbl = type_descriptor_label(desc)
                field_logical_type = Some(lbl)
                observed_logical_type = Json::string(lbl)
              }
              None => ()
            }
            append_fact_evidence(evidence, f.unit)
            observed_unit = match f.unit.value() {
              Some(Some(u)) => Json::string(u)
              _ => Json::null()
            }
          }
        }
      }
    }
  }

  if prop.dimension is Some(d_name) {
    match symmetry_dimension_ref(subject, d_name) {
      None => issues.push("property_dimension_absent")
      Some(d_ref) =>
        match index.dimension(d_ref) {
          Absent(cov) => {
            append_coverage_evidence(evidence, cov)
            issues.push("property_dimension_absent")
          }
          Unobserved(cov) => {
            append_coverage_evidence(evidence, cov)
            has_unknown = true
          }
          Found(dim, ..) => {
            dim_rec_opt = Some(dim)
            if field_ref_opt is Some(expected_sf) {
              append_fact_evidence(evidence, dim.source_field)
              match dim.source_field.value() {
                None => has_unknown = true
                Some(None) => issues.push("dimension_source_mismatch")
                Some(Some(actual_sf)) =>
                  if actual_sf != expected_sf {
                    issues.push("dimension_source_mismatch")
                  }
              }
            }
            append_fact_evidence(evidence, dim.output_type)
            match dim.output_type.value() {
              Some(desc) => {
                let lbl = type_descriptor_label(desc)
                dim_output_type = Some(lbl)
                observed_output_type = Json::string(lbl)
              }
              None => ()
            }
            observed_groupable = match dim.groupable.value() {
              Some(b) => Json::boolean(b)
              None => Json::null()
            }
            observed_filterable = match dim.filterable.value() {
              Some(b) => Json::boolean(b)
              None => Json::null()
            }
            observed_projectable = match dim.projectable.value() {
              Some(b) => Json::boolean(b)
              None => Json::null()
            }
            observed_operators = match dim.operators.value() {
              Some(ops) => token_json(ops)
              None => Json::null()
            }
          }
        }
    }
  }

  let has_conversion = spec.allow_conversion && prop.conversion is Some(_)
  let expected_dim_type = match spec.expected_output_type {
    Some(t) => Some(t)
    None => spec.expected_type
  }
  if expected_dim_type is Some(exp_out_type) &&
    prop.dimension is Some(_) &&
    dim_rec_opt is Some(_) {
    match dim_output_type {
      None => has_unknown = true
      Some(out_type) =>
        if out_type != exp_out_type && !has_conversion {
          issues.push("type_mismatch")
        }
    }
  }
  if spec.expected_type is Some(exp_type) &&
    prop.field is Some(_) &&
    field_rec_opt is Some(_) {
    match field_logical_type {
      None => has_unknown = true
      Some(log_type) =>
        if log_type != exp_type && !has_conversion {
          issues.push("type_mismatch")
        }
    }
  }

  if spec.check_unit &&
    spec.expected_unit is Some(exp_unit) &&
    prop.field is Some(_) &&
    field_rec_opt is Some(f) {
    match f.unit.value() {
      None => has_unknown = true
      Some(None) => if !has_conversion { issues.push("unit_absent") }
      Some(Some(actual_unit)) =>
        if actual_unit != exp_unit && !has_conversion {
          issues.push("unit_mismatch")
        }
    }
  }

  if spec.require_groupable {
    if prop.dimension is None {
      issues.push("missing_dimension")
    } else if dim_rec_opt is Some(dim) {
      append_fact_evidence(evidence, dim.groupable)
      match dim.groupable.value() {
        None => has_unknown = true
        Some(false) => issues.push("not_groupable")
        Some(true) => ()
      }
    }
  }

  if spec.require_filterable {
    if prop.dimension is None {
      issues.push("missing_dimension")
    } else if dim_rec_opt is Some(dim) {
      append_fact_evidence(evidence, dim.filterable)
      match dim.filterable.value() {
        None => has_unknown = true
        Some(false) => issues.push("not_filterable")
        Some(true) => ()
      }
    }
  }

  if spec.require_projectable {
    if prop.dimension is None {
      issues.push("missing_dimension")
    } else if dim_rec_opt is Some(dim) {
      append_fact_evidence(evidence, dim.projectable)
      match dim.projectable.value() {
        None => has_unknown = true
        Some(false) => issues.push("not_projectable")
        Some(true) => ()
      }
    }
  }

  if spec.required_operators is Some(req_ops) {
    if prop.dimension is None {
      issues.push("missing_dimension")
    } else if dim_rec_opt is Some(dim) {
      append_fact_evidence(evidence, dim.operators)
      match dim.operators.value() {
        None => has_unknown = true
        Some(actual_ops) => {
          missing_operators = sort_unique_strings(
            req_ops.items
            .iter()
            .filter(op => !actual_ops.contains(op))
            .collect(),
          )
          extra_operators = sort_unique_strings(
            actual_ops.items
            .iter()
            .filter(op => !req_ops.contains(op))
            .collect(),
          )
          if !missing_operators.is_empty() {
            issues.push("missing_operators")
          }
        }
      }
    }
  }

  if spec.canonical_field is Some(cf) && prop.field is Some(f) && f != cf {
    advisories.push("noncanonical_field_name")
  }
  if spec.canonical_dimension is Some(cd) &&
    prop.dimension is Some(d) &&
    d != cd {
    advisories.push("noncanonical_dimension_name")
  }
  if spec.enforce_canonical_name && !advisories.is_empty() {
    issues.push("noncanonical_name")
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
      "local_field": prop.field.map_or(Json::null(), Json::string),
      "physical_column": observed_physical_column,
      "dimension": prop.dimension.map_or(Json::null(), Json::string),
      "conversion": prop.conversion.map_or(Json::null(), Json::string),
      "logical_type": observed_logical_type,
      "output_type": observed_output_type,
      "unit": observed_unit,
      "groupable": observed_groupable,
      "filterable": observed_filterable,
      "projectable": observed_projectable,
      "operators": observed_operators,
      "missing_operators": Json::array(
        missing_operators.iter().map(Json::string).collect(),
      ),
      "extra_operators": Json::array(
        extra_operators.iter().map(Json::string).collect(),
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
