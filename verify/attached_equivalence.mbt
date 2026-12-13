///|
priv enum AttGuardState {
  KnownGuard(@model.Guard?)
  UnknownGuard
}

///|
fn att_extract_key_and_guard(
  rel : @model.Relation,
  evidence : Array[Evidence],
) -> (@model.MatchKey?, AttGuardState, Bool) {
  append_fact_evidence(evidence, rel.key)
  append_fact_evidence(evidence, rel.guard_)
  let mut has_unknown = false
  let key_opt : @model.MatchKey? = match rel.key.value() {
    None => {
      has_unknown = true
      None
    }
    Some(k) if k.contains_opaque() => {
      has_unknown = true
      for item in evidence_model(rel.key.at(), reason="opaque_key") {
        evidence.push(item)
      }
      None
    }
    Some(k) => Some(k)
  }
  let guard_state : AttGuardState = match rel.guard_.value() {
    None => {
      has_unknown = true
      UnknownGuard
    }
    Some(Some(g)) if g.contains_opaque() => {
      has_unknown = true
      for item in evidence_model(rel.guard_.at(), reason="opaque_guard") {
        evidence.push(item)
      }
      UnknownGuard
    }
    Some(g_opt) => KnownGuard(g_opt)
  }
  (key_opt, guard_state, has_unknown)
}

///|
fn att_normalize_key(key : @model.MatchKey, flip : Bool) -> @model.MatchKey {
  if !flip {
    return key
  }
  match key {
    Eq(from~, to~) => @model.MatchKey::eq(from=to, to=from)
    And(inputs) =>
      @model.MatchKey::and_(
        inputs.iter().map(input => att_normalize_key(input, true)).collect(),
      ) catch {
        _ => abort("validated and key is nonempty")
      }
    Or(inputs) =>
      @model.MatchKey::or_(
        inputs.iter().map(input => att_normalize_key(input, true)).collect(),
      ) catch {
        _ => abort("validated or key is nonempty")
      }
    Prefer(primary~, fallback~) =>
      @model.MatchKey::prefer(
        primary=att_normalize_key(primary, true),
        fallback=att_normalize_key(fallback, true),
      )
    Opaque(_) => key
  }
}

///|
priv struct AttEquivalenceCheck {
  a_edges : Array[(@model.Relation, Bool)]
  z_edges : Array[(@model.Relation, Bool)]
  attached : @model.Relation?
  branch_set_equal : Json
  missing_branches : Array[Json]
  unexpected_branches : Array[Json]
  duplicate_branches : Array[Json]
  guard_match : Json
  has_unknown : Bool
}

