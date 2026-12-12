///|
fn[T] append_fact_evidence(
  evidence : Array[Evidence],
  fact : @model.Fact[T],
) -> Unit {
  for
    item in evidence_model(
      fact.at(),
      reason?=fact.reason().map(observation_reason),
    ) {
    evidence.push(item)
  }
  fact
  .origins()
  .each(fn(_, paths) {
    for item in evidence_model(paths) {
      evidence.push(item)
    }
  })
}

///|
fn append_coverage_evidence(
  evidence : Array[Evidence],
  coverage : @index.CoverageEvidence,
) -> Unit {
  for
    item in evidence_model(
      coverage.at,
      reason?=coverage.reason.map(observation_reason),
    ) {
    evidence.push(item)
  }
}

///|
fn sort_unique_strings(items : Array[String]) -> Array[String] {
  let sorted = items.copy()
  sorted.sort_by(@model.compare_utf8)
  let unique : Array[String] = []
  for item in sorted {
    if unique.last() != Some(item) {
      unique.push(item)
    }
  }
  unique
}

///|
fn key_contains_or(key : @model.MatchKey) -> Bool {
  match key {
    Eq(..) | Opaque(_) => false
    Or(_) => true
    Prefer(primary~, fallback~) =>
      key_contains_or(primary) || key_contains_or(fallback)
    And(inputs) => inputs.any(key_contains_or)
  }
}

