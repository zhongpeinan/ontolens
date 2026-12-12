///|
priv struct AzEdges {
  a : Array[@model.Relation]
  z : Array[@model.Relation]
  coverage : @model.Coverage
  evidence : Array[Evidence]
}

///|
fn az_spec(rule : Rule) -> AzSpec {
  match rule.kind {
    AzCoverage(spec) | AzParity(spec) => spec
    _ => abort("expected endpoint rule")
  }
}

///|
fn[T] az_append_fact(evidence : Array[Evidence], fact : @model.Fact[T]) -> Unit {
  for
    item in evidence_model(
      fact.at(),
      reason?=fact.reason().map(observation_reason),
    ) {
    evidence.push(item)
  }
}

///|
fn az_possible_owner(
  actual : @model.DatasetRef?,
  expected : @model.DatasetRef,
) -> Bool {
  actual is None || actual == Some(expected)
}

///|
fn az_edges(
  index : @index.SemanticIndex,
  spec : AzSpec,
  subject : @model.DatasetRef,
) -> AzEdges {
  let relations = index.relations()
  let inventory = relations.evidence
  let evidence = evidence_model(
    inventory.at,
    reason?=inventory.reason.map(observation_reason),
  )
  let a = []
  let z = []
  // Telora enumerates every published relation, while model coverage is partial.
  let mut coverage = if spec.scope is PublishedScope &&
    inventory.coverage is Partial &&
    inventory.reason is Some(Unsupported) &&
    index.validated_snapshot().as_snapshot().source.profile == telora_v1_profile {
    @model.Coverage::Complete
  } else {
    inventory.coverage
  }
  for relation in relations.items {
    let from = relation.from.value()
    let to = relation.to.value()
    let outgoing = az_possible_owner(from, spec.hub) &&
      az_possible_owner(to, subject)
    let incoming = az_possible_owner(from, subject) &&
      az_possible_owner(to, spec.hub)
    if !outgoing && !incoming {
      continue
    }
    let roles = []
    if outgoing {
      roles.push(relation.from_role)
    }
    if incoming {
      roles.push(relation.to_role)
    }
    let mut has_a = false
    let mut has_z = false
    for role in roles {
      match role.value() {
        Some(Some(value)) if value == spec.a_role || value == spec.z_role =>
          if from is Some(_) && to is Some(_) {
            az_append_fact(evidence, relation.from)
            az_append_fact(evidence, relation.to)
            az_append_fact(evidence, role)
            if value == spec.a_role {
              has_a = true
            } else {
              has_z = true
            }
          } else {
            coverage = Partial
            az_append_fact(evidence, relation.from)
            az_append_fact(evidence, relation.to)
            az_append_fact(evidence, role)
          }
        None => {
          coverage = Partial
          az_append_fact(evidence, relation.from)
          az_append_fact(evidence, relation.to)
          az_append_fact(evidence, role)
        }
        _ => ()
      }
    }
    if has_a {
      a.push(relation)
    }
    if has_z {
      z.push(relation)
    }
  }
  { a, z, coverage, evidence, }
}

///|
fn az_expected(spec : AzSpec, expected : Json) -> Json {
  if spec.scope is PublishedScope && expected is Object(fields) {
    fields["scope"] = "published"
  }
  expected
}

///|
fn eval_az_coverage(
  index : @index.SemanticIndex,
  rule : Rule,
  subject : @model.DatasetRef,
  _binding : Binding?,
) -> Finding {
  let spec = az_spec(rule)
  let edges = az_edges(index, spec, subject)
  let verdict = if !edges.a.is_empty() || !edges.z.is_empty() {
    Pass
  } else if edges.coverage is Complete {
    Fail
  } else {
    Unknown
  }
  make_finding(
    rule,
    Some(subject),
    verdict,
    az_expected(spec, {
      "hub": spec.hub.dataset_id,
      "endpoint_roles": [spec.a_role, spec.z_role],
      "minimum_endpoints": 1,
    }),
    {
      "a_count": Json::number(edges.a.length().to_double()),
      "z_count": Json::number(edges.z.length().to_double()),
    },
    edges.coverage,
    edges.evidence,
  )
}

///|
#derive(Eq)
priv struct EndpointSignature {
  from : @model.DatasetRef
  to : @model.DatasetRef
  from_cardinality : @model.Cardinality
  to_cardinality : @model.Cardinality
  from_role : String?
  to_role : String?
  key : @model.MatchKey
  guard_ : @model.Guard?
}

