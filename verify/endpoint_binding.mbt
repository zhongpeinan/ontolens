///|
fn ep_resolve_side_edges(
  index : @index.SemanticIndex,
  hub : @model.DatasetRef,
  subject : @model.DatasetRef,
  rel_id_opt : String?,
  role : String,
  side : String,
  rel_coverage : @model.Coverage,
  evidence : Array[Evidence],
  issues : Array[String],
) -> (Array[(@model.Relation, Bool)], Bool) {
  match rel_id_opt {
    Some(rel_id) => {
      let rel_ref = @model.RelationRef::new(rel_id) catch {
        _ => abort("invalid bound relation reference")
      }
      match index.relation(rel_ref) {
        Absent(cov) => {
          append_coverage_evidence(evidence, cov)
          issues.push("missing_" + side + "_edge")
          ([], false)
        }
        Unobserved(cov) => {
          append_coverage_evidence(evidence, cov)
          if rel_coverage is Complete {
            issues.push("missing_" + side + "_edge")
            ([], false)
          } else {
            ([], true)
          }
        }
        Found(rel, ..) => {
          append_fact_evidence(evidence, rel.from)
          append_fact_evidence(evidence, rel.to)
          append_fact_evidence(evidence, rel.from_role)
          append_fact_evidence(evidence, rel.to_role)
          match (rel.from.value(), rel.to.value()) {
            (Some(from_ds), Some(to_ds)) => {
              let is_canonical = from_ds == hub && to_ds == subject
              let is_reverse = from_ds == subject && to_ds == hub
              if !is_canonical && !is_reverse {
                issues.push(side + "_edge_endpoint_mismatch")
                return ([], false)
              }
              if hub == subject {
                match (rel.from_role.value(), rel.to_role.value()) {
                  (Some(Some(fr)), _) if fr == role => ([(rel, false)], false)
                  (_, Some(Some(tr))) if tr == role => ([(rel, true)], false)
                  (None, _) | (_, None) => ([], true)
                  _ => {
                    issues.push(side + "_role_mismatch")
                    ([], false)
                  }
                }
              } else {
                let role_fact = if is_reverse {
                  rel.to_role
                } else {
                  rel.from_role
                }
                match role_fact.value() {
                  Some(Some(r)) if r == role => ([(rel, is_reverse)], false)
                  None => ([], true)
                  _ => {
                    issues.push(side + "_role_mismatch")
                    ([], false)
                  }
                }
              }
            }
            _ => ([], true)
          }
        }
      }
    }
    None => {
      let matched : Array[(@model.Relation, Bool)] = []
      let mut side_unknown = false
      for rel in index.relations().items {
        let from_val = rel.from.value()
        let to_val = rel.to.value()
        let can_canon = az_possible_owner(from_val, hub) &&
          az_possible_owner(to_val, subject)
        let can_rev = az_possible_owner(from_val, subject) &&
          az_possible_owner(to_val, hub)
        if !can_canon && !can_rev {
          continue
        }
        if hub == subject {
          let mut added = false
          for
            item in [
              (can_canon, rel.from_role, false),
              (can_rev, rel.to_role, true),
            ] {
            let (cond, role_fact, is_rev) = item
            if !cond {
              continue
            }
            match role_fact.value() {
              Some(Some(r)) if r == role => {
                append_fact_evidence(evidence, rel.from)
                append_fact_evidence(evidence, rel.to)
                append_fact_evidence(evidence, role_fact)
                if from_val is Some(_) && to_val is Some(_) {
                  if !added {
                    matched.push((rel, is_rev))
                    added = true
                  }
                } else {
                  side_unknown = true
                }
              }
              None => {
                append_fact_evidence(evidence, rel.from)
                append_fact_evidence(evidence, rel.to)
                append_fact_evidence(evidence, role_fact)
                side_unknown = true
              }
              _ => ()
            }
          }
        } else {
          for
            item in [
              (can_canon, rel.from_role, false),
              (can_rev, rel.to_role, true),
            ] {
            let (cond, role_fact, is_rev) = item
            if !cond {
              continue
            }
            match role_fact.value() {
              Some(Some(r)) if r == role => {
                append_fact_evidence(evidence, rel.from)
                append_fact_evidence(evidence, rel.to)
                append_fact_evidence(evidence, role_fact)
                if from_val is Some(_) && to_val is Some(_) {
                  matched.push((rel, is_rev))
                } else {
                  side_unknown = true
                }
              }
              None => {
                append_fact_evidence(evidence, rel.from)
                append_fact_evidence(evidence, rel.to)
                append_fact_evidence(evidence, role_fact)
                side_unknown = true
              }
              _ => ()
            }
          }
        }
      }
      if matched.is_empty() {
        if rel_coverage is Complete && !side_unknown {
          issues.push("missing_" + side + "_edge")
        } else {
          side_unknown = true
        }
      } else if matched.length() > 1 {
        issues.push("ambiguous_" + side + "_edge")
      }
      (matched, side_unknown)
    }
  }
}

