///|
fn expect_invalid_contract(
  text : String,
  expected_path : String,
  expected_code~ : String = "invalid_contract",
) -> Unit raise {
  guard parse_contract(text) is Invalid(diagnostics) else {
    fail("expected invalid contract at " + expected_path)
  }
  assert_eq(diagnostics[0].code, expected_code)
  assert_eq(diagnostics[0].path.raw, expected_path)
}

///|
fn symmetry_test_index(
  profile~ : String = "test",
  relations_coverage~ : String = "complete",
  relations_reason~ : String? = None,
) -> @index.SemanticIndex {
  let source =
    $|{"sha256":"0000000000000000000000000000000000000000000000000000000000000000","profile":"\{profile}","revision":null,"adapter":"test"}
  let partial_datasets =
    #|{"coverage":"partial","items":[],"reason":"omitted","at":[""]}
  let relations = match relations_reason {
    Some(reason) =>
      (
        $|{"coverage":"\{relations_coverage}","items":[],"reason":"\{reason}","at":["/relations"]}
      )
    None =>
      (
        $|{"coverage":"\{relations_coverage}","items":[],"at":["/relations"]}
      )
  }
  let links =
    #|{"coverage":"complete","items":[],"at":["/links"]}
  let fixture =
    $|{"format":"ontolens/model-ir","version":{"major":1,"minor":0},"requires":[],"source":\{source},"datasets":\{partial_datasets},"relations":\{relations},"links":\{links}}
  match @codec.decode_str(fixture) {
    Decoded(snapshot) => @index.SemanticIndex::new(snapshot)
    Failed(diagnostics) => abort(repr(diagnostics))
  }
}

///|
test "symmetry contract rejects unknown keys and invalid binding shapes with exact pointers" {
  expect_invalid_contract(
    (
      #|{"format":"ontolens.contract","version":1,"roles":[{"id":"dev","required_subjects":["network_device"],"bindings":[{"dataset":"network_device","identity":{"field":"id","extra":"bad"}}]}],"rules":[{"id":"r","role":"dev","kind":"device_identity"}]}
    ),
    "/roles/0/bindings/0/identity/extra",
  )
  expect_invalid_contract(
    (
      #|{"format":"ontolens.contract","version":1,"roles":[{"id":"dev","required_subjects":["network_device"],"bindings":[{"dataset":"network_device","properties":[{"role":"manufacturer","extra":"bad"}]}]}],"rules":[{"id":"r","role":"dev","kind":"device_property","property_role":"manufacturer"}]}
    ),
    "/roles/0/bindings/0/properties/0/extra",
  )
  expect_invalid_contract(
    (
      #|{"format":"ontolens.contract","version":1,"roles":[{"id":"dev","required_subjects":["network_device"],"bindings":[{"dataset":"network_device","properties":[{"role":"manufacturer","dimension":"a"},{"role":"manufacturer","dimension":"b"}]}]}],"rules":[{"id":"r","role":"dev","kind":"device_property","property_role":"manufacturer"}]}
    ),
    "/roles/0/bindings/0/properties/1/role",
  )
  expect_invalid_contract(
    (
      #|{"format":"ontolens.contract","version":1,"roles":[{"id":"dev","required_subjects":["network_device"],"bindings":[{"dataset":"network_device","properties":[{"role":""}]}]}],"rules":[{"id":"r","role":"dev","kind":"device_property","property_role":"manufacturer"}]}
    ),
    "/roles/0/bindings/0/properties/0/role",
  )
  expect_invalid_contract(
    (
      #|{"format":"ontolens.contract","version":1,"roles":[{"id":"dev","required_subjects":["storage_device"],"bindings":[{"dataset":"storage_device","extensions":[""]}]}],"rules":[{"id":"r","role":"dev","kind":"device_identity"}]}
    ),
    "/roles/0/bindings/0/extensions/0",
  )
  expect_invalid_contract(
    (
      #|{"format":"ontolens.contract","version":1,"roles":[{"id":"dev","required_subjects":["storage_device"],"bindings":[{"dataset":"storage_device","extensions":["storage_pool","storage_pool"]}]}],"rules":[{"id":"r","role":"dev","kind":"device_identity"}]}
    ),
    "/roles/0/bindings/0/extensions/1",
  )
  expect_invalid_contract(
    (
      #|{"format":"ontolens.contract","version":1,"roles":[{"id":"dev","required_subjects":["network_device"],"bindings":[{"dataset":"network_device","endpoints":{"a_role":"a_device","z_role":"a_device"}}]}],"rules":[{"id":"r","role":"dev","kind":"endpoint_binding","hub":"physical_link"}]}
    ),
    "/roles/0/bindings/0/endpoints/z_role",
  )
  expect_invalid_contract(
    (
      #|{"format":"ontolens.contract","version":1,"roles":[{"id":"dev","required_subjects":["network_device"],"bindings":[{"dataset":"network_device","endpoints":{"a_role":"a_device","z_role":"z_device","a_field":"same","z_field":"same"}}]}],"rules":[{"id":"r","role":"dev","kind":"endpoint_binding","hub":"physical_link"}]}
    ),
    "/roles/0/bindings/0/endpoints/z_field",
  )
  expect_invalid_contract(
    (
      #|{"format":"ontolens.contract","version":1,"roles":[{"id":"dev","required_subjects":["network_device"],"bindings":[{"dataset":"network_device","endpoints":{"a_role":"a_device","z_role":"z_device","extra":"bad"}}]}],"rules":[{"id":"r","role":"dev","kind":"endpoint_binding","hub":"physical_link"}]}
    ),
    "/roles/0/bindings/0/endpoints/extra",
  )
}

