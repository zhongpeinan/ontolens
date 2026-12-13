///|
priv struct QsKeyBranch {
  fields : Set[@model.FieldRef]
  eqs : Array[(@model.FieldRef, @model.FieldRef)]
  has_opaque : Bool
}

///|
priv struct QsBranchExtraction {
  branches : Array[QsKeyBranch]
  overflow : Bool
}

///|
fn qs_extract_key_branches(
  key : @model.MatchKey,
  max_branches~ : Int32 = 64,
) -> QsBranchExtraction {
  match key {
    Eq(from~, to~) => {
      let s : Set[@model.FieldRef] = Set([])
      s.insert(from)
      s.insert(to)
      {
        branches: [{ fields: s, eqs: [(from, to)], has_opaque: false, }],
        overflow: false,
      }
    }
    Opaque(_) =>
      {
        branches: [{ fields: Set([]), eqs: [], has_opaque: true, }],
        overflow: false,
      }
    Or(inputs) => {
      let out : Array[QsKeyBranch] = []
      for child in inputs {
        let res = qs_extract_key_branches(child, max_branches~)
        if res.overflow || out.length() + res.branches.length() > max_branches {
          return { branches: [], overflow: true, }
        }
        for b in res.branches {
          out.push(b)
        }
      }
      { branches: out, overflow: false, }
    }
    Prefer(primary~, fallback~) => {
      let left = qs_extract_key_branches(primary, max_branches~)
      if left.overflow {
        return { branches: [], overflow: true, }
      }
      let right = qs_extract_key_branches(fallback, max_branches~)
      if right.overflow ||
        left.branches.length() + right.branches.length() > max_branches {
        return { branches: [], overflow: true, }
      }
      let out = left.branches.copy()
      for b in right.branches {
        out.push(b)
      }
      { branches: out, overflow: false, }
    }
    And(inputs) => {
      let mut acc : Array[QsKeyBranch] = [
        { fields: Set([]), eqs: [], has_opaque: false, },
      ]
      for child in inputs {
        let res = qs_extract_key_branches(child, max_branches~)
        if res.overflow {
          return { branches: [], overflow: true, }
        }
        let next : Array[QsKeyBranch] = []
        for a in acc {
          for b in res.branches {
            if next.length() >= max_branches {
              return { branches: [], overflow: true, }
            }
            let merged : Set[@model.FieldRef] = Set([])
            for f in a.fields {
              merged.insert(f)
            }
            for f in b.fields {
              merged.insert(f)
            }
            let merged_eqs = a.eqs.copy()
            for eq in b.eqs {
              merged_eqs.push(eq)
            }
            next.push({
              fields: merged,
              eqs: merged_eqs,
              has_opaque: a.has_opaque || b.has_opaque,
            })
          }
        }
        acc = next
      }
      { branches: acc, overflow: false, }
    }
  }
}

///|
fn qs_scope_summary(
  dataset : @model.Dataset,
  evidence : Array[Evidence],
) -> Json {
  append_fact_evidence(evidence, dataset.scope)
  match dataset.scope.value() {
    Some(Some(payload)) =>
      { "profile": payload.profile, "raw": payload.raw.to_json() }
    Some(None) => Json::string("unscoped")
    None => Json::string("unobserved")
  }
}

///|
fn qs_group_by_observed(
  valid : Bool,
  status : String,
  scope : Json,
  subject : @model.DatasetRef,
  property_role : String,
  dim_id : String?,
  source_field : String?,
  value_type : String?,
  issues : Array[String],
) -> Json {
  {
    "evidence_kind": "static",
    "valid": Json::boolean(valid),
    "status": Json::string(status),
    "scope": scope,
    "instantiated_query": {
      "template": "group_by_property",
      "dataset": subject.dataset_id,
      "dimension": dim_id.map_or(Json::null(), Json::string),
      "source_field": source_field.map_or(Json::null(), Json::string),
    },
    "normalized_schema": {
      "kind": "grouped_aggregation",
      "group_key": property_role,
      "value_type": value_type.map_or(Json::null(), Json::string),
      "metric": "count",
    },
    "issues": Json::array(issues.iter().map(Json::string).collect()),
  }
}

