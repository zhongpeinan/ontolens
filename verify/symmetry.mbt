///|
fn relation_inventory_coverage(
  index : @index.SemanticIndex,
  scope : AzScope,
) -> @model.Coverage {
  let inventory = index.relations().evidence
  // Telora enumerates every published relation, while model coverage is partial.
  if scope is PublishedScope &&
    inventory.coverage is Partial &&
    inventory.reason is Some(Unsupported) &&
    index.validated_snapshot().as_snapshot().source.profile == telora_v1_profile {
    @model.Coverage::Complete
  } else {
    inventory.coverage
  }
}

///|
fn symmetry_field_ref(
  dataset : @model.DatasetRef,
  local_id : String,
) -> @model.FieldRef? {
  Some(@model.FieldRef::new(dataset_id=dataset.dataset_id, local_id~)) catch {
    _ => None
  }
}

///|
fn symmetry_dimension_ref(
  dataset : @model.DatasetRef,
  local_id : String,
) -> @model.DimensionRef? {
  Some(@model.DimensionRef::new(dataset_id=dataset.dataset_id, local_id~)) catch {
    _ => None
  }
}

///|
fn symmetry_relation_ref(id : String) -> @model.RelationRef? {
  Some(@model.RelationRef::new(id)) catch {
    _ => None
  }
}

///|
fn symmetry_link_ref(id : String) -> @model.LinkRef? {
  Some(@model.LinkRef::new(id)) catch {
    _ => None
  }
}

///|
fn type_descriptor_label(desc : @model.TypeDescriptor) -> String {
  match desc {
    Nominal(name) => name
    Structured(payload) =>
      payload.profile + ":" + payload.raw.to_json().stringify()
  }
}

///|
fn link_direction_tag(direction : @model.LinkDirection) -> String {
  match direction {
    Undirected => "undirected"
    AToZ => "a_to_z"
    ZToA => "z_to_a"
    Bidirectional => "bidirectional"
    Opaque(_) => "opaque"
  }
}

///|
fn parse_contract_cardinality(raw : String) -> @model.Cardinality? {
  match raw {
    "zero_or_one" => Some(ZeroOrOne)
    "one" => Some(One)
    "zero_or_more" => Some(ZeroOrMore)
    "one_or_more" => Some(OneOrMore)
    _ => None
  }
}

///|
fn parse_contract_direction(raw : String) -> @model.LinkDirection? {
  match raw {
    "undirected" => Some(Undirected)
    "bidirectional" => Some(Bidirectional)
    "a_to_z" => Some(AToZ)
    "z_to_a" => Some(ZToA)
    _ => None
  }
}

///|
fn find_property_binding(binding : Binding?, role : String) -> PropertyBinding? {
  guard binding is Some(b) && b.properties is Some(props) else { return None }
  for prop in props {
    if prop.role == role {
      return Some(prop)
    }
  }
  None
}