///|
test "symmetry rules reject unknown keys, invalid arity, invalid enums, and template mismatches" {
  expect_invalid_contract(
    (
      #|{"format":"ontolens.contract","version":1,"roles":[{"id":"dev","required_subjects":["network_device"]}],"rules":[{"id":"r","role":"dev","kind":"device_identity","extra":1}]}
    ),
    "/rules/0/extra",
  )
  expect_invalid_contract(
    (
      #|{"format":"ontolens.contract","version":1,"roles":[{"id":"dev","required_subjects":["network_device"]}],"rules":[{"id":"r","role":"dev","kind":"device_identity","expected_key_arity":0}]}
    ),
    "/rules/0/expected_key_arity",
  )
  expect_invalid_contract(
    (
      #|{"format":"ontolens.contract","version":1,"roles":[{"id":"dev","required_subjects":["network_device"]}],"rules":[{"id":"r","role":"dev","kind":"device_identity","expected_key_arity":1.5}]}
    ),
    "/rules/0/expected_key_arity",
  )
  expect_invalid_contract(
    (
      #|{"format":"ontolens.contract","version":1,"roles":[{"id":"dev","required_subjects":["network_device"]}],"rules":[{"id":"r","role":"dev","kind":"device_identity","expected_key_arity":1.0000000000000001}]}
    ),
    "/rules/0/expected_key_arity",
    expected_code="lossy_number",
  )
  expect_invalid_contract(
    (
      #|{"format":"ontolens.contract","version":1,"roles":[{"id":"dev","required_subjects":["network_device"]}],"rules":[{"id":"r","role":"dev","kind":"device_property","property_role":"manufacturer","extra":true}]}
    ),
    "/rules/0/extra",
  )
  expect_invalid_contract(
    (
      #|{"format":"ontolens.contract","version":1,"roles":[{"id":"dev","required_subjects":["network_device"]}],"rules":[{"id":"r","role":"dev","kind":"endpoint_binding","hub":"physical_link","expected_hub_cardinality":"many"}]}
    ),
    "/rules/0/expected_hub_cardinality",
  )
  expect_invalid_contract(
    (
      #|{"format":"ontolens.contract","version":1,"roles":[{"id":"dev","required_subjects":["network_device"]}],"rules":[{"id":"r","role":"dev","kind":"endpoint_binding","hub":"physical_link","expected_direction":"sideways"}]}
    ),
    "/rules/0/expected_direction",
  )
  expect_invalid_contract(
    (
      #|{"format":"ontolens.contract","version":1,"roles":[{"id":"dev","required_subjects":["network_device"]}],"rules":[{"id":"r","role":"dev","kind":"attached_equivalence","hub":"physical_link","unknown_flag":true}]}
    ),
    "/rules/0/unknown_flag",
  )
  expect_invalid_contract(
    (
      #|{"format":"ontolens.contract","version":1,"roles":[{"id":"dev","required_subjects":["network_device"]}],"rules":[{"id":"r","role":"dev","kind":"query_substitution","template":"unknown_tpl"}]}
    ),
    "/rules/0/template",
  )
  expect_invalid_contract(
    (
      #|{"format":"ontolens.contract","version":1,"roles":[{"id":"dev","required_subjects":["network_device"]}],"rules":[{"id":"r","role":"dev","kind":"query_substitution","template":"group_by_property"}]}
    ),
    "/rules/0/property_role",
  )
  expect_invalid_contract(
    (
      #|{"format":"ontolens.contract","version":1,"roles":[{"id":"dev","required_subjects":["network_device"]}],"rules":[{"id":"r","role":"dev","kind":"query_substitution","template":"group_by_property","property_role":"manufacturer","hub":"physical_link"}]}
    ),
    "/rules/0/hub",
  )
  expect_invalid_contract(
    (
      #|{"format":"ontolens.contract","version":1,"roles":[{"id":"dev","required_subjects":["network_device"]}],"rules":[{"id":"r","role":"dev","kind":"query_substitution","template":"group_by_property","property_role":"manufacturer","scope":"published"}]}
    ),
    "/rules/0/scope",
  )
  expect_invalid_contract(
    (
      #|{"format":"ontolens.contract","version":1,"roles":[{"id":"dev","required_subjects":["network_device"]}],"rules":[{"id":"r","role":"dev","kind":"query_substitution","template":"group_by_property","property_role":"manufacturer","require_attached":false}]}
    ),
    "/rules/0/require_attached",
  )
  expect_invalid_contract(
    (
      #|{"format":"ontolens.contract","version":1,"roles":[{"id":"dev","required_subjects":["network_device"]}],"rules":[{"id":"r","role":"dev","kind":"query_substitution","template":"group_by_property","property_role":"manufacturer","expected_direction":"bidirectional"}]}
    ),
    "/rules/0/expected_direction",
  )
  expect_invalid_contract(
    (
      #|{"format":"ontolens.contract","version":1,"roles":[{"id":"dev","required_subjects":["network_device"]}],"rules":[{"id":"r","role":"dev","kind":"query_substitution","template":"incident_links"}]}
    ),
    "/rules/0/hub",
  )
  expect_invalid_contract(
    (
      #|{"format":"ontolens.contract","version":1,"roles":[{"id":"dev","required_subjects":["network_device"]}],"rules":[{"id":"r","role":"dev","kind":"query_substitution","template":"incident_links","hub":"physical_link","property_role":"manufacturer"}]}
    ),
    "/rules/0/property_role",
  )
  expect_invalid_contract(
    (
      #|{"format":"ontolens.contract","version":1,"roles":[{"id":"dev","required_subjects":["network_device"]}],"rules":[{"id":"r","role":"dev","kind":"query_substitution","template":"incident_links","hub":"physical_link","expected_output_type":"Text"}]}
    ),
    "/rules/0/expected_output_type",
  )
  expect_invalid_contract(
    (
      #|{"format":"ontolens.contract","version":1,"roles":[{"id":"dev","required_subjects":["network_device"]}],"rules":[{"id":"r","role":"dev","kind":"query_substitution","template":"incident_links","hub":"physical_link","required_operators":["Eq"]}]}
    ),
    "/rules/0/required_operators",
  )
}