///|
fn qs_eval_group_by_property(
  index : @index.SemanticIndex,
  rule : Rule,
  subject : @model.DatasetRef,
  binding : Binding?,
  property_role : String,
  expected_output_type : String?,
  required_operators : @model.TokenSet?,
) -> Finding {
  let expected : Json = {
    "template": "group_by_property",
    "property_role": property_role,
    "expected_output_type": expected_output_type.map_or(
      Json::null(),
      Json::string,
    ),
    "required_operators": match required_operators {
      Some(ops) => token_json(ops)
      None => Json::null()
    },
    "require_groupable": true,
    "normalized_schema": {
      "kind": "grouped_aggregation",
      "group_key": property_role,
      "value_type": expected_output_type.map_or(Json::null(), Json::string),
      "metric": "count",
    },
  }
  guard find_property_binding(binding, property_role) is Some(prop) else {
    return dimension_unbound(rule, subject, expected, binding, "properties")
  }
  let evidence : Array[Evidence] = []
  let dataset = match index.dataset(subject) {
    Found(ds, ..) => ds
    Absent(cov) => {
      append_coverage_evidence(evidence, cov)
      return make_finding(
        rule,
        Some(subject),
        Fail,
        expected,
        qs_group_by_observed(
          false,
          "dataset_absent",
          Json::null(),
          subject,
          property_role,
          prop.dimension,
          prop.field,
          expected_output_type,
          ["dataset_absent"],
        ),
        cov.coverage,
        evidence,
      )
    }
    Unobserved(cov) => {
      append_coverage_evidence(evidence, cov)
      return make_finding(
        rule,
        Some(subject),
        Unknown,
        expected,
        qs_group_by_observed(
          false,
          "dataset_unobserved",
          Json::null(),
          subject,
          property_role,
          prop.dimension,
          prop.field,
          expected_output_type,
          [],
        ),
        cov.coverage,
        evidence,
      )
    }
  }
  let scope_summary = qs_scope_summary(dataset, evidence)
  guard prop.dimension is Some(dim_id) else {
    evidence.push(
      evidence_contract(
        binding.map_or(rule.at, b => b.at),
        reason="missing_dimension",
      ),
    )
    return make_finding(
      rule,
      Some(subject),
      Fail,
      expected,
      qs_group_by_observed(
        false,
        "missing_dimension",
        scope_summary,
        subject,
        property_role,
        None,
        prop.field,
        expected_output_type,
        ["missing_dimension"],
      ),
      Complete,
      evidence,
    )
  }
  let dim = match symmetry_dimension_ref(subject, dim_id) {
    None => {
      evidence.push(
        evidence_contract(
          binding.map_or(rule.at, b => b.at),
          reason="dimension_absent",
        ),
      )
      return make_finding(
        rule,
        Some(subject),
        Fail,
        expected,
        qs_group_by_observed(
          false,
          "dimension_absent",
          scope_summary,
          subject,
          property_role,
          Some(dim_id),
          prop.field,
          expected_output_type,
          ["dimension_absent"],
        ),
        Complete,
        evidence,
      )
    }
    Some(dim_ref) =>
      match index.dimension(dim_ref) {
        Found(d, ..) => d
        Absent(cov) => {
          append_coverage_evidence(evidence, cov)
          return make_finding(
            rule,
            Some(subject),
            Fail,
            expected,
            qs_group_by_observed(
              false,
              "dimension_absent",
              scope_summary,
              subject,
              property_role,
              Some(dim_id),
              prop.field,
              expected_output_type,
              ["dimension_absent"],
            ),
            cov.coverage,
            evidence,
          )
        }
        Unobserved(cov) => {
          append_coverage_evidence(evidence, cov)
          return make_finding(
            rule,
            Some(subject),
            Unknown,
            expected,
            qs_group_by_observed(
              false,
              "dimension_unobserved",
              scope_summary,
              subject,
              property_role,
              Some(dim_id),
              prop.field,
              expected_output_type,
              [],
            ),
            cov.coverage,
            evidence,
          )
        }
      }
  }
  let issues : Array[String] = []
  let mut has_unknown = false
  append_fact_evidence(evidence, dim.groupable)
  match dim.groupable.value() {
    None => has_unknown = true
    Some(false) => issues.push("not_groupable")
    Some(true) => ()
  }
  append_fact_evidence(evidence, dim.output_type)
  let mut observed_output_type : String? = None
  let mut type_mismatch = false
  match dim.output_type.value() {
    None => has_unknown = true
    Some(ot) => {
      let ot_label = type_descriptor_label(ot)
      observed_output_type = Some(ot_label)
      if expected_output_type is Some(exp_ot) &&
        ot_label != exp_ot &&
        prop.conversion is None {
        issues.push("output_type_mismatch")
        type_mismatch = true
      }
    }
  }
  if required_operators is Some(req_ops) {
    append_fact_evidence(evidence, dim.operators)
    match dim.operators.value() {
      None => has_unknown = true
      Some(actual_ops) => {
        let missing : Array[String] = []
        for op in req_ops.items {
          if !actual_ops.contains(op) {
            missing.push(op)
          }
        }
        if !missing.is_empty() {
          issues.push("missing_operators")
        }
      }
    }
  }
  append_fact_evidence(evidence, dim.source_field)
  let source_field : String? = match dim.source_field.value() {
    Some(Some(sf)) => Some(sf.local_id)
    _ => prop.field
  }
  let value_type : String? = match
    (expected_output_type, observed_output_type, prop.conversion) {
    (Some(exp_ot), Some(_), Some(_)) => Some(exp_ot)
    (Some(exp_ot), Some(_), None) if !type_mismatch => Some(exp_ot)
    (_, Some(act_ot), _) => Some(act_ot)
    (Some(exp_ot), None, _) => Some(exp_ot)
    (None, None, _) => None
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
    qs_group_by_observed(
      verdict is Pass,
      "checked",
      scope_summary,
      subject,
      property_role,
      Some(dim_id),
      source_field,
      value_type,
      sorted_issues,
    ),
    coverage,
    evidence,
  )
}