///|
fn ep_check_link(
  index : @index.SemanticIndex,
  link_id_opt : String?,
  evidence : Array[Evidence],
  issues : Array[String],
) -> (@model.Link?, @model.LinkDirection?, Bool) {
  guard link_id_opt is Some(lid) else { return (None, None, false) }
  let link_ref = @model.LinkRef::new(lid) catch {
    _ => abort("invalid bound link reference")
  }
  match index.link(link_ref) {
    Absent(cov) => {
      append_coverage_evidence(evidence, cov)
      issues.push("link_absent")
      (None, None, false)
    }
    Unobserved(cov) => {
      append_coverage_evidence(evidence, cov)
      (None, None, true)
    }
    Found(lnk, ..) => {
      append_fact_evidence(evidence, lnk.direction)
      match lnk.direction.value() {
        None => (Some(lnk), None, true)
        Some(Opaque(payload)) => {
          for
            item in evidence_model(
              lnk.direction.at(),
              reason="opaque_direction",
            ) {
            evidence.push(item)
          }
          (Some(lnk), Some(@model.LinkDirection::Opaque(payload)), true)
        }
        Some(dir) => (Some(lnk), Some(dir), false)
      }
    }
  }
}

///|
fn[T : Eq] ep_check_link_fact(
  fact : @model.Fact[T],
  expected : T,
  issue : String,
  evidence : Array[Evidence],
  issues : Array[String],
) -> Bool {
  append_fact_evidence(evidence, fact)
  match fact.value() {
    None => true
    Some(actual) => {
      if actual != expected {
        issues.push(issue)
      }
      false
    }
  }
}

///|
fn ep_check_link_relation(
  fact : @model.Fact[@model.RelationRef?],
  binding_id : String?,
  edges : Array[(@model.Relation, Bool)],
  issue : String,
  evidence : Array[Evidence],
  issues : Array[String],
) -> Bool {
  append_fact_evidence(evidence, fact)
  let expected_id = match binding_id {
    Some(_) => binding_id
    None if edges.length() == 1 => Some(edges[0].0.id.relation_id)
    None => None
  }
  match (fact.value(), expected_id) {
    (Some(None), _) => {
      issues.push(issue)
      false
    }
    (Some(Some(actual)), Some(expected)) => {
      if actual.relation_id != expected {
        issues.push(issue)
      }
      false
    }
    _ => true
  }
}

///|
fn ep_check_link_guard(
  fact : @model.Fact[@model.Guard?],
  expected : @model.Guard?,
  evidence : Array[Evidence],
  issues : Array[String],
) -> Bool {
  append_fact_evidence(evidence, fact)
  match fact.value() {
    None => true
    Some(Some(actual)) if actual.contains_opaque() ||
      actual is Comparison(input=Profile(_), ..) => {
      for item in evidence_model(fact.at(), reason="opaque_guard") {
        evidence.push(item)
      }
      true
    }
    Some(actual) => {
      if actual != expected {
        issues.push("link_guard_mismatch")
      }
      false
    }
  }
}

///|
fn ep_check_reverse_orientation(
  is_reverse : Bool,
  allow_reverse : Bool,
  reversible_binding : Bool,
  observed_dir : @model.LinkDirection?,
  issues : Array[String],
) -> Bool {
  if !is_reverse {
    return true
  }
  let directed = observed_dir is Some(AToZ | ZToA)
  let authorized = allow_reverse && reversible_binding
  if directed {
    issues.push("directed_traversal_not_reversible")
  }
  if !authorized {
    issues.push("unauthorized_reverse_orientation")
  }
  !directed && authorized
}

///|
fn ep_collect_eqs(
  key : @model.MatchKey,
  out : Array[(@model.FieldRef, @model.FieldRef)],
) -> Unit {
  match key {
    Eq(from~, to~) => out.push((from, to))
    And(inputs) | Or(inputs) =>
      for child in inputs {
        ep_collect_eqs(child, out)
      }
    Prefer(primary~, fallback~) => {
      ep_collect_eqs(primary, out)
      ep_collect_eqs(fallback, out)
    }
    Opaque(_) => ()
  }
}