///|
test "symmetry contract defaults and backward compatibility" {
  let text =
    #|{
    #|  "format": "ontolens.contract",
    #|  "version": 1,
    #|  "roles": [
    #|    {
    #|      "id": "devices",
    #|      "required_subjects": ["network_device", "port"],
    #|      "exclusions": ["port"],
    #|      "bindings": [
    #|        {
    #|          "dataset": "network_device",
    #|          "vendor_dimension": "device_manufacturer",
    #|          "identity": {"field": "id"},
    #|          "properties": [{"role": "manufacturer", "dimension": "device_manufacturer"}],
    #|          "endpoints": {"a_role": "a_device", "z_role": "z_device"}
    #|        }
    #|      ]
    #|    }
    #|  ],
    #|  "rules": [
    #|    {"id": "01_identity", "role": "devices", "kind": "device_identity"},
    #|    {"id": "02_prop_no_unit", "role": "devices", "kind": "device_property", "property_role": "manufacturer"},
    #|    {"id": "03_prop_with_unit", "role": "devices", "kind": "device_property", "property_role": "manufacturer", "expected_unit": "ms"},
    #|    {"id": "04_endpoint", "role": "devices", "kind": "endpoint_binding", "hub": "physical_link"},
    #|    {"id": "05_attached", "role": "devices", "kind": "attached_equivalence", "hub": "physical_link"},
    #|    {"id": "06_query_prop", "role": "devices", "kind": "query_substitution", "template": "group_by_property", "property_role": "manufacturer"},
    #|    {"id": "07_query_links", "role": "devices", "kind": "query_substitution", "template": "incident_links", "hub": "physical_link"},
    #|    {"id": "08_legacy_vendor", "role": "devices", "kind": "vendor_groupable"}
    #|  ]
    #|}
  guard parse_contract(text) is Parsed(contract) else {
    fail("expected valid symmetry contract")
  }
  assert_eq(contract.rules.length(), 8)
  for rule in contract.rules {
    assert_true(rule.required)
  }
  guard contract.rules[0].kind is DeviceIdentity(id_spec) else {
    fail("expected DeviceIdentity")
  }
  assert_eq(id_spec.expected_key_arity, 1)
  assert_true(id_spec.require_non_null)
  assert_true(id_spec.require_subject_anchor)
  assert_false(id_spec.require_filter_dimension)
  assert_false(id_spec.enforce_canonical_name)
  guard contract.rules[1].kind is DeviceProperty(prop_no_unit) else {
    fail("expected DeviceProperty")
  }
  assert_false(prop_no_unit.check_unit)
  assert_true(prop_no_unit.allow_conversion)
  assert_false(prop_no_unit.require_groupable)
  assert_false(prop_no_unit.require_filterable)
  assert_false(prop_no_unit.require_projectable)
  assert_false(prop_no_unit.enforce_canonical_name)
  guard contract.rules[2].kind is DeviceProperty(prop_with_unit) else {
    fail("expected DeviceProperty with unit")
  }
  assert_true(prop_with_unit.check_unit)
  guard contract.rules[3].kind is EndpointBinding(ep_spec) else {
    fail("expected EndpointBinding")
  }
  assert_true(ep_spec.scope is ModelScope)
  assert_false(ep_spec.allow_reverse_orientation)
  guard contract.rules[4].kind is AttachedEquivalence(att_spec) else {
    fail("expected AttachedEquivalence")
  }
  assert_true(att_spec.scope is ModelScope)
  assert_true(att_spec.forbid_duplicate_branches)
  assert_true(att_spec.require_reversible_for_flip)
  guard contract.rules[6].kind
    is QuerySubstitution(
      { template: IncidentLinks(scope~, require_attached~, ..), },
    ) else {
    fail("expected IncidentLinks")
  }
  assert_true(scope is ModelScope)
  assert_true(require_attached)
  let net_ref = @model.DatasetRef::new("network_device")
  let net_binding = contract.roles["devices"].bindings[net_ref]
  assert_false(net_binding.endpoints.unwrap().reversible)
}