///|
fn qs_validate_relation_key(
  rel : @model.Relation,
  hub : @model.DatasetRef,
  subject : @model.DatasetRef,
  expected_hub_field : String?,
  expected_sub_field : String?,
  edge_tag : String,
  evidence : Array[Evidence],
  issues : Array[String],
) -> Bool {
  let mut has_unknown = false
  append_fact_evidence(evidence, rel.from)
  append_fact_evidence(evidence, rel.to)
  append_fact_evidence(evidence, rel.key)
  match (rel.from.value(), rel.to.value()) {
    (Some(from_ds), Some(to_ds)) =>
      if !((from_ds == hub && to_ds == subject) ||
        (from_ds == subject && to_ds == hub)) {
        issues.push(edge_tag + "_endpoint_mismatch")
      }
    _ => has_unknown = true
  }
  match rel.key.value() {
    None => has_unknown = true
    Some(key) =>
      if key.contains_opaque() {
        has_unknown = true
        for item in evidence_model(rel.key.at(), reason="opaque_key") {
          evidence.push(item)
        }
      } else {
        let extraction = qs_extract_key_branches(key)
        if extraction.overflow || extraction.branches.is_empty() {
          has_unknown = true
        } else {
          let hub_field_ref = expected_hub_field.bind(hf => {
            symmetry_field_ref(hub, hf)
          })
          let sub_field_ref = expected_sub_field.bind(sf => {
            symmetry_field_ref(subject, sf)
          })
          for branch in extraction.branches {
            if branch.has_opaque {
              has_unknown = true
            } else {
              if branch.eqs.is_empty() {
                issues.push(edge_tag + "_key_mismatch")
              } else {
                for eq in branch.eqs {
                  let (f1, f2) = eq
                  let connects = (f1.owner() == hub && f2.owner() == subject) ||
                    (f1.owner() == subject && f2.owner() == hub)
                  if !connects {
                    issues.push(edge_tag + "_key_mismatch")
                  }
                }
              }
              if hub_field_ref is Some(hf_ref) &&
                !branch.fields.contains(hf_ref) {
                issues.push(edge_tag + "_field_mismatch")
              }
              if sub_field_ref is Some(sf_ref) &&
                !branch.fields.contains(sf_ref) {
                issues.push(edge_tag + "_identity_field_mismatch")
              }
            }
          }
        }
      }
  }
  has_unknown
}

