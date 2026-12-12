///|
let telora_v1_profile : String = "telora/ontology-knowledge-javascript-v1"

///|
fn extract_json_string_array(val : @model.JsonValue) -> Array[String]? {
  guard val is Array(items) else { return None }
  let out : Array[String] = []
  for item in items {
    guard item is String(s) else { return None }
    out.push(s)
  }
  Some(out)
}

///|
fn local_field_ref(
  dataset : @model.DatasetRef,
  local_id : String,
) -> @model.FieldRef? {
  if local_id.is_empty() {
    None
  } else {
    Some(@model.FieldRef::new(dataset_id=dataset.dataset_id, local_id~)) catch {
      _ => None
    }
  }
}

///|
fn eval_kpi_identity(
  index : @index.SemanticIndex,
  rule : Rule,
  subject : @model.DatasetRef,
  binding : Binding?,
) -> Finding {
  guard rule.kind is KpiIdentity(spec) else {
    abort("expected kpi_identity rule")
  }
  let res_field = binding.bind(b => b.resource_field)
  let tenant_field = binding.bind(b => b.tenant_field)
  let expected : Json = {
    "resource_field": res_field.map_or(Json::null(), Json::string),
    "tenant_field": tenant_field.map_or(Json::null(), Json::string),
    "forbid_tenant_in_grain": spec.forbid_tenant_in_grain,
  }
  guard res_field is Some(res_local) else {
    return dimension_unbound(rule, subject, expected, binding, "resource_field")
  }
  if spec.forbid_tenant_in_grain && tenant_field is None {
    return dimension_unbound(rule, subject, expected, binding, "tenant_field")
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
  let mut observed_grain : Json = Json::null()
  let mut observed_clock : Json = Json::null()
  let mut observed_gi : Json = Json::null()

  append_fact_evidence(evidence, dataset.grain)
  let grain_refs = dataset.grain.value()
  match grain_refs {
    None => has_unknown = true
    Some(refs) => {
      observed_grain = Json::array(
        refs.iter().map(r => Json::string(r.local_id)).collect(),
      )
      if refs.is_empty() {
        issues.push("empty_grain")
      }
      match local_field_ref(subject, res_local) {
        Some(res_ref) =>
          if !refs.contains(res_ref) {
            issues.push("missing_resource_in_grain")
          }
        None => issues.push("missing_resource_in_grain")
      }
      for g_ref in refs {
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
      if spec.forbid_tenant_in_grain {
        match tenant_field.bind(tf => local_field_ref(subject, tf)) {
          Some(tf_ref) =>
            if refs.contains(tf_ref) {
              issues.push("redundant_tenant_in_grain")
            }
          None => ()
        }
      }
    }
  }

  append_fact_evidence(evidence, dataset.clock)
  let mut clock_name : String? = None
  match dataset.clock.value() {
    None => has_unknown = true
    Some(None) => issues.push("clock_absent")
    Some(Some(clock_payload)) =>
      if clock_payload.profile == telora_v1_profile &&
        clock_payload.raw is String(clk) &&
        !clk.is_empty() {
        clock_name = Some(clk)
        observed_clock = Json::string(clk)
        match (grain_refs, local_field_ref(subject, clk)) {
          (Some(refs), Some(clk_ref)) =>
            if !refs.contains(clk_ref) {
              issues.push("missing_clock_in_grain")
            }
          (Some(_), None) => issues.push("missing_clock_in_grain")
          _ => ()
        }
      } else {
        has_unknown = true
      }
  }

  append_fact_evidence(evidence, dataset.subjects)
  match dataset.subjects.value() {
    None => has_unknown = true
    Some(subjects) => {
      if subjects.is_empty() {
        issues.push("no_subjects")
      }
      match dataset.group_identity {
        None => {
          has_unknown = true
          for item in evidence_model(dataset.at, reason="omitted") {
            evidence.push(item)
          }
        }
        Some(gi_fact) => {
          append_fact_evidence(evidence, gi_fact)
          match gi_fact.value() {
            None => has_unknown = true
            Some(None) => {
              observed_gi = Json::null()
              if subjects.length() == 1 {
                issues.push("missing_group_identity")
              }
            }
            Some(Some(gi_payload)) =>
              if gi_payload.profile == telora_v1_profile &&
                gi_payload.raw is Object(map) {
                match
                  (
                    map.get("fields").bind(extract_json_string_array),
                    map.get("attributes").bind(extract_json_string_array),
                  ) {
                  (Some(fields), Some(attrs)) => {
                    observed_gi = gi_payload.raw.to_json()
                    if fields.is_empty() {
                      issues.push("empty_group_identity_fields")
                    }
                    for f in fields {
                      if clock_name == Some(f) {
                        issues.push("clock_in_group_identity")
                      }
                      if tenant_field == Some(f) {
                        issues.push("tenant_in_group_identity")
                      }
                      match local_field_ref(subject, f) {
                        None => issues.push("group_identity_field_absent")
                        Some(f_ref) => {
                          if grain_refs is Some(refs) && !refs.contains(f_ref) {
                            issues.push("group_identity_not_in_grain")
                          }
                          match index.field(f_ref) {
                            Absent(cov) => {
                              append_coverage_evidence(evidence, cov)
                              issues.push("group_identity_field_absent")
                            }
                            Unobserved(cov) => {
                              append_coverage_evidence(evidence, cov)
                              has_unknown = true
                            }
                            Found(gf, ..) => {
                              append_fact_evidence(evidence, gf.nullable)
                              match gf.nullable.value() {
                                Some(false) => ()
                                Some(true) =>
                                  issues.push("nullable_group_identity_field")
                                None => has_unknown = true
                              }
                            }
                          }
                        }
                      }
                    }
                    for a in attrs {
                      if clock_name == Some(a) {
                        issues.push("clock_in_group_identity_attributes")
                      }
                      if tenant_field == Some(a) {
                        issues.push("tenant_in_group_identity_attributes")
                      }
                    }
                  }
                  _ => has_unknown = true
                }
              } else {
                has_unknown = true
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
      "status": "present",
      "grain": observed_grain,
      "clock": observed_clock,
      "group_identity": observed_gi,
      "issues": Json::array(sorted_issues.iter().map(Json::string).collect()),
    },
    coverage,
    evidence,
  )
}

///|
fn eval_tenant_lineage(
  index : @index.SemanticIndex,
  rule : Rule,
  subject : @model.DatasetRef,
  binding : Binding?,
) -> Finding {
  guard rule.kind is TenantLineage(spec) else {
    abort("expected tenant_lineage rule")
  }
  let bound_rels = binding.bind(b => b.relations)
  let bound_dim = binding.bind(b => b.tenant_dimension)
  let sorted_rels : Array[String] = match bound_rels {
    Some(rels) => {
      let copy = rels.iter().collect()
      copy.sort_by(@model.compare_utf8)
      copy
    }
    None => []
  }
  let expected : Json = {
    "tenant_dataset": spec.tenant_dataset.dataset_id,
    "require_host_path": spec.require_host_path,
    "require_tenant_filterable": spec.require_tenant_filterable,
    "relations": match bound_rels {
      Some(_) => Json::array(sorted_rels.iter().map(Json::string).collect())
      None => Json::null()
    },
    "tenant_dimension": bound_dim.map_or(Json::null(), Json::string),
  }
  if spec.require_host_path && bound_rels is None {
    return dimension_unbound(rule, subject, expected, binding, "relations")
  }
  if spec.require_tenant_filterable && bound_dim is None {
    return dimension_unbound(
      rule, subject, expected, binding, "tenant_dimension",
    )
  }

  let evidence : Array[Evidence] = []
  let issues : Array[String] = []
  let host_paths : Array[Json] = []
  let mut has_unknown = false
  let mut filterable_val : Json = Json::null()

  if spec.require_host_path {
    for rel_id in sorted_rels {
      let rel_ref = @model.RelationRef::new(rel_id) catch {
        _ => abort("invalid bound relation reference")
      }
      match index.relation(rel_ref) {
        Absent(cov) => {
          append_coverage_evidence(evidence, cov)
          issues.push("host_relation_absent")
          host_paths.push({ "relation": rel_id, "status": "relation_absent" })
        }
        Unobserved(cov) => {
          append_coverage_evidence(evidence, cov)
          has_unknown = true
          host_paths.push({
            "relation": rel_id,
            "status": "relation_unobserved",
          })
        }
        Found(rel, ..) => {
          append_fact_evidence(evidence, rel.from)
          append_fact_evidence(evidence, rel.to)
          guard (rel.from.value(), rel.to.value())
            is (Some(from_ds), Some(to_ds)) else {
            has_unknown = true
            host_paths.push({
              "relation": rel_id,
              "status": "endpoint_unobserved",
            })
            continue
          }
          if from_ds != subject && to_ds != subject {
            issues.push("host_relation_endpoint_mismatch")
            host_paths.push({
              "relation": rel_id,
              "status": "endpoint_mismatch",
            })
            continue
          }
          let host = if from_ds == subject { to_ds } else { from_ds }
          if host == spec.tenant_dataset {
            host_paths.push({
              "relation": rel_id,
              "host": host.dataset_id,
              "status": "direct_tenant",
            })
            continue
          }
          let outgoing = index.outgoing(host)
          let incoming = index.incoming(host)
          let probes : Array[Probe] = []
          for edge in outgoing.items {
            let edge_ev : Array[Evidence] = []
            append_fact_evidence(edge_ev, edge.from)
            append_fact_evidence(edge_ev, edge.to)
            let ro = ReadOnlyArray::from_array(edge_ev)
            match edge.to.value() {
              Some(t) if t == spec.tenant_dataset => probes.push(Witness(ro))
              Some(_) => probes.push(Counterexample(ro))
              None => probes.push(Unresolved(ro))
            }
          }
          for edge in incoming.items {
            let edge_ev : Array[Evidence] = []
            append_fact_evidence(edge_ev, edge.from)
            append_fact_evidence(edge_ev, edge.to)
            let ro = ReadOnlyArray::from_array(edge_ev)
            match edge.from.value() {
              Some(f) if f == spec.tenant_dataset => probes.push(Witness(ro))
              Some(_) => probes.push(Counterexample(ro))
              None => probes.push(Unresolved(ro))
            }
          }
          let inv_ev : Array[Evidence] = []
          append_coverage_evidence(inv_ev, outgoing.evidence)
          append_coverage_evidence(inv_ev, incoming.evidence)
          let combined_cov : @model.Coverage = if outgoing.evidence.coverage
            is Complete &&
            incoming.evidence.coverage is Complete {
            Complete
          } else {
            Partial
          }
          let eval = existential(probes, combined_cov, inv_ev)
          for item in eval.evidence {
            evidence.push(item)
          }
          match eval.verdict {
            Pass =>
              host_paths.push({
                "relation": rel_id,
                "host": host.dataset_id,
                "status": "tenant_reachable",
              })
            Fail => {
              issues.push("missing_host_tenant_relation")
              host_paths.push({
                "relation": rel_id,
                "host": host.dataset_id,
                "status": "missing_host_tenant_relation",
              })
            }
            Unknown | NotApplicable => {
              has_unknown = true
              host_paths.push({
                "relation": rel_id,
                "host": host.dataset_id,
                "status": "host_tenant_unobserved",
              })
            }
          }
        }
      }
    }
  }

  if spec.require_tenant_filterable {
    let dim_id = bound_dim.unwrap()
    match index.dimension(bound_dimension_ref(subject, dim_id)) {
      Absent(cov) => {
        append_coverage_evidence(evidence, cov)
        issues.push("tenant_dimension_absent")
      }
      Unobserved(cov) => {
        append_coverage_evidence(evidence, cov)
        has_unknown = true
      }
      Found(dim, ..) => {
        append_fact_evidence(evidence, dim.filterable)
        match dim.filterable.value() {
          Some(true) => filterable_val = Json::boolean(true)
          Some(false) => {
            filterable_val = Json::boolean(false)
            issues.push("tenant_not_filterable")
          }
          None => has_unknown = true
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
      "status": "checked",
      "host_paths": Json::array(host_paths),
      "tenant_filterable": filterable_val,
      "issues": Json::array(sorted_issues.iter().map(Json::string).collect()),
    },
    coverage,
    evidence,
  )
}