///|
test "missing participant fails with missing_binding, port exclusion yields not_applicable, empty role fails" {
  let text =
    #|{
    #|  "format": "ontolens.contract",
    #|  "version": 1,
    #|  "roles": [
    #|    {
    #|      "id": "devices",
    #|      "required_subjects": ["network_device", "source_FCSwitchDevice", "port"],
    #|      "exclusions": ["port"],
    #|      "bindings": [
    #|        {"dataset": "network_device", "vendor_dimension": "device_manufacturer"}
    #|      ]
    #|    },
    #|    {
    #|      "id": "only_port",
    #|      "required_subjects": ["port"],
    #|      "exclusions": ["port"]
    #|    }
    #|  ],
    #|  "rules": [
    #|    {"id": "a_vendor", "role": "devices", "kind": "vendor_groupable"},
    #|    {"id": "b_empty", "role": "only_port", "kind": "vendor_groupable"}
    #|  ]
    #|}
  guard parse_contract(text) is Parsed(contract) else {
    fail("expected valid contract")
  }
  let findings = evaluate(symmetry_test_index(), contract)
  assert_eq(findings.length(), 5)
  // a_vendor / network_device -> Unknown (partial dataset listing)
  assert_eq(findings[0].rule, "a_vendor")
  assert_eq(findings[0].subject.unwrap().dataset_id, "network_device")
  assert_eq(findings[0].verdict, Unknown)
  assert_true(findings[0].required)
  // a_vendor / port -> NotApplicable
  assert_eq(findings[1].rule, "a_vendor")
  assert_eq(findings[1].subject.unwrap().dataset_id, "port")
  assert_eq(findings[1].verdict, NotApplicable)
  // a_vendor / source_FCSwitchDevice -> Fail (missing_binding)
  assert_eq(findings[2].rule, "a_vendor")
  assert_eq(findings[2].subject.unwrap().dataset_id, "source_FCSwitchDevice")
  assert_eq(findings[2].verdict, Fail)
  assert_true(findings[2].observed is { "status": "missing_binding", .. })
  // b_empty / None -> Fail (empty_effective_role), then port -> NotApplicable
  assert_eq(findings[3].rule, "b_empty")
  assert_true(findings[3].subject is None)
  assert_eq(findings[3].verdict, Fail)
  assert_eq(findings[4].rule, "b_empty")
  assert_eq(findings[4].subject.unwrap().dataset_id, "port")
  assert_eq(findings[4].verdict, NotApplicable)
}

///|
fn wb_cardinality_tag(cardinality : @model.Cardinality) -> String {
  match cardinality {
    ZeroOrOne => "zero_or_one"
    One => "one"
    ZeroOrMore => "zero_or_more"
    OneOrMore => "one_or_more"
    Opaque(_) => "opaque"
  }
}

///|
fn wb_project_common_properties(
  binding : Binding,
  required_roles : @model.TokenSet,
) -> Array[(String, PropertyBinding)] {
  let out : Array[(String, PropertyBinding)] = []
  guard binding.properties is Some(props) else { return out }
  for prop in props {
    if binding.extensions is Some(ext) && ext.contains(prop.role) {
      continue
    }
    if required_roles.contains(prop.role) {
      out.push((prop.role, prop))
    }
  }
  out.sort_by(fn(a, b) { @model.compare_utf8(a.0, b.0) })
  out
}