///|
fn ep_swap_field_pair(
  field : @model.FieldRef,
  a_field : @model.FieldRef,
  z_field : @model.FieldRef,
) -> @model.FieldRef {
  if field == a_field {
    z_field
  } else if field == z_field {
    a_field
  } else {
    field
  }
}

///|
fn ep_swap_guard_pair(
  guard_expr : @model.Guard,
  a_field : @model.FieldRef,
  z_field : @model.FieldRef,
) -> @model.Guard {
  match guard_expr {
    Comparison(operand~, operator~, input~) =>
      @model.Guard::comparison(
        operand=ep_swap_field_pair(operand, a_field, z_field),
        operator~,
        input~,
      ) catch {
        _ => abort("validated guard operator is nonempty")
      }
    All(inputs) =>
      @model.Guard::all(
        inputs
        .iter()
        .map(g => ep_swap_guard_pair(g, a_field, z_field))
        .collect(),
      ) catch {
        _ => abort("validated all guard is nonempty")
      }
    Any(inputs) =>
      @model.Guard::any(
        inputs
        .iter()
        .map(g => ep_swap_guard_pair(g, a_field, z_field))
        .collect(),
      ) catch {
        _ => abort("validated any guard is nonempty")
      }
    Opaque(_) => guard_expr
  }
}

///|
fn ep_check_field_type(
  index : @index.SemanticIndex,
  field_ref : @model.FieldRef,
  expected_type : String,
  absent_issue : String,
  mismatch_issue : String,
  evidence : Array[Evidence],
  issues : Array[String],
) -> Bool {
  match index.field(field_ref) {
    Absent(cov) => {
      append_coverage_evidence(evidence, cov)
      issues.push(absent_issue)
      false
    }
    Unobserved(cov) => {
      append_coverage_evidence(evidence, cov)
      true
    }
    Found(field_rec, ..) => {
      append_fact_evidence(evidence, field_rec.logical_type)
      match field_rec.logical_type.value() {
        None => true
        Some(lt) => {
          if type_descriptor_label(lt) != expected_type {
            issues.push(mismatch_issue)
          }
          false
        }
      }
    }
  }
}

///|
fn ep_check_cardinality(
  card_fact : @model.Fact[@model.Cardinality],
  expected : @model.Cardinality?,
  mismatch_issue : String,
  evidence : Array[Evidence],
  issues : Array[String],
) -> (@model.Cardinality?, Bool) {
  append_fact_evidence(evidence, card_fact)
  match card_fact.value() {
    None => (None, true)
    Some(Opaque(_)) => {
      for item in evidence_model(card_fact.at(), reason="opaque_cardinality") {
        evidence.push(item)
      }
      (None, true)
    }
    Some(card) => {
      if expected is Some(exp) && card != exp {
        issues.push(mismatch_issue)
      }
      (Some(card), false)
    }
  }
}