///|
fn az_swap_field(spec : AzSpec, field : @model.FieldRef) -> @model.FieldRef {
  for pair in spec.field_pairs {
    let (a, z) = pair
    if field == a {
      return z
    }
    if field == z {
      return a
    }
  }
  field
}

///|
fn az_swap_key(spec : AzSpec, key : @model.MatchKey) -> @model.MatchKey {
  match key {
    Eq(from~, to~) =>
      @model.MatchKey::eq(
        from=az_swap_field(spec, from),
        to=az_swap_field(spec, to),
      )
    And(inputs) =>
      @model.MatchKey::and_(
        inputs.iter().map(input => az_swap_key(spec, input)).collect(),
      ) catch {
        _ => abort("validated and key is nonempty")
      }
    Or(inputs) =>
      @model.MatchKey::or_(
        inputs.iter().map(input => az_swap_key(spec, input)).collect(),
      ) catch {
        _ => abort("validated or key is nonempty")
      }
    Prefer(primary~, fallback~) =>
      @model.MatchKey::prefer(
        primary=az_swap_key(spec, primary),
        fallback=az_swap_key(spec, fallback),
      )
    Opaque(_) => key
  }
}

///|
fn az_swap_guard(spec : AzSpec, guard_ : @model.Guard) -> @model.Guard {
  match guard_ {
    Comparison(operand~, operator~, input~) =>
      @model.Guard::comparison(
        operand=az_swap_field(spec, operand),
        operator~,
        input~,
      ) catch {
        _ => abort("validated guard operator is nonempty")
      }
    All(inputs) =>
      @model.Guard::all(
        inputs.iter().map(input => az_swap_guard(spec, input)).collect(),
      ) catch {
        _ => abort("validated all guard is nonempty")
      }
    Any(inputs) =>
      @model.Guard::any(
        inputs.iter().map(input => az_swap_guard(spec, input)).collect(),
      ) catch {
        _ => abort("validated any guard is nonempty")
      }
    Opaque(_) => guard_
  }
}

///|
fn az_swap_role(
  spec : AzSpec,
  dataset : @model.DatasetRef,
  role : String?,
) -> String? {
  if dataset != spec.hub {
    return role
  }
  if role == Some(spec.a_role) {
    return Some(spec.z_role)
  }
  if role == Some(spec.z_role) {
    return Some(spec.a_role)
  }
  role
}

///|
fn az_signature(
  spec : AzSpec,
  relation : @model.Relation,
  swapped : Bool,
  evidence : Array[Evidence],
) -> EndpointSignature? {
  az_append_fact(evidence, relation.from_cardinality)
  az_append_fact(evidence, relation.to_cardinality)
  az_append_fact(evidence, relation.from_role)
  az_append_fact(evidence, relation.to_role)
  az_append_fact(evidence, relation.key)
  relation.key
  .origins()
  .each(fn(_, paths) {
    for item in evidence_model(paths) {
      evidence.push(item)
    }
  })
  az_append_fact(evidence, relation.guard_)
  guard relation.from.value() is Some(from) &&
    relation.to.value() is Some(to) &&
    relation.from_cardinality.value() is Some(from_cardinality) &&
    relation.to_cardinality.value() is Some(to_cardinality) &&
    relation.from_role.value() is Some(from_role) &&
    relation.to_role.value() is Some(to_role) &&
    relation.key.value() is Some(key) &&
    relation.guard_.value() is Some(guard_) else {
    return None
  }
  if key.contains_opaque() {
    for item in evidence_model(relation.key.at(), reason="opaque_key") {
      evidence.push(item)
    }
    return None
  }
  if guard_ is Some(predicate) && predicate.contains_opaque() {
    for item in evidence_model(relation.guard_.at(), reason="opaque_guard") {
      evidence.push(item)
    }
    return None
  }
  if from_cardinality is Opaque(_) || to_cardinality is Opaque(_) {
    if from_cardinality is Opaque(_) {
      for
        item in evidence_model(
          relation.from_cardinality.at(),
          reason="opaque_cardinality",
        ) {
        evidence.push(item)
      }
    }
    if to_cardinality is Opaque(_) {
      for
        item in evidence_model(
          relation.to_cardinality.at(),
          reason="opaque_cardinality",
        ) {
        evidence.push(item)
      }
    }
    return None
  }
  Some({
    from,
    to,
    from_cardinality,
    to_cardinality,
    from_role: if swapped {
      az_swap_role(spec, from, from_role)
    } else {
      from_role
    },
    to_role: if swapped {
      az_swap_role(spec, to, to_role)
    } else {
      to_role
    },
    key: if swapped {
      az_swap_key(spec, key)
    } else {
      key
    },
    guard_: if swapped {
      guard_.map(predicate => az_swap_guard(spec, predicate))
    } else {
      guard_
    },
  })
}