///|
fn qs_resolve_endpoint_edge(
  index : @index.SemanticIndex,
  rel_cov : @model.Coverage,
  hub : @model.DatasetRef,
  subject : @model.DatasetRef,
  explicit_rel : String?,
  target_role : String,
  expected_hub_field : String?,
  expected_sub_field : String?,
  edge_tag : String,
  missing_issue : String,
  evidence : Array[Evidence],
  issues : Array[String],
) -> Bool {
  let mut has_unknown = false
  match explicit_rel {
    Some(rel_id) =>
      match symmetry_relation_ref(rel_id) {
        None => issues.push(missing_issue)
        Some(rel_ref) =>
          match index.relation(rel_ref) {
            Absent(cov) => {
              append_coverage_evidence(evidence, cov)
              issues.push(missing_issue)
            }
            Unobserved(cov) => {
              append_coverage_evidence(evidence, cov)
              if rel_cov is Complete {
                issues.push(missing_issue)
              } else {
                has_unknown = true
              }
            }
            Found(rel, ..) =>
              if qs_validate_relation_key(
                  rel, hub, subject, expected_hub_field, expected_sub_field, edge_tag,
                  evidence, issues,
                ) {
                has_unknown = true
              }
          }
      }
    None => {
      let relations = index.relations()
      let matched : Array[@model.Relation] = []
      let mut saw_ambiguous_candidate = false
      for rel in relations.items {
        let from = rel.from.value()
        let to = rel.to.value()
        let outgoing = az_possible_owner(from, hub) &&
          az_possible_owner(to, subject)
        let incoming = az_possible_owner(from, subject) &&
          az_possible_owner(to, hub)
        if !outgoing && !incoming {
          continue
        }
        let mut is_match = false
        if outgoing {
          match rel.from_role.value() {
            Some(Some(r)) if r == target_role =>
              if from is Some(_) && to is Some(_) {
                append_fact_evidence(evidence, rel.from_role)
                is_match = true
              } else {
                saw_ambiguous_candidate = true
                append_fact_evidence(evidence, rel.from)
                append_fact_evidence(evidence, rel.to)
                append_fact_evidence(evidence, rel.from_role)
              }
            None => {
              saw_ambiguous_candidate = true
              append_fact_evidence(evidence, rel.from)
              append_fact_evidence(evidence, rel.to)
              append_fact_evidence(evidence, rel.from_role)
            }
            _ => ()
          }
        }
        if incoming && !is_match {
          match rel.to_role.value() {
            Some(Some(r)) if r == target_role =>
              if from is Some(_) && to is Some(_) {
                append_fact_evidence(evidence, rel.to_role)
                is_match = true
              } else {
                saw_ambiguous_candidate = true
                append_fact_evidence(evidence, rel.from)
                append_fact_evidence(evidence, rel.to)
                append_fact_evidence(evidence, rel.to_role)
              }
            None => {
              saw_ambiguous_candidate = true
              append_fact_evidence(evidence, rel.from)
              append_fact_evidence(evidence, rel.to)
              append_fact_evidence(evidence, rel.to_role)
            }
            _ => ()
          }
        }
        if is_match {
          matched.push(rel)
        }
      }
      if matched.is_empty() {
        if saw_ambiguous_candidate || rel_cov != @model.Coverage::Complete {
          has_unknown = true
        } else {
          issues.push(missing_issue)
        }
      } else {
        for rel in matched {
          if qs_validate_relation_key(
              rel, hub, subject, expected_hub_field, expected_sub_field, edge_tag,
              evidence, issues,
            ) {
            has_unknown = true
          }
        }
      }
    }
  }
  has_unknown
}