///|
fn ep_check_side(
  index : @index.SemanticIndex,
  spec : EndpointBindingSpec,
  ep : EndpointBinding,
  identity : IdentityBinding?,
  edges : Array[(@model.Relation, Bool)],
  expected_hub_field : String?,
  expected_hub_key_type : String?,
  side : String,
  observed_dir : @model.LinkDirection?,
  swap_guard_pair : (@model.FieldRef, @model.FieldRef)?,
  evidence : Array[Evidence],
  issues : Array[String],
) -> (
  Array[(@model.Cardinality, @model.Cardinality)],
  Array[@model.Guard?],
  Bool,
) {
  let cards : Array[(@model.Cardinality, @model.Cardinality)] = []
  let guards : Array[@model.Guard?] = []
  let mut has_unknown = false
  let participant_ref_type = identity.bind(i => i.reference_type)
  for entry in edges {
    let (rel, is_reverse) = entry
    ignore(
      ep_check_reverse_orientation(
        is_reverse,
        spec.allow_reverse_orientation,
        ep.reversible,
        observed_dir,
        issues,
      ),
    )
    append_fact_evidence(evidence, rel.key)
    match rel.key.value() {
      None => has_unknown = true
      Some(k) if k.contains_opaque() => {
        has_unknown = true
        for item in evidence_model(rel.key.at(), reason="opaque_key") {
          evidence.push(item)
        }
      }
      Some(k) => {
        let eqs : Array[(@model.FieldRef, @model.FieldRef)] = []
        ep_collect_eqs(k, eqs)
        if eqs.is_empty() {
          has_unknown = true
        }
        for pair in eqs {
          let (eq_from, eq_to) = pair
          let (hub_field, part_field) = if is_reverse {
            (eq_to, eq_from)
          } else {
            (eq_from, eq_to)
          }
          if expected_hub_field is Some(exp_f) && hub_field.local_id != exp_f {
            issues.push(side + "_hub_field_mismatch")
          }
          if identity is Some(id_b) && part_field.local_id != id_b.field {
            issues.push(side + "_participant_field_mismatch")
          }
          if expected_hub_key_type is Some(exp_t) {
            if ep_check_field_type(
                index, hub_field, exp_t, "hub_field_absent", "hub_key_type_mismatch",
                evidence, issues,
              ) {
              has_unknown = true
            }
          }
          if participant_ref_type is Some(exp_ref) {
            if ep_check_field_type(
                index, part_field, exp_ref, "participant_field_absent", "participant_key_type_mismatch",
                evidence, issues,
              ) {
              has_unknown = true
            }
          }
        }
      }
    }
    let (hub_card_fact, part_card_fact) = if is_reverse {
      (rel.to_cardinality, rel.from_cardinality)
    } else {
      (rel.from_cardinality, rel.to_cardinality)
    }
    let (hc_opt, hc_unk) = ep_check_cardinality(
      hub_card_fact,
      spec.expected_hub_cardinality,
      "hub_cardinality_mismatch",
      evidence,
      issues,
    )
    if hc_unk {
      has_unknown = true
    }
    let (pc_opt, pc_unk) = ep_check_cardinality(
      part_card_fact,
      spec.expected_participant_cardinality,
      "participant_cardinality_mismatch",
      evidence,
      issues,
    )
    if pc_unk {
      has_unknown = true
    }
    if (hc_opt, pc_opt) is (Some(hc), Some(pc)) {
      cards.push((hc, pc))
    }
    append_fact_evidence(evidence, rel.guard_)
    match rel.guard_.value() {
      None => has_unknown = true
      Some(Some(g)) if g.contains_opaque() => {
        has_unknown = true
        for item in evidence_model(rel.guard_.at(), reason="opaque_guard") {
          evidence.push(item)
        }
      }
      Some(g_opt) => {
        let norm_g = match (g_opt, swap_guard_pair) {
          (Some(g), Some((af, zf))) => Some(ep_swap_guard_pair(g, af, zf))
          _ => g_opt
        }
        guards.push(norm_g)
      }
    }
  }
  (cards, guards, has_unknown)
}