///|
fn az_field_json(field : @model.FieldRef) -> Json {
  ["field", field.dataset_id, field.local_id]
}

///|
fn az_key_json(key : @model.MatchKey) -> Json {
  match key {
    Eq(from~, to~) =>
      { "op": "eq", "from": az_field_json(from), "to": az_field_json(to) }
    And(inputs) =>
      {
        "op": "and",
        "inputs": Json::array(inputs.iter().map(az_key_json).collect()),
      }
    Or(inputs) =>
      {
        "op": "or",
        "inputs": Json::array(inputs.iter().map(az_key_json).collect()),
      }
    Prefer(primary~, fallback~) =>
      {
        "op": "prefer",
        "primary": az_key_json(primary),
        "fallback": az_key_json(fallback),
      }
    Opaque(payload) =>
      {
        "op": "opaque",
        "profile": payload.profile,
        "raw": payload.raw.to_json(),
      }
  }
}

///|
fn az_cardinality_json(value : @model.Cardinality) -> Json {
  Json::string(
    match value {
      ZeroOrOne => "zero_or_one"
      One => "one"
      ZeroOrMore => "zero_or_more"
      OneOrMore => "one_or_more"
      Opaque(_) => "opaque"
    },
  )
}

///|
fn az_signature_json(signature : EndpointSignature) -> Json {
  {
    "from": ["dataset", signature.from.dataset_id],
    "to": ["dataset", signature.to.dataset_id],
    "from_role": signature.from_role.map_or(Json::null(), Json::string),
    "to_role": signature.to_role.map_or(Json::null(), Json::string),
    "from_cardinality": az_cardinality_json(signature.from_cardinality),
    "to_cardinality": az_cardinality_json(signature.to_cardinality),
    "key": az_key_json(signature.key),
    "guard": signature.guard_.map_or(Json::null(), predicate => {
      Json::string(@debug.to_string(predicate))
    }),
  }
}

///|
fn eval_az_parity(
  index : @index.SemanticIndex,
  rule : Rule,
  subject : @model.DatasetRef,
  _binding : Binding?,
) -> Finding {
  let spec = az_spec(rule)
  let edges = az_edges(index, spec, subject)
  let evidence = edges.evidence
  let expected = []
  let actual = []
  let mut coverage = edges.coverage
  for relation in edges.a {
    match az_signature(spec, relation, true, evidence) {
      Some(signature) => expected.push((relation.id, signature))
      None => coverage = Partial
    }
  }
  for relation in edges.z {
    match az_signature(spec, relation, false, evidence) {
      Some(signature) => actual.push((relation.id, signature))
      None => coverage = Partial
    }
  }
  // Consume each matching Z exactly once so equal parallel edges retain multiplicity.
  let matched = Array::make(actual.length(), false)
  let missing_z : Array[Json] = []
  for (id, signature) in expected {
    let match_index = for i, candidate in actual {
      if !matched[i] && candidate.1 == signature {
        break Some(i)
      }
    } nobreak {
      None
    }
    match match_index {
      Some(i) => matched[i] = true
      None =>
        missing_z.push({
          "a_relation": id.relation_id,
          "expected_z": az_signature_json(signature),
        })
    }
  }
  let extra_z : Array[Json] = []
  for i, item in actual {
    if !matched[i] {
      extra_z.push({
        "z_relation": item.0.relation_id,
        "actual_z": az_signature_json(item.1),
      })
    }
  }
  let verdict = if edges.coverage is Complete &&
    edges.a.length() != edges.z.length() {
    Fail
  } else if coverage is (Partial | Unavailable) {
    Unknown
  } else if missing_z.is_empty() && extra_z.is_empty() {
    Pass
  } else {
    Fail
  }
  make_finding(
    rule,
    Some(subject),
    verdict,
    az_expected(spec, {
      "hub": spec.hub.dataset_id,
      "a_role": spec.a_role,
      "z_role": spec.z_role,
      "missing_z": Json::array(missing_z),
    }),
    {
      "a_count": Json::number(edges.a.length().to_double()),
      "z_count": Json::number(edges.z.length().to_double()),
      "unmatched_z": Json::array(extra_z),
    },
    coverage,
    evidence,
  )
}