///|
fn wb_projected_property_roles(binding : Binding) -> @model.TokenSet {
  guard binding.properties is Some(props) else {
    return @model.TokenSet::empty()
  }
  let roles : Array[String] = []
  for prop in props {
    if binding.extensions is Some(ext) && ext.contains(prop.role) {
      continue
    }
    roles.push(prop.role)
  }
  @model.TokenSet::new(roles) catch {
    _ => @model.TokenSet::empty()
  }
}

///|
#derive(Eq, @debug.Debug)
priv struct WbMemberPair {
  source : String
  target : String
}

///|
#derive(Eq, @debug.Debug)
priv struct WbBindingCorrespondence {
  identity_field : WbMemberPair?
  property_fields : Array[(String, WbMemberPair)]
  property_dimensions : Array[(String, WbMemberPair)]
  a_role : WbMemberPair?
  z_role : WbMemberPair?
  a_field : WbMemberPair?
  z_field : WbMemberPair?
}

///|
fn wb_binding_correspondence(
  source : Binding,
  target : Binding,
) -> WbBindingCorrespondence {
  let identity_field = match (source.identity, target.identity) {
    (Some(s), Some(t)) => Some({ source: s.field, target: t.field, })
    _ => None
  }
  let property_fields : Array[(String, WbMemberPair)] = []
  let property_dimensions : Array[(String, WbMemberPair)] = []
  if source.properties is Some(s_props) {
    for s_prop in s_props {
      if source.extensions is Some(ext) && ext.contains(s_prop.role) {
        continue
      }
      if find_property_binding(Some(target), s_prop.role) is Some(t_prop) {
        if target.extensions is Some(ext) && ext.contains(t_prop.role) {
          continue
        }
        if s_prop.field is Some(sf) && t_prop.field is Some(tf) {
          property_fields.push((s_prop.role, { source: sf, target: tf, }))
        }
        if s_prop.dimension is Some(sd) && t_prop.dimension is Some(td) {
          property_dimensions.push((s_prop.role, { source: sd, target: td, }))
        }
      }
    }
  }
  property_fields.sort_by(fn(a, b) { @model.compare_utf8(a.0, b.0) })
  property_dimensions.sort_by(fn(a, b) { @model.compare_utf8(a.0, b.0) })
  let (a_role, z_role, a_field, z_field) = match
    (source.endpoints, target.endpoints) {
    (Some(s), Some(t)) =>
      (
        Some({ source: s.a_role, target: t.a_role, }),
        Some({ source: s.z_role, target: t.z_role, }),
        match (s.a_field, t.a_field) {
          (Some(sf), Some(tf)) => Some({ source: sf, target: tf, })
          _ => None
        },
        match (s.z_field, t.z_field) {
          (Some(sf), Some(tf)) => Some({ source: sf, target: tf, })
          _ => None
        },
      )
    _ => (None, None, None, None)
  }
  {
    identity_field,
    property_fields,
    property_dimensions,
    a_role,
    z_role,
    a_field,
    z_field,
  }
}

///|
fn wb_compose_member_pair(
  first : WbMemberPair?,
  second : WbMemberPair?,
) -> (Bool, WbMemberPair?) {
  match (first, second) {
    (None, None) => (true, None)
    (Some(a), Some(b)) if a.target == b.source =>
      (true, Some({ source: a.source, target: b.target, }))
    _ => (false, None)
  }
}

///|
fn wb_compose_member_pair_list(
  first : Array[(String, WbMemberPair)],
  second : Array[(String, WbMemberPair)],
) -> Array[(String, WbMemberPair)]? {
  if first.length() != second.length() {
    return None
  }
  let out : Array[(String, WbMemberPair)] = []
  for i in 0..<first.length() {
    let (role_a, pair_a) = first[i]
    let (role_b, pair_b) = second[i]
    if role_a != role_b || pair_a.target != pair_b.source {
      return None
    }
    out.push((role_a, { source: pair_a.source, target: pair_b.target, }))
  }
  Some(out)
}

///|
fn wb_compose_bindings(
  first : WbBindingCorrespondence,
  second : WbBindingCorrespondence,
) -> WbBindingCorrespondence? {
  let (ok_id, identity_field) = wb_compose_member_pair(
    first.identity_field,
    second.identity_field,
  )
  let (ok_a_role, a_role) = wb_compose_member_pair(first.a_role, second.a_role)
  let (ok_z_role, z_role) = wb_compose_member_pair(first.z_role, second.z_role)
  let (ok_a_field, a_field) = wb_compose_member_pair(
    first.a_field,
    second.a_field,
  )
  let (ok_z_field, z_field) = wb_compose_member_pair(
    first.z_field,
    second.z_field,
  )
  guard ok_id && ok_a_role && ok_z_role && ok_a_field && ok_z_field else {
    return None
  }
  guard wb_compose_member_pair_list(
      first.property_fields,
      second.property_fields,
    )
    is Some(property_fields) else {
    return None
  }
  guard wb_compose_member_pair_list(
      first.property_dimensions,
      second.property_dimensions,
    )
    is Some(property_dimensions) else {
    return None
  }
  Some({
    identity_field,
    property_fields,
    property_dimensions,
    a_role,
    z_role,
    a_field,
    z_field,
  })
}