///|
fn eval_endpoint_binding(
  index : @index.SemanticIndex,
  rule : Rule,
  subject : @model.DatasetRef,
  binding : Binding?,
) -> Finding {
  guard rule.kind is EndpointBinding(spec) else {
    abort("expected endpoint_binding rule")
  }
  let ep_opt = binding.bind(b => b.endpoints)
  let preview_a_field = match
    (spec.expected_a_field, ep_opt.bind(e => e.a_field)) {
    (Some(v), _) | (None, Some(v)) => Some(v)
    (None, None) => None
  }
  let preview_z_field = match
    (spec.expected_z_field, ep_opt.bind(e => e.z_field)) {
    (Some(v), _) | (None, Some(v)) => Some(v)
    (None, None) => None
  }
  let expected : Map[String, Json] = {
    "hub": spec.hub.dataset_id,
    "scope": if spec.scope is PublishedScope {
      "published"
    } else {
      "model"
    },
    "a_role": ep_opt.map_or(Json::null(), ep => Json::string(ep.a_role)),
    "z_role": ep_opt.map_or(Json::null(), ep => Json::string(ep.z_role)),
    "a_field": preview_a_field.map_or(Json::null(), Json::string),
    "z_field": preview_z_field.map_or(Json::null(), Json::string),
    "allow_reverse_orientation": spec.allow_reverse_orientation,
  }
  if spec.expected_direction is Some(dir) {
    expected["expected_direction"] = Json::string(link_direction_tag(dir))
  }
  if spec.expected_link_guard is Some((_, raw)) {
    expected["expected_link_guard"] = raw
  }
  let expected = Json::object(expected)
  guard ep_opt is Some(ep) else {
    return dimension_unbound(rule, subject, expected, binding, "endpoints")
  }
  let evidence : Array[Evidence] = []
  let issues : Array[String] = []
  let mut has_unknown = false
  let hub = ep.hub.unwrap_or(spec.hub)
  if hub != spec.hub {
    issues.push("hub_mismatch")
    if binding is Some(b) {
      evidence.push(evidence_contract(b.at, reason="hub_mismatch"))
    }
  }
  let a_field : String? = match (spec.expected_a_field, ep.a_field) {
    (Some(s), Some(e)) => {
      if s != e {
        issues.push("binding_a_field_mismatch")
      }
      Some(s)
    }
    (Some(s), None) => Some(s)
    (None, Some(e)) => Some(e)
    (None, None) => None
  }
  let z_field : String? = match (spec.expected_z_field, ep.z_field) {
    (Some(s), Some(e)) => {
      if s != e {
        issues.push("binding_z_field_mismatch")
      }
      Some(s)
    }
    (Some(s), None) => Some(s)
    (None, Some(e)) => Some(e)
    (None, None) => None
  }
  let expected_hub_key_type : String? = match
    (spec.expected_hub_key_type, ep.hub_key_type) {
    (Some(s), Some(e)) => {
      if s != e {
        issues.push("binding_hub_key_type_mismatch")
      }
      Some(s)
    }
    (Some(s), None) => Some(s)
    (None, Some(e)) => Some(e)
    (None, None) => None
  }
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
  let (link, observed_dir, link_unk) = ep_check_link(
    index,
    ep.link_id,
    evidence,
    issues,
  )
  if link_unk {
    has_unknown = true
  }
  if spec.expected_direction is Some(exp_dir) {
    match observed_dir {
      Some(Opaque(_)) => ()
      Some(dir) => if dir != exp_dir { issues.push("direction_mismatch") }
      None => ()
    }
  }
  let check_link = spec.expected_direction is Some(_) ||
    spec.expected_link_guard is Some(_)
  if check_link && ep.link_id is None {
    has_unknown = true
  }
  if check_link && link is Some(lnk) {
    let hub_unk = ep_check_link_fact(
      lnk.hub,
      spec.hub,
      "link_hub_mismatch",
      evidence,
      issues,
    )
    let participant_unk = ep_check_link_fact(
      lnk.participant,
      subject,
      "link_participant_mismatch",
      evidence,
      issues,
    )
    let link_a_unk = ep_check_link_relation(
      lnk.a_relation,
      ep.a_relation,
      a_edges,
      "link_a_relation_mismatch",
      evidence,
      issues,
    )
    let link_z_unk = ep_check_link_relation(
      lnk.z_relation,
      ep.z_relation,
      z_edges,
      "link_z_relation_mismatch",
      evidence,
      issues,
    )
    if hub_unk || participant_unk || link_a_unk || link_z_unk {
      has_unknown = true
    }
    if spec.expected_link_guard is Some((expected_guard, _)) &&
      ep_check_link_guard(lnk.guard_, expected_guard, evidence, issues) {
      has_unknown = true
    }
  }
  let identity = binding.bind(b => b.identity)
  let swap_guard_pair : (@model.FieldRef, @model.FieldRef)? = match
    (a_field, z_field) {
    (Some(af), Some(zf)) =>
      match
        (symmetry_field_ref(spec.hub, af), symmetry_field_ref(spec.hub, zf)) {
        (Some(af_ref), Some(zf_ref)) => Some((af_ref, zf_ref))
        _ => None
      }
    _ => None
  }
  let (a_cards, a_guards, a_side_unk) = ep_check_side(
    index,
    spec,
    ep,
    identity,
    a_edges,
    a_field,
    expected_hub_key_type,
    "a",
    observed_dir,
    None,
    evidence,
    issues,
  )
  if a_side_unk {
    has_unknown = true
  }
  let (z_cards, z_guards, z_side_unk) = ep_check_side(
    index, spec, ep, identity, z_edges, z_field, expected_hub_key_type, "z", observed_dir,
    swap_guard_pair, evidence, issues,
  )
  if z_side_unk {
    has_unknown = true
  }
  for ac in a_cards {
    for zc in z_cards {
      if ac != zc {
        issues.push("az_cardinality_mismatch")
      }
    }
  }
  for ag in a_guards {
    for zg in z_guards {
      if ag != zg {
        issues.push("az_guard_mismatch")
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
      "hub": hub.dataset_id,
      "a_relations": Json::array(
        a_edges.iter().map(e => Json::string(e.0.id.relation_id)).collect(),
      ),
      "z_relations": Json::array(
        z_edges.iter().map(e => Json::string(e.0.id.relation_id)).collect(),
      ),
      "link_direction": observed_dir.map_or(Json::null(), d => {
        Json::string(link_direction_tag(d))
      }),
      "issues": Json::array(sorted_issues.iter().map(Json::string).collect()),
    },
    coverage,
    evidence,
  )
}