///|
fn qs_eval_incident_links(
  index : @index.SemanticIndex,
  rule : Rule,
  subject : @model.DatasetRef,
  binding : Binding?,
  hub : @model.DatasetRef,
  scope : AzScope,
  require_attached : Bool,
  expected_direction : @model.LinkDirection?,
) -> Finding {
  let scope_str = match scope {
    ModelScope => "model"
    PublishedScope => "published"
  }
  let normalized_schema : Json = {
    "kind": "incident_links",
    "hub": hub.dataset_id,
    "participant_role": "device",
    "endpoints": ["a", "z"],
    "attached_supported": Json::boolean(require_attached),
  }
  let expected : Json = {
    "template": "incident_links",
    "hub": hub.dataset_id,
    "scope": scope_str,
    "require_attached": Json::boolean(require_attached),
    "expected_direction": expected_direction.map_or(Json::null(), fn(d) {
      Json::string(link_direction_tag(d))
    }),
    "normalized_schema": normalized_schema,
  }
  guard binding.bind(b => b.endpoints) is Some(ep) else {
    return dimension_unbound(rule, subject, expected, binding, "endpoints")
  }
  let evidence : Array[Evidence] = []
  let issues : Array[String] = []
  let mut has_unknown = false

  let ep_hub = ep.hub.unwrap_or(hub)
  if ep_hub != hub {
    issues.push("hub_mismatch")
    evidence.push(
      evidence_contract(
        binding.map_or(rule.at, b => b.at),
        reason="hub_mismatch",
      ),
    )
  }

  match index.dataset(subject) {
    Absent(cov) => {
      append_coverage_evidence(evidence, cov)
      issues.push("dataset_absent")
    }
    Unobserved(cov) => {
      append_coverage_evidence(evidence, cov)
      has_unknown = true
    }
    Found(ds, ..) => append_fact_evidence(evidence, ds.scope)
  }

  match index.dataset(hub) {
    Absent(cov) => {
      append_coverage_evidence(evidence, cov)
      issues.push("hub_absent")
    }
    Unobserved(cov) => {
      append_coverage_evidence(evidence, cov)
      has_unknown = true
    }
    Found(hub_ds, ..) => append_fact_evidence(evidence, hub_ds.scope)
  }

  let mut observed_dir : @model.LinkDirection? = None
  if ep.link_id is Some(lid) {
    match symmetry_link_ref(lid) {
      None => issues.push("link_absent")
      Some(link_ref) =>
        match index.link(link_ref) {
          Absent(cov) => {
            append_coverage_evidence(evidence, cov)
            issues.push("link_absent")
          }
          Unobserved(cov) => {
            append_coverage_evidence(evidence, cov)
            has_unknown = true
          }
          Found(lnk, ..) => {
            append_fact_evidence(evidence, lnk.hub)
            append_fact_evidence(evidence, lnk.participant)
            append_fact_evidence(evidence, lnk.direction)
            if (lnk.hub.value() is Some(lh) && lh != hub) ||
              (lnk.participant.value() is Some(lp) && lp != subject) {
              issues.push("link_endpoint_mismatch")
            }
            observed_dir = lnk.direction.value()
            match observed_dir {
              None => has_unknown = true
              Some(Opaque(_)) => {
                has_unknown = true
                for
                  item in evidence_model(
                    lnk.direction.at(),
                    reason="opaque_direction",
                  ) {
                  evidence.push(item)
                }
              }
              Some(dir) =>
                if expected_direction is Some(exp_dir) && dir != exp_dir {
                  issues.push("direction_mismatch")
                }
            }
          }
        }
    }
  }

  let identity_field = binding.bind(b => b.identity).map(id => id.field)
  if require_attached && ep.attached_relation is Some(att_rel_id) {
    let check = att_check_equivalence(
      index,
      {
        hub,
        scope,
        forbid_duplicate_branches: true,
        require_reversible_for_flip: true,
      },
      subject,
      ep,
      att_rel_id,
      observed_dir,
      evidence,
      issues,
    )
    if check.has_unknown {
      has_unknown = true
    }
    for
      side in [
        (check.a_edges, ep.a_field, "a"),
        (check.z_edges, ep.z_field, "z"),
      ] {
      let (edges, hub_field, tag) = side
      for edge in edges {
        if qs_validate_relation_key(
            edge.0,
            hub,
            subject,
            hub_field,
            identity_field,
            tag,
            evidence,
            issues,
          ) {
          has_unknown = true
        }
      }
    }
    if check.attached is Some(attached) &&
      qs_validate_relation_key(
        attached,
        hub,
        subject,
        None,
        None,
        "attached",
        evidence,
        issues,
      ) {
      has_unknown = true
    }
  } else {
    let rel_cov = relation_inventory_coverage(index, scope)
    append_coverage_evidence(evidence, index.relations().evidence)

    if qs_resolve_endpoint_edge(
        index,
        rel_cov,
        hub,
        subject,
        ep.a_relation,
        ep.a_role,
        ep.a_field,
        identity_field,
        "a",
        "missing_a_edge",
        evidence,
        issues,
      ) {
      has_unknown = true
    }

    if qs_resolve_endpoint_edge(
        index,
        rel_cov,
        hub,
        subject,
        ep.z_relation,
        ep.z_role,
        ep.z_field,
        identity_field,
        "z",
        "missing_z_edge",
        evidence,
        issues,
      ) {
      has_unknown = true
    }

    if require_attached {
      issues.push("missing_attached_binding")
      evidence.push(
        evidence_contract(
          binding.map_or(rule.at, b => b.at),
          reason="missing_attached_binding",
        ),
      )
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
      "evidence_kind": "static",
      "valid": Json::boolean(verdict is Pass),
      "status": "checked",
      "scope": Json::string(scope_str),
      "instantiated_query": {
        "template": "incident_links",
        "hub": hub.dataset_id,
        "dataset": subject.dataset_id,
        "a_role": ep.a_role,
        "z_role": ep.z_role,
        "attached_relation": ep.attached_relation.map_or(
          Json::null(),
          Json::string,
        ),
      },
      "normalized_schema": normalized_schema,
      "issues": Json::array(sorted_issues.iter().map(Json::string).collect()),
    },
    coverage,
    evidence,
  )
}

///|
fn eval_query_substitution(
  index : @index.SemanticIndex,
  rule : Rule,
  subject : @model.DatasetRef,
  binding : Binding?,
) -> Finding {
  guard rule.kind is QuerySubstitution(spec) else {
    abort("expected query_substitution rule")
  }
  match spec.template {
    GroupByProperty(property_role~, expected_output_type~, required_operators~) =>
      qs_eval_group_by_property(
        index, rule, subject, binding, property_role, expected_output_type, required_operators,
      )
    IncidentLinks(hub~, scope~, require_attached~, expected_direction~) =>
      qs_eval_incident_links(
        index, rule, subject, binding, hub, scope, require_attached, expected_direction,
      )
  }
}