///|
#derive(Eq, @debug.Debug)
priv struct WbProjectedEndpoint {
  family : @model.DatasetRef
  hub : @model.DatasetRef
  a_role : String
  z_role : String
  a_field : String?
  z_field : String?
  hub_key_type : String?
  a_cardinality : @model.Cardinality
  z_cardinality : @model.Cardinality
  direction : @model.LinkDirection
}

///|
fn wb_project_endpoint(
  family : @model.DatasetRef,
  hub : @model.DatasetRef,
  binding : EndpointBinding,
  a_cardinality : @model.Cardinality,
  z_cardinality : @model.Cardinality,
  direction : @model.LinkDirection,
) -> WbProjectedEndpoint {
  {
    family,
    hub: binding.hub.unwrap_or(hub),
    a_role: binding.a_role,
    z_role: binding.z_role,
    a_field: binding.a_field,
    z_field: binding.z_field,
    hub_key_type: binding.hub_key_type,
    a_cardinality,
    z_cardinality,
    direction,
  }
}

///|
fn wb_swap_link_direction(
  direction : @model.LinkDirection,
) -> @model.LinkDirection {
  match direction {
    AToZ => ZToA
    ZToA => AToZ
    Undirected | Bidirectional | Opaque(_) => direction
  }
}

///|
fn wb_swap_projected_endpoint(
  endpoint : WbProjectedEndpoint,
) -> WbProjectedEndpoint {
  {
    ..endpoint,
    a_role: endpoint.z_role,
    z_role: endpoint.a_role,
    a_field: endpoint.z_field,
    z_field: endpoint.a_field,
    a_cardinality: endpoint.z_cardinality,
    z_cardinality: endpoint.a_cardinality,
    direction: wb_swap_link_direction(endpoint.direction),
  }
}

///|
fn wb_translate_endpoint_token(
  token : String,
  from_a : String,
  from_z : String,
  to_a : String,
  to_z : String,
) -> String {
  if token == from_a {
    to_a
  } else if token == from_z {
    to_z
  } else {
    token
  }
}

///|
fn wb_translate_optional_endpoint_field(
  field : String?,
  from_a : String?,
  from_z : String?,
  to_a : String?,
  to_z : String?,
) -> String? {
  match field {
    None => None
    Some(value) =>
      if from_a is Some(fa) && value == fa {
        to_a
      } else if from_z is Some(fz) && value == fz {
        to_z
      } else {
        Some(value)
      }
  }
}

///|
fn wb_rebind_projected_endpoint(
  endpoint : WbProjectedEndpoint,
  from_binding : EndpointBinding,
  to_family : @model.DatasetRef,
  to_binding : EndpointBinding,
) -> WbProjectedEndpoint {
  {
    ..endpoint,
    family: to_family,
    hub: to_binding.hub.unwrap_or(endpoint.hub),
    a_role: wb_translate_endpoint_token(
      endpoint.a_role,
      from_binding.a_role,
      from_binding.z_role,
      to_binding.a_role,
      to_binding.z_role,
    ),
    z_role: wb_translate_endpoint_token(
      endpoint.z_role,
      from_binding.a_role,
      from_binding.z_role,
      to_binding.a_role,
      to_binding.z_role,
    ),
    a_field: wb_translate_optional_endpoint_field(
      endpoint.a_field,
      from_binding.a_field,
      from_binding.z_field,
      to_binding.a_field,
      to_binding.z_field,
    ),
    z_field: wb_translate_optional_endpoint_field(
      endpoint.z_field,
      from_binding.a_field,
      from_binding.z_field,
      to_binding.a_field,
      to_binding.z_field,
    ),
    hub_key_type: match to_binding.hub_key_type {
      Some(t) => Some(t)
      None => endpoint.hub_key_type
    },
  }
}