///|
fn att_check_equivalence(
  index : @index.SemanticIndex,
  spec : AttachedEquivalenceSpec,
  subject : @model.DatasetRef,
  ep : EndpointBinding,
  att_rel_id : String,
  observed_dir : @model.LinkDirection?,
  evidence : Array[Evidence],
  issues : Array[String],
) -> AttEquivalenceCheck {
  let mut has_unknown = false
  let rel_coverage = relation_inventory_coverage(index, spec.scope)
  append_coverage_evidence(evidence, index.relations().evidence)
  let (a_edges, a_unk) = ep_resolve_side_edges(
    index,
    spec.hub,
    subject,
    ep.a_relation,
    ep.a_role,
    "a",
    rel_coverage,
    evidence,
    issues,
  )
  if a_unk {
    has_unknown = true
  }
  let (z_edges, z_unk) = ep_resolve_side_edges(
    index,
    spec.hub,
    subject,
    ep.z_relation,
    ep.z_role,
    "z",
    rel_coverage,
    evidence,
    issues,
  )
  if z_unk {
    has_unknown = true
  }
  let att_ref = @model.RelationRef::new(att_rel_id) catch {
    _ => abort("invalid bound relation reference")
  }
  let att_rel_opt : @model.Relation? = match index.relation(att_ref) {
    Found(rel, ..) => Some(rel)
    Absent(cov) => {
      append_coverage_evidence(evidence, cov)
      issues.push("attached_relation_absent")
      None
    }
    Unobserved(cov) => {
      append_coverage_evidence(evidence, cov)
      if rel_coverage is Complete {
        issues.push("attached_relation_absent")
      } else {
        has_unknown = true
      }
      None
    }
  }
  let reversible_for_flip = !spec.require_reversible_for_flip || ep.reversible
  let a_extracted : Array[(@model.MatchKey?, AttGuardState, Bool, Bool)] = []
  for entry in a_edges {
    let (rel, is_rev) = entry
    let flip_ok = ep_check_reverse_orientation(
      is_rev, true, reversible_for_flip, observed_dir, issues,
    )
    let (k_opt, g_state, unk) = att_extract_key_and_guard(rel, evidence)
    if unk {
      has_unknown = true
    }
    a_extracted.push((k_opt, g_state, is_rev, flip_ok))
  }
  let z_extracted : Array[(@model.MatchKey?, AttGuardState, Bool, Bool)] = []
  for entry in z_edges {
    let (rel, is_rev) = entry
    let flip_ok = ep_check_reverse_orientation(
      is_rev, true, reversible_for_flip, observed_dir, issues,
    )
    let (k_opt, g_state, unk) = att_extract_key_and_guard(rel, evidence)
    if unk {
      has_unknown = true
    }
    z_extracted.push((k_opt, g_state, is_rev, flip_ok))
  }
  let mut att_is_reverse_opt : Bool? = None
  let mut att_flip_ok = true
  let mut att_key_opt : @model.MatchKey? = None
  let mut att_guard_state : AttGuardState = UnknownGuard
  if att_rel_opt is Some(att_rel) {
    append_fact_evidence(evidence, att_rel.from)
    append_fact_evidence(evidence, att_rel.to)
    match (att_rel.from.value(), att_rel.to.value()) {
      (Some(from_ds), Some(to_ds)) => {
        let is_canon = from_ds == spec.hub && to_ds == subject
        let is_rev = spec.hub != subject &&
          from_ds == subject &&
          to_ds == spec.hub
        if !is_canon && !is_rev {
          issues.push("attached_endpoint_mismatch")
        } else {
          att_is_reverse_opt = Some(is_rev)
          att_flip_ok = ep_check_reverse_orientation(
            is_rev, true, reversible_for_flip, observed_dir, issues,
          )
        }
      }
      _ => has_unknown = true
    }
    let (k_opt, g_state, unk) = att_extract_key_and_guard(att_rel, evidence)
    if unk {
      has_unknown = true
    }
    att_key_opt = k_opt
    att_guard_state = g_state
  }
  let mut branch_set_equal_json : Json = Json::null()
  let missing_branches : Array[Json] = []
  let unexpected_branches : Array[Json] = []
  let duplicate_branches : Array[Json] = []
  let mut guard_match_json : Json = Json::null()
  if a_extracted.length() == 1 && z_extracted.length() == 1 {
    let (a_key_opt, a_guard_state, a_rev, a_flip_ok) = a_extracted[0]
    let (z_key_opt, z_guard_state, z_rev, z_flip_ok) = z_extracted[0]
    if (a_key_opt, z_key_opt, att_key_opt, att_is_reverse_opt)
      is (Some(a_key), Some(z_key), Some(att_key), Some(att_rev)) {
      let norm_a = att_normalize_key(a_key, a_rev && a_flip_ok)
      let norm_z = att_normalize_key(z_key, z_rev && z_flip_ok)
      let raw_branches : Array[@model.MatchKey] = match att_key {
        Or(inputs) => inputs.iter().collect()
        _ => [att_key]
      }
      let att_branches : Array[@model.MatchKey] = raw_branches
        .iter()
        .map(b => att_normalize_key(b, att_rev && att_flip_ok))
        .collect()
      let unique_att : Array[@model.MatchKey] = []
      let counts : Array[Int32] = []
      for branch in att_branches {
        let found_idx = for i, existing in unique_att {
          if existing == branch {
            break Some(i)
          }
        } nobreak {
          None
        }
        match found_idx {
          Some(i) => counts[i] = counts[i] + 1
          None => {
            unique_att.push(branch)
            counts.push(1)
          }
        }
      }
      for i, branch in unique_att {
        if counts[i] > 1 {
          duplicate_branches.push({
            "branch": az_key_json(branch),
            "count": Json::number(counts[i].to_double()),
          })
        }
      }
      let expected_branches : Array[@model.MatchKey] = [norm_a]
      if norm_z != norm_a {
        expected_branches.push(norm_z)
      }
      for exp_b in expected_branches {
        if !unique_att.contains(exp_b) {
          missing_branches.push(az_key_json(exp_b))
        }
      }
      for act_b in unique_att {
        if !expected_branches.contains(act_b) {
          unexpected_branches.push(az_key_json(act_b))
        }
      }
      let eq = missing_branches.is_empty() && unexpected_branches.is_empty()
      branch_set_equal_json = Json::boolean(eq)
      if !eq {
        issues.push("branch_set_mismatch")
      }
      if spec.forbid_duplicate_branches && !duplicate_branches.is_empty() {
        issues.push("duplicate_branches")
      }
    }
    if (a_guard_state, z_guard_state, att_guard_state)
      is (KnownGuard(a_g), KnownGuard(z_g), KnownGuard(att_g)) {
      if a_g != z_g {
        issues.push("az_guard_mismatch")
        if att_g != a_g || att_g != z_g {
          issues.push("guard_mismatch")
        }
        guard_match_json = Json::boolean(false)
      } else if att_g != a_g {
        issues.push("guard_mismatch")
        guard_match_json = Json::boolean(false)
      } else {
        guard_match_json = Json::boolean(true)
      }
    }
  }
  {
    a_edges,
    z_edges,
    attached: att_rel_opt,
    branch_set_equal: branch_set_equal_json,
    missing_branches,
    unexpected_branches,
    duplicate_branches,
    guard_match: guard_match_json,
    has_unknown,
  }
}