///|
fn eval_primary_attribution_shape(
  index : @index.SemanticIndex,
  rule : Rule,
  subject : @model.DatasetRef,
  binding : Binding?,
) -> Finding {
  guard rule.kind is PrimaryAttributionShape(spec) else {
    abort("expected primary_attribution_shape rule")
  }
  let rel_id = binding.bind(b => b.primary_relation)
  let expected : Json = {
    "source": spec.source.dataset_id,
    "target": subject.dataset_id,
    "relation": rel_id.map_or(Json::null(), Json::string),
    "allowed_to_cardinalities": ["one", "zero_or_one"],
    "forbid_or": true,
    "require_guard": spec.require_guard,
  }
  guard rel_id is Some(id_str) else {
    return dimension_unbound(
      rule, subject, expected, binding, "primary_relation",
    )
  }
  let rel_ref = @model.RelationRef::new(id_str) catch {
    _ => abort("invalid bound relation reference")
  }
  match index.relation(rel_ref) {
    Absent(coverage) =>
      make_finding(
        rule,
        Some(subject),
        Fail,
        expected,
        { "status": "relation_absent" },
        coverage.coverage,
        evidence_model(
          coverage.at,
          reason?=coverage.reason.map(observation_reason),
        ),
      )
    Unobserved(coverage) =>
      make_finding(
        rule,
        Some(subject),
        Unknown,
        expected,
        { "status": "relation_unobserved" },
        coverage.coverage,
        evidence_model(
          coverage.at,
          reason?=coverage.reason.map(observation_reason),
        ),
      )
    Found(rel, ..) => {
      let evidence : Array[Evidence] = []
      append_fact_evidence(evidence, rel.from)
      append_fact_evidence(evidence, rel.to)
      append_fact_evidence(evidence, rel.to_cardinality)
      append_fact_evidence(evidence, rel.key)
      if spec.require_guard {
        append_fact_evidence(evidence, rel.guard_)
      }
      let issues : Array[String] = []
      let mut has_unknown = false
      match (rel.from.value(), rel.to.value()) {
        (Some(from_ds), Some(to_ds)) =>
          if from_ds != spec.source || to_ds != subject {
            issues.push("endpoint_mismatch")
          }
        _ => has_unknown = true
      }
      let to_cardinality : Json = match rel.to_cardinality.value() {
        Some(card) => {
          match card {
            ZeroOrOne | One => ()
            ZeroOrMore | OneOrMore => issues.push("non_functional_cardinality")
            Opaque(_) => {
              has_unknown = true
              for
                item in evidence_model(
                  rel.to_cardinality.at(),
                  reason="opaque_cardinality",
                ) {
                evidence.push(item)
              }
            }
          }
          az_cardinality_json(card)
        }
        None => {
          has_unknown = true
          Json::null()
        }
      }
      let has_or : Json = match rel.key.value() {
        Some(k) => {
          let contains_or = key_contains_or(k)
          if contains_or {
            issues.push("disjunctive_match_key")
          }
          if k.contains_opaque() {
            has_unknown = true
            for item in evidence_model(rel.key.at(), reason="opaque_key") {
              evidence.push(item)
            }
          }
          Json::boolean(contains_or)
        }
        None => {
          has_unknown = true
          Json::null()
        }
      }
      let has_guard : Json = if spec.require_guard {
        match rel.guard_.value() {
          Some(Some(_)) => Json::boolean(true)
          Some(None) => {
            issues.push("guard_absent")
            Json::boolean(false)
          }
          None => {
            has_unknown = true
            Json::null()
          }
        }
      } else {
        match rel.guard_.value() {
          Some(Some(_)) => Json::boolean(true)
          Some(None) => Json::boolean(false)
          None => Json::null()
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
      let coverage : @model.Coverage = if has_unknown {
        Partial
      } else {
        Complete
      }
      make_finding(
        rule,
        Some(subject),
        verdict,
        expected,
        {
          "status": "present",
          "to_cardinality": to_cardinality,
          "has_or": has_or,
          "has_guard": has_guard,
          "issues": Json::array(
            sorted_issues.iter().map(Json::string).collect(),
          ),
        },
        coverage,
        evidence,
      )
    }
  }
}

///|
priv struct MatchBranch {
  fields : Set[@model.FieldRef]
  has_opaque : Bool
}

///|
priv struct BranchExtraction {
  branches : Array[MatchBranch]
  overflow : Bool
}

///|
fn extract_match_branches(
  key : @model.MatchKey,
  pick_from : Bool,
  max_branches~ : Int32 = 64,
) -> BranchExtraction {
  match key {
    Eq(from~, to~) => {
      let s : Set[@model.FieldRef] = Set([])
      s.insert(if pick_from { from } else { to })
      { branches: [{ fields: s, has_opaque: false, }], overflow: false, }
    }
    Opaque(_) =>
      { branches: [{ fields: Set([]), has_opaque: true, }], overflow: false, }
    Or(inputs) => {
      let out : Array[MatchBranch] = []
      for child in inputs {
        let res = extract_match_branches(child, pick_from, max_branches~)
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
      let left = extract_match_branches(primary, pick_from, max_branches~)
      if left.overflow {
        return { branches: [], overflow: true, }
      }
      let right = extract_match_branches(fallback, pick_from, max_branches~)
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
      let mut acc : Array[MatchBranch] = [
        { fields: Set([]), has_opaque: false, },
      ]
      for child in inputs {
        let res = extract_match_branches(child, pick_from, max_branches~)
        if res.overflow {
          return { branches: [], overflow: true, }
        }
        let next : Array[MatchBranch] = []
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
            next.push({
              fields: merged,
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
fn resolve_target_endpoint(
  side : TargetSide,
  subject : @model.DatasetRef,
  from_ds : @model.DatasetRef,
  to_ds : @model.DatasetRef,
) -> (@model.DatasetRef, Bool)? {
  match side {
    Subject =>
      if to_ds == subject {
        Some((subject, false))
      } else if from_ds == subject {
        Some((subject, true))
      } else {
        None
      }
    Counterpart =>
      if from_ds == subject && to_ds != subject {
        Some((to_ds, false))
      } else if to_ds == subject && from_ds != subject {
        Some((from_ds, true))
      } else if from_ds == subject && to_ds == subject {
        Some((subject, false))
      } else {
        None
      }
  }
}

///|
fn eval_relation_target_grain(
  index : @index.SemanticIndex,
  rule : Rule,
  subject : @model.DatasetRef,
  binding : Binding?,
) -> Finding {
  guard rule.kind is RelationTargetGrain(spec) else {
    abort("expected relation_target_grain rule")
  }
  let bound_rels : ReadOnlyArray[String]? = match binding {
    Some(b) =>
      match b.relations {
        Some(rels) => Some(rels)
        None => b.primary_relation.map(r => ReadOnlyArray::from_array([r]))
      }
    None => None
  }
  let side_str = match spec.target_side {
    Subject => "subject"
    Counterpart => "counterpart"
  }
  let sorted_rels : Array[String] = match bound_rels {
    Some(rels) => {
      let copy = rels.iter().collect()
      copy.sort_by(@model.compare_utf8)
      copy
    }
    None => []
  }
  let expected : Json = {
    "target_side": side_str,
    "relations": match bound_rels {
      Some(_) => Json::array(sorted_rels.iter().map(Json::string).collect())
      None => Json::null()
    },
  }
  guard bound_rels is Some(_) else {
    return dimension_unbound(rule, subject, expected, binding, "relations")
  }
  let evidence : Array[Evidence] = []
  let failures : Array[Json] = []
  let unresolved : Array[Json] = []
  let mut has_unknown = false
  for rel_id in sorted_rels {
    let rel_ref = @model.RelationRef::new(rel_id) catch {
      _ => abort("invalid bound relation reference")
    }
    match index.relation(rel_ref) {
      Absent(cov) => {
        append_coverage_evidence(evidence, cov)
        failures.push({ "relation": rel_id, "issue": "relation_absent" })
      }
      Unobserved(cov) => {
        append_coverage_evidence(evidence, cov)
        has_unknown = true
        unresolved.push({ "relation": rel_id, "issue": "relation_unobserved" })
      }
      Found(rel, ..) => {
        append_fact_evidence(evidence, rel.from)
        append_fact_evidence(evidence, rel.to)
        append_fact_evidence(evidence, rel.key)
        guard (rel.from.value(), rel.to.value()) is (Some(from_ds), Some(to_ds)) else {
          has_unknown = true
          unresolved.push({ "relation": rel_id, "issue": "endpoint_unobserved" })
          continue
        }
        guard resolve_target_endpoint(spec.target_side, subject, from_ds, to_ds)
          is Some((target_ds, pick_from)) else {
          failures.push({ "relation": rel_id, "issue": "endpoint_mismatch" })
          continue
        }
        match index.dataset(target_ds) {
          Absent(cov) => {
            append_coverage_evidence(evidence, cov)
            failures.push({
              "relation": rel_id,
              "target": target_ds.dataset_id,
              "issue": "target_dataset_absent",
            })
          }
          Unobserved(cov) => {
            append_coverage_evidence(evidence, cov)
            has_unknown = true
            unresolved.push({
              "relation": rel_id,
              "target": target_ds.dataset_id,
              "issue": "target_dataset_unobserved",
            })
          }
          Found(ds, ..) => {
            append_fact_evidence(evidence, ds.grain)
            guard ds.grain.value() is Some(grain_refs) else {
              has_unknown = true
              unresolved.push({
                "relation": rel_id,
                "target": target_ds.dataset_id,
                "issue": "target_grain_unobserved",
              })
              continue
            }
            if grain_refs.is_empty() {
              failures.push({
                "relation": rel_id,
                "target": target_ds.dataset_id,
                "issue": "empty_target_grain",
              })
              continue
            }
            for g_ref in grain_refs {
              match index.field(g_ref) {
                Absent(cov) => {
                  append_coverage_evidence(evidence, cov)
                  failures.push({
                    "relation": rel_id,
                    "target": target_ds.dataset_id,
                    "field": g_ref.local_id,
                    "issue": "grain_field_absent",
                  })
                }
                Unobserved(cov) => {
                  append_coverage_evidence(evidence, cov)
                  has_unknown = true
                  unresolved.push({
                    "relation": rel_id,
                    "target": target_ds.dataset_id,
                    "field": g_ref.local_id,
                    "issue": "grain_field_unobserved",
                  })
                }
                Found(gf, ..) => {
                  append_fact_evidence(evidence, gf.nullable)
                  match gf.nullable.value() {
                    Some(false) => ()
                    Some(true) =>
                      failures.push({
                        "relation": rel_id,
                        "target": target_ds.dataset_id,
                        "field": g_ref.local_id,
                        "issue": "nullable_grain_field",
                      })
                    None => {
                      has_unknown = true
                      unresolved.push({
                        "relation": rel_id,
                        "target": target_ds.dataset_id,
                        "field": g_ref.local_id,
                        "issue": "grain_nullability_unobserved",
                      })
                    }
                  }
                }
              }
            }
            match rel.key.value() {
              None => {
                has_unknown = true
                unresolved.push({
                  "relation": rel_id,
                  "target": target_ds.dataset_id,
                  "issue": "key_unobserved",
                })
              }
              Some(match_key) => {
                let extraction = extract_match_branches(match_key, pick_from)
                if extraction.overflow {
                  has_unknown = true
                  unresolved.push({
                    "relation": rel_id,
                    "target": target_ds.dataset_id,
                    "issue": "branch_limit_exceeded",
                  })
                } else {
                  let mut recorded_opaque = false
                  for branch_idx, branch in extraction.branches {
                    if branch.has_opaque {
                      has_unknown = true
                      if !recorded_opaque {
                        recorded_opaque = true
                        for
                          item in evidence_model(
                            rel.key.at(),
                            reason="opaque_key",
                          ) {
                          evidence.push(item)
                        }
                      }
                      unresolved.push({
                        "relation": rel_id,
                        "target": target_ds.dataset_id,
                        "branch": Json::number(branch_idx.to_double()),
                        "issue": "opaque_key",
                      })
                    } else {
                      let missing : Array[String] = []
                      for g_ref in grain_refs {
                        if !branch.fields.contains(g_ref) {
                          missing.push(g_ref.local_id)
                        }
                      }
                      if !missing.is_empty() {
                        let sorted_missing = sort_unique_strings(missing)
                        failures.push({
                          "relation": rel_id,
                          "target": target_ds.dataset_id,
                          "branch": Json::number(branch_idx.to_double()),
                          "missing_grain_fields": Json::array(
                            sorted_missing.iter().map(Json::string).collect(),
                          ),
                          "issue": "grain_not_covered",
                        })
                      }
                    }
                  }
                }
              }
            }
          }
        }
      }
    }
  }
  let verdict = if !failures.is_empty() {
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
      "checked_relations": Json::array(
        sorted_rels.iter().map(Json::string).collect(),
      ),
      "failures": Json::array(failures),
      "unresolved": Json::array(unresolved),
    },
    coverage,
    evidence,
  )
}