///|
test "extensions such as storage_pool are accepted and excluded from common property projection" {
  let text =
    #|{
    #|  "format": "ontolens.contract",
    #|  "version": 1,
    #|  "roles": [
    #|    {
    #|      "id": "devices",
    #|      "required_subjects": ["storage_device"],
    #|      "bindings": [
    #|        {
    #|          "dataset": "storage_device",
    #|          "properties": [
    #|            {"role": "manufacturer", "field": "vendor", "dimension": "manufacturer"},
    #|            {"role": "storage_pool", "field": "pool_id", "dimension": "storage_pool"}
    #|          ],
    #|          "extensions": ["storage_pool"]
    #|        }
    #|      ]
    #|    }
    #|  ],
    #|  "rules": [
    #|    {"id": "prop", "role": "devices", "kind": "device_property", "property_role": "manufacturer"}
    #|  ]
    #|}
  guard parse_contract(text) is Parsed(contract) else {
    fail("expected valid contract with extensions")
  }
  let storage = @model.DatasetRef::new("storage_device")
  let binding = contract.roles["devices"].bindings[storage]
  assert_true(binding.extensions is Some(ext) && ext.contains("storage_pool"))
  let common_roles = wb_projected_property_roles(binding)
  assert_true(common_roles.contains("manufacturer"))
  assert_false(common_roles.contains("storage_pool"))
  let required = @model.TokenSet::new(["manufacturer", "storage_pool"])
  let projected = wb_project_common_properties(binding, required)
  assert_eq(projected.length(), 1)
  assert_eq(projected[0].0, "manufacturer")
  assert_true(find_property_binding(Some(binding), "manufacturer") is Some(_))
  assert_true(find_property_binding(Some(binding), "storage_pool") is Some(_))
}

///|
test "permutation identity, transitive composition, and S2 x S5 commutation" {
  let text =
    #|{
    #|  "format": "ontolens.contract",
    #|  "version": 1,
    #|  "roles": [
    #|    {
    #|      "id": "five_families",
    #|      "required_subjects": [
    #|        "network_device",
    #|        "pon_device",
    #|        "source_FCSwitchDevice",
    #|        "storage_device",
    #|        "server_device"
    #|      ],
    #|      "bindings": [
    #|        {
    #|          "dataset": "network_device",
    #|          "identity": {"field": "id"},
    #|          "properties": [{"role": "manufacturer", "field": "vendor", "dimension": "device_manufacturer"}],
    #|          "endpoints": {"hub": "physical_link", "a_role": "a_device", "z_role": "z_device", "a_field": "a_ne_res_id", "z_field": "z_ne_res_id", "hub_key_type": "NeResId"}
    #|        },
    #|        {
    #|          "dataset": "pon_device",
    #|          "identity": {"field": "id"},
    #|          "properties": [{"role": "manufacturer", "field": "vendor", "dimension": "pon_vendor"}],
    #|          "endpoints": {"hub": "physical_link", "a_role": "a_pon", "z_role": "z_pon", "a_field": "a_ne_res_id", "z_field": "z_ne_res_id", "hub_key_type": "NeResId"}
    #|        },
    #|        {
    #|          "dataset": "source_FCSwitchDevice",
    #|          "identity": {"field": "raw_id"},
    #|          "properties": [{"role": "manufacturer", "field": "vendor", "dimension": "manufacturer"}],
    #|          "endpoints": {"hub": "physical_link", "a_role": "fc_a_reference", "z_role": "fc_z_reference", "a_field": "a_ne_res_id", "z_field": "z_ne_res_id", "hub_key_type": "NeResId"}
    #|        },
    #|        {
    #|          "dataset": "storage_device",
    #|          "identity": {"field": "id"},
    #|          "properties": [
    #|            {"role": "manufacturer", "field": "vendor", "dimension": "storage_vendor"},
    #|            {"role": "storage_pool", "field": "pool_id", "dimension": "storage_pool"}
    #|          ],
    #|          "endpoints": {"hub": "physical_link", "a_role": "a_storage", "z_role": "z_storage", "a_field": "a_ne_res_id", "z_field": "z_ne_res_id", "hub_key_type": "NeResId"},
    #|          "extensions": ["storage_pool"]
    #|        },
    #|        {
    #|          "dataset": "server_device",
    #|          "identity": {"field": "id"},
    #|          "properties": [{"role": "manufacturer", "field": "vendor", "dimension": "server_vendor"}],
    #|          "endpoints": {"hub": "physical_link", "a_role": "a_server", "z_role": "z_server", "a_field": "a_ne_res_id", "z_field": "z_ne_res_id", "hub_key_type": "NeResId"}
    #|        }
    #|      ]
    #|    }
    #|  ],
    #|  "rules": [
    #|    {"id": "ep", "role": "five_families", "kind": "endpoint_binding", "hub": "physical_link"}
    #|  ]
    #|}
  guard parse_contract(text) is Parsed(contract) else {
    fail("expected valid five-family contract")
  }
  let bindings = contract.roles["five_families"].bindings
  let d1 = @model.DatasetRef::new("network_device")
  let d2 = @model.DatasetRef::new("pon_device")
  let d3 = @model.DatasetRef::new("source_FCSwitchDevice")
  let d4 = @model.DatasetRef::new("storage_device")
  let d5 = @model.DatasetRef::new("server_device")
  let hub = @model.DatasetRef::new("physical_link")
  let b1 = bindings[d1]
  let b2 = bindings[d2]
  let b3 = bindings[d3]
  let c11 = wb_binding_correspondence(b1, b1)
  let c12 = wb_binding_correspondence(b1, b2)
  let c22 = wb_binding_correspondence(b2, b2)
  let c23 = wb_binding_correspondence(b2, b3)
  let c13 = wb_binding_correspondence(b1, b3)
  // Identity and transitive composition: d1 -> d2 -> d3 == d1 -> d3
  assert_eq(wb_compose_bindings(c11, c12), Some(c12))
  assert_eq(wb_compose_bindings(c12, c22), Some(c12))
  assert_eq(wb_compose_bindings(c12, c23), Some(c13))
  // Mismatched intermediate fails composition
  assert_eq(wb_compose_bindings(c12, c13), None)
  // S2 x S5 commutation: tau(pi(e)) == pi(tau(e))
  let families = [d1, d2, d3, d4, d5]
  for direction in [@model.LinkDirection::Bidirectional, AToZ] {
    let e1 = wb_project_endpoint(
      d1,
      hub,
      b1.endpoints.unwrap(),
      One,
      ZeroOrMore,
      direction,
    )
    assert_eq(wb_swap_projected_endpoint(wb_swap_projected_endpoint(e1)), e1)
    for target in families {
      let bt = bindings[target].endpoints.unwrap()
      let pi_then_tau = wb_swap_projected_endpoint(
        wb_rebind_projected_endpoint(e1, b1.endpoints.unwrap(), target, bt),
      )
      let tau_then_pi = wb_rebind_projected_endpoint(
        wb_swap_projected_endpoint(e1),
        b1.endpoints.unwrap(),
        target,
        bt,
      )
      assert_eq(pi_then_tau, tau_then_pi)
    }
    // Transitive endpoint rebinding d1 -> d2 -> d3 == d1 -> d3
    let ep2 = wb_rebind_projected_endpoint(
      e1,
      b1.endpoints.unwrap(),
      d2,
      b2.endpoints.unwrap(),
    )
    let ep23 = wb_rebind_projected_endpoint(
      ep2,
      b2.endpoints.unwrap(),
      d3,
      b3.endpoints.unwrap(),
    )
    let ep13 = wb_rebind_projected_endpoint(
      e1,
      b1.endpoints.unwrap(),
      d3,
      b3.endpoints.unwrap(),
    )
    assert_eq(ep23, ep13)
  }
}