///|
fn eval_attached_equivalence(
  index : @index.SemanticIndex,
  rule : Rule,
  subject : @model.DatasetRef,
  binding : Binding?,
) -> Finding {
  guard rule.kind is AttachedEquivalence(spec) else {
    abort("expected attached_equivalence rule")
  }
  let ep_opt = binding.bind(b => b.endpoints)
  let att_rel_id_opt = ep_opt.bind(ep => ep.attached_relation)
  let expected : Json = {
    "hub": spec.hub.dataset_id,
    "scope": if spec.scope is PublishedScope {
      "published"
    } else {
      "model"
    },
    "a_role": ep_opt.map_or(Json::null(), ep => Json::string(ep.a_role)),
    "z_role": ep_opt.map_or(Json::null(), ep => Json::string(ep.z_role)),
    "attached_relation": att_rel_id_opt.map_or(Json::null(), Json::string),
    "forbid_duplicate_branches": spec.forbid_duplicate_branches,
    "require_reversible_for_flip": spec.require_reversible_for_flip,
  }
  guard ep_opt is Some(ep) else {
    return dimension_unbound(rule, subject, expected, binding, "endpoints")
  }
  guard att_rel_id_opt is Some(att_rel_id) else {
    return dimension_unbound(
      rule, subject, expected, binding, "attached_relation",
    )
  }
  let evidence : Array[Evidence] = []
  let issues : Array[String] = []
  let hub = ep.hub.unwrap_or(spec.hub)
  if hub != spec.hub {
    issues.push("hub_mismatch")
    if binding is Some(b) {
      evidence.push(evidence_contract(b.at, reason="hub_mismatch"))
    }
  }
  let (_, observed_dir, link_unk) = ep_check_link(
    index,
    ep.link_id,
    evidence,
    issues,
  )
  let check = att_check_equivalence(
    index, spec, subject, ep, att_rel_id, observed_dir, evidence, issues,
  )
  let has_unknown = link_unk || check.has_unknown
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
      "attached_relation": att_rel_id,
      "a_relations": Json::array(
        check.a_edges
        .iter()
        .map(e => Json::string(e.0.id.relation_id))
        .collect(),
      ),
      "z_relations": Json::array(
        check.z_edges
        .iter()
        .map(e => Json::string(e.0.id.relation_id))
        .collect(),
      ),
      "branch_set_equal": check.branch_set_equal,
      "missing_branches": Json::array(check.missing_branches),
      "unexpected_branches": Json::array(check.unexpected_branches),
      "duplicate_branches": Json::array(check.duplicate_branches),
      "guard_match": check.guard_match,
      "issues": Json::array(sorted_issues.iter().map(Json::string).collect()),
    },
    coverage,
    evidence,
  )
}