///|
test "symmetry shared helpers handle telora published scope, refs, and labels" {
  let telora_partial = symmetry_test_index(
    profile=telora_v1_profile,
    relations_coverage="partial",
    relations_reason=Some("unsupported"),
  )
  assert_eq(relation_inventory_coverage(telora_partial, ModelScope), Partial)
  assert_eq(
    relation_inventory_coverage(telora_partial, PublishedScope),
    Complete,
  )
  let telora_omitted = symmetry_test_index(
    profile=telora_v1_profile,
    relations_coverage="partial",
    relations_reason=Some("omitted"),
  )
  assert_eq(
    relation_inventory_coverage(telora_omitted, PublishedScope),
    Partial,
  )
  let other_partial = symmetry_test_index(
    profile="other",
    relations_coverage="partial",
    relations_reason=Some("unsupported"),
  )
  assert_eq(relation_inventory_coverage(other_partial, PublishedScope), Partial)
  let ds = @model.DatasetRef::new("network_device")
  assert_true(symmetry_field_ref(ds, "id") is Some(_))
  assert_true(symmetry_field_ref(ds, "") is None)
  assert_true(symmetry_dimension_ref(ds, "vendor") is Some(_))
  assert_true(symmetry_dimension_ref(ds, "") is None)
  assert_true(symmetry_relation_ref("rel_1") is Some(_))
  assert_true(symmetry_relation_ref("") is None)
  assert_true(symmetry_link_ref("link_1") is Some(_))
  assert_true(symmetry_link_ref("") is None)
  assert_eq(
    type_descriptor_label(@model.TypeDescriptor::nominal("FcSwitchById")),
    "FcSwitchById",
  )
  assert_eq(link_direction_tag(Undirected), "undirected")
  assert_eq(link_direction_tag(Bidirectional), "bidirectional")
  assert_eq(link_direction_tag(AToZ), "a_to_z")
  assert_eq(link_direction_tag(ZToA), "z_to_a")
  assert_eq(wb_cardinality_tag(ZeroOrOne), "zero_or_one")
  assert_eq(wb_cardinality_tag(One), "one")
  assert_eq(wb_cardinality_tag(ZeroOrMore), "zero_or_more")
  assert_eq(wb_cardinality_tag(OneOrMore), "one_or_more")
}
