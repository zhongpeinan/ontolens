///|
priv enum AzScope {
  ModelScope
  PublishedScope
}

///|
priv struct AzSpec {
  hub : @model.DatasetRef
  a_role : String
  z_role : String
  scope : AzScope
  field_pairs : ReadOnlyArray[(@model.FieldRef, @model.FieldRef)]
}

///|
priv struct PrimaryAttributionSpec {
  source : @model.DatasetRef
  require_guard : Bool
}

///|
priv enum TargetSide {
  Subject
  Counterpart
}

///|
priv struct RelationTargetGrainSpec {
  target_side : TargetSide
}

///|
priv struct KpiIdentitySpec {
  forbid_tenant_in_grain : Bool
}

///|
priv struct TenantLineageSpec {
  tenant_dataset : @model.DatasetRef
  require_host_path : Bool
  require_tenant_filterable : Bool
}

///|
priv struct SampleStatisticsSpec {
  required_primary : String?
  required_summaries : @model.TokenSet
}

///|
priv struct DeviceIdentitySpec {
  canonical_field : String?
  canonical_column : String?
  canonical_filter_dimension : String?
  expected_key_arity : Int32
  require_non_null : Bool
  require_subject_anchor : Bool
  require_filter_dimension : Bool
  enforce_canonical_name : Bool
}

///|
priv struct DevicePropertySpec {
  property_role : String
  expected_type : String?
  expected_output_type : String?
  expected_unit : String?
  check_unit : Bool
  allow_conversion : Bool
  require_groupable : Bool
  require_filterable : Bool
  require_projectable : Bool
  required_operators : @model.TokenSet?
  canonical_field : String?
  canonical_dimension : String?
  enforce_canonical_name : Bool
}

///|
priv struct EndpointBindingSpec {
  hub : @model.DatasetRef
  scope : AzScope
  expected_a_field : String?
  expected_z_field : String?
  expected_hub_key_type : String?
  expected_hub_cardinality : @model.Cardinality?
  expected_participant_cardinality : @model.Cardinality?
  allow_reverse_orientation : Bool
  expected_direction : @model.LinkDirection?
  expected_link_guard : (@model.Guard?, Json)?
}

///|
priv struct AttachedEquivalenceSpec {
  hub : @model.DatasetRef
  scope : AzScope
  forbid_duplicate_branches : Bool
  require_reversible_for_flip : Bool
}

///|
priv enum QuerySubstitutionTemplate {
  GroupByProperty(
    property_role~ : String,
    expected_output_type~ : String?,
    required_operators~ : @model.TokenSet?,
  )
  IncidentLinks(
    hub~ : @model.DatasetRef,
    scope~ : AzScope,
    require_attached~ : Bool,
    expected_direction~ : @model.LinkDirection?,
  )
}

///|
priv struct QuerySubstitutionSpec {
  template : QuerySubstitutionTemplate
}

///|
priv enum RuleKind {
  AzCoverage(AzSpec)
  AzParity(AzSpec)
  VendorGroupable
  KpiClock(@model.TokenSet)
  PrimaryAttributionShape(PrimaryAttributionSpec)
  RelationTargetGrain(RelationTargetGrainSpec)
  KpiIdentity(KpiIdentitySpec)
  TenantLineage(TenantLineageSpec)
  SampleStatistics(SampleStatisticsSpec)
  DeviceIdentity(DeviceIdentitySpec)
  DeviceProperty(DevicePropertySpec)
  EndpointBinding(EndpointBindingSpec)
  AttachedEquivalence(AttachedEquivalenceSpec)
  QuerySubstitution(QuerySubstitutionSpec)
}

///|
priv struct Rule {
  id : String
  role : String
  kind : RuleKind
  required : Bool
  at : @model.JsonPointer
}

///|
priv struct IdentityBinding {
  field : String
  subject_entity : String?
  reference_type : String?
  filter_dimension : String?
}

///|
priv struct PropertyBinding {
  role : String
  field : String?
  dimension : String?
  conversion : String?
}

///|
priv struct EndpointBinding {
  hub : @model.DatasetRef?
  a_role : String
  z_role : String
  a_field : String?
  z_field : String?
  a_relation : String?
  z_relation : String?
  attached_relation : String?
  hub_key_type : String?
  reversible : Bool
  link_id : String?
}

///|
priv struct Binding {
  at : @model.JsonPointer
  vendor_dimension : String?
  clock_dimension : String?
  primary_relation : String?
  relations : ReadOnlyArray[String]?
  resource_field : String?
  tenant_field : String?
  tenant_dimension : String?
  sample_field : String?
  identity : IdentityBinding?
  properties : ReadOnlyArray[PropertyBinding]?
  endpoints : EndpointBinding?
  extensions : @model.TokenSet?
}

///|
priv struct Role {
  at : @model.JsonPointer
  required_subjects : Map[@model.DatasetRef, @model.JsonPointer]
  exclusions : Map[@model.DatasetRef, @model.JsonPointer]
  bindings : Map[@model.DatasetRef, Binding]
}

///|
pub struct Contract {
  priv roles : Map[String, Role]
  priv rules : ReadOnlyArray[Rule]
}

///|
pub struct ContractDiagnostic {
  code : String
  path : @model.JsonPointer
  message : String
}

///|
pub(all) enum ContractOutcome {
  Parsed(Contract)
  Invalid(ReadOnlyArray[ContractDiagnostic])
}

///|
priv suberror ContractError {
  Rejected(ContractDiagnostic)
}

///|
fn[T] reject_contract(
  path : @model.JsonPointer,
  message : String,
  code~ : String = "invalid_contract",
) -> T raise ContractError {
  raise Rejected({ code, path, message, })
}

///|
fn contract_object(
  value : Json,
  path : @model.JsonPointer,
) -> Map[String, Json] raise ContractError {
  match value {
    Object(properties) => properties
    _ =>
      raise Rejected({
        code: "invalid_contract",
        path,
        message: "expected object",
      })
  }
}

///|
fn check_keys(
  object : Map[String, Json],
  path : @model.JsonPointer,
  allowed : ArrayView[String],
) -> Unit raise ContractError {
  for key, _ in object {
    if !allowed.contains(key) {
      reject_contract(@diagnostic.pointer_child(path, key), "unknown property")
    }
  }
}

///|
fn contract_string(
  value : Json,
  path : @model.JsonPointer,
) -> String raise ContractError {
  match value {
    String(token) if !token.is_empty() => token
    _ =>
      raise Rejected({
        code: "invalid_contract",
        path,
        message: "expected nonempty string",
      })
  }
}

///|
fn contract_property(
  object : Map[String, Json],
  path : @model.JsonPointer,
  key : String,
) -> String raise ContractError {
  contract_string(
    object.get(key).unwrap_or(Json::null()),
    @diagnostic.pointer_child(path, key),
  )
}

///|
fn contract_array(
  object : Map[String, Json],
  path : @model.JsonPointer,
  key : String,
  optional~ : Bool = false,
) -> Array[Json] raise ContractError {
  match object.get(key) {
    Some(Array(items)) => items
    None if optional => []
    _ =>
      raise Rejected({
        code: "invalid_contract",
        path: @diagnostic.pointer_child(path, key),
        message: "expected array",
      })
  }
}

///|
fn contract_dataset(
  value : Json,
  path : @model.JsonPointer,
) -> @model.DatasetRef raise ContractError {
  let id = contract_string(value, path)
  @model.DatasetRef::new(id) catch {
    _ =>
      raise Rejected({
        code: "invalid_contract",
        path,
        message: "invalid dataset identifier",
      })
  }
}

///|
fn contract_field(
  dataset : @model.DatasetRef,
  id : String,
  path : @model.JsonPointer,
) -> @model.FieldRef raise ContractError {
  @model.FieldRef::new(dataset_id=dataset.dataset_id, local_id=id) catch {
    _ =>
      raise Rejected({
        code: "invalid_contract",
        path,
        message: "invalid field identifier",
      })
  }
}

///|
fn contract_datasets(
  object : Map[String, Json],
  path : @model.JsonPointer,
  key : String,
  optional~ : Bool = false,
) -> Map[@model.DatasetRef, @model.JsonPointer] raise ContractError {
  let out = Map([])
  let array_path = @diagnostic.pointer_child(path, key)
  for i, value in contract_array(object, path, key, optional~) {
    let path = @diagnostic.pointer_index(array_path, i)
    let dataset = contract_dataset(value, path)
    if out.contains(dataset) {
      reject_contract(path, "duplicate dataset identifier")
    }
    out[dataset] = path
  }
  out
}

///|
fn parse_identity_binding(
  object : Map[String, Json],
  path : @model.JsonPointer,
) -> IdentityBinding? raise ContractError {
  match object.get("identity") {
    None => None
    Some(value) => {
      let at = @diagnostic.pointer_child(path, "identity")
      let inner = contract_object(value, at)
      check_keys(inner, at, [
        "field", "subject_entity", "reference_type", "filter_dimension",
      ])
      let field = contract_property(inner, at, "field")
      let subject_entity = parse_optional_string(inner, at, "subject_entity")
      let reference_type = parse_optional_string(inner, at, "reference_type")
      let filter_dimension = parse_optional_string(
        inner, at, "filter_dimension",
      )
      Some({ field, subject_entity, reference_type, filter_dimension, })
    }
  }
}

///|
fn parse_property_bindings(
  object : Map[String, Json],
  path : @model.JsonPointer,
) -> ReadOnlyArray[PropertyBinding]? raise ContractError {
  match object.get("properties") {
    None => None
    Some(_) => {
      let arr_at = @diagnostic.pointer_child(path, "properties")
      let raw = contract_array(object, path, "properties")
      let seen : Set[String] = Set([])
      let out : Array[PropertyBinding] = []
      for i, item in raw {
        let item_at = @diagnostic.pointer_index(arr_at, i)
        let inner = contract_object(item, item_at)
        check_keys(inner, item_at, ["role", "field", "dimension", "conversion"])
        let role = contract_property(inner, item_at, "role")
        if !seen.insert_and_check(role) {
          reject_contract(
            @diagnostic.pointer_child(item_at, "role"),
            "duplicate property role",
          )
        }
        let field = parse_optional_string(inner, item_at, "field")
        let dimension = parse_optional_string(inner, item_at, "dimension")
        let conversion = parse_optional_string(inner, item_at, "conversion")
        out.push({ role, field, dimension, conversion, })
      }
      Some(ReadOnlyArray::from_array(out))
    }
  }
}

///|
fn parse_endpoint_binding(
  object : Map[String, Json],
  path : @model.JsonPointer,
) -> EndpointBinding? raise ContractError {
  match object.get("endpoints") {
    None => None
    Some(value) => {
      let at = @diagnostic.pointer_child(path, "endpoints")
      let inner = contract_object(value, at)
      check_keys(inner, at, [
        "hub", "a_role", "z_role", "a_field", "z_field", "a_relation", "z_relation",
        "attached_relation", "hub_key_type", "reversible", "link_id",
      ])
      let hub = match inner.get("hub") {
        None => None
        Some(v) =>
          Some(contract_dataset(v, @diagnostic.pointer_child(at, "hub")))
      }
      let a_role = contract_property(inner, at, "a_role")
      let z_role = contract_property(inner, at, "z_role")
      if a_role == z_role {
        reject_contract(
          @diagnostic.pointer_child(at, "z_role"),
          "endpoint roles must differ",
        )
      }
      let a_field = parse_optional_string(inner, at, "a_field")
      let z_field = parse_optional_string(inner, at, "z_field")
      if a_field is Some(af) && z_field is Some(zf) && af == zf {
        reject_contract(
          @diagnostic.pointer_child(at, "z_field"),
          "endpoint fields must differ",
        )
      }
      let a_relation = parse_optional_string(inner, at, "a_relation")
      let z_relation = parse_optional_string(inner, at, "z_relation")
      let attached_relation = parse_optional_string(
        inner, at, "attached_relation",
      )
      let hub_key_type = parse_optional_string(inner, at, "hub_key_type")
      let reversible = parse_optional_bool(
        inner,
        at,
        "reversible",
        default=false,
      )
      let link_id = parse_optional_string(inner, at, "link_id")
      Some({
        hub,
        a_role,
        z_role,
        a_field,
        z_field,
        a_relation,
        z_relation,
        attached_relation,
        hub_key_type,
        reversible,
        link_id,
      })
    }
  }
}

///|
fn parse_extensions_binding(
  object : Map[String, Json],
  path : @model.JsonPointer,
) -> @model.TokenSet? raise ContractError {
  match object.get("extensions") {
    None => None
    Some(_) => {
      let arr_at = @diagnostic.pointer_child(path, "extensions")
      let raw = contract_array(object, path, "extensions")
      let seen : Set[String] = Set([])
      let tokens : Array[String] = []
      for i, value in raw {
        let item_at = @diagnostic.pointer_index(arr_at, i)
        let token = contract_string(value, item_at)
        if !seen.insert_and_check(token) {
          reject_contract(item_at, "duplicate extension token")
        }
        tokens.push(token)
      }
      let set = @model.TokenSet::new(tokens) catch {
        _ =>
          raise Rejected({
            code: "invalid_contract",
            path: arr_at,
            message: "invalid extension token set",
          })
      }
      Some(set)
    }
  }
}

///|
fn parse_role(
  value : Json,
  path : @model.JsonPointer,
) -> (String, Role) raise ContractError {
  let object = contract_object(value, path)
  check_keys(object, path, ["id", "required_subjects", "exclusions", "bindings"])
  let id = contract_property(object, path, "id")
  let required_subjects = contract_datasets(object, path, "required_subjects")
  let exclusions = contract_datasets(object, path, "exclusions", optional=true)
  for dataset, at in exclusions {
    if !required_subjects.contains(dataset) {
      reject_contract(at, "excluded dataset must belong to required_subjects")
    }
  }
  let bindings = Map([])
  let bindings_at = @diagnostic.pointer_child(path, "bindings")
  for i, value in contract_array(object, path, "bindings", optional=true) {
    let at = @diagnostic.pointer_index(bindings_at, i)
    let object = contract_object(value, at)
    check_keys(object, at, [
      "dataset", "vendor_dimension", "clock_dimension", "primary_relation", "relations",
      "resource_field", "tenant_field", "tenant_dimension", "sample_field", "identity",
      "properties", "endpoints", "extensions",
    ])
    let dataset_at = @diagnostic.pointer_child(at, "dataset")
    let dataset = contract_dataset(
      object.get("dataset").unwrap_or(Json::null()),
      dataset_at,
    )
    if !required_subjects.contains(dataset) {
      reject_contract(
        dataset_at, "bound dataset must belong to required_subjects",
      )
    }
    if bindings.contains(dataset) {
      reject_contract(dataset_at, "duplicate dataset binding")
    }
    let vendor_dimension = parse_optional_string(object, at, "vendor_dimension")
    let clock_dimension = parse_optional_string(object, at, "clock_dimension")
    let primary_relation = parse_optional_string(object, at, "primary_relation")
    let relations = parse_optional_relations(object, at, "relations")
    let resource_field = parse_optional_string(object, at, "resource_field")
    let tenant_field = parse_optional_string(object, at, "tenant_field")
    let tenant_dimension = parse_optional_string(object, at, "tenant_dimension")
    let sample_field = parse_optional_string(object, at, "sample_field")
    let identity = parse_identity_binding(object, at)
    let properties = parse_property_bindings(object, at)
    let endpoints = parse_endpoint_binding(object, at)
    let extensions = parse_extensions_binding(object, at)
    bindings[dataset] = {
      at,
      vendor_dimension,
      clock_dimension,
      primary_relation,
      relations,
      resource_field,
      tenant_field,
      tenant_dimension,
      sample_field,
      identity,
      properties,
      endpoints,
      extensions,
    }
  }
  (id, { at: path, required_subjects, exclusions, bindings, })
}

///|
fn parse_scope(
  object : Map[String, Json],
  path : @model.JsonPointer,
) -> AzScope raise ContractError {
  match parse_optional_string(object, path, "scope") {
    None | Some("model") => ModelScope
    Some("published") => PublishedScope
    Some(_) =>
      reject_contract(
        @diagnostic.pointer_child(path, "scope"),
        "scope must be 'model' or 'published'",
      )
  }
}

///|
fn parse_az(
  object : Map[String, Json],
  path : @model.JsonPointer,
) -> AzSpec raise ContractError {
  let hub = contract_dataset(
    object.get("hub").unwrap_or(Json::null()),
    @diagnostic.pointer_child(path, "hub"),
  )
  let a_role = contract_property(object, path, "a_role")
  let z_role = contract_property(object, path, "z_role")
  let scope = parse_scope(object, path)
  if a_role == z_role {
    reject_contract(
      @diagnostic.pointer_child(path, "z_role"),
      "endpoint roles must differ",
    )
  }
  let used : Set[String] = Set([])
  let pairs = []
  let pairs_at = @diagnostic.pointer_child(path, "field_pairs")
  for i, value in contract_array(object, path, "field_pairs", optional=true) {
    let at = @diagnostic.pointer_index(pairs_at, i)
    let pair = contract_object(value, at)
    check_keys(pair, at, ["a", "z"])
    let a = contract_property(pair, at, "a")
    let z = contract_property(pair, at, "z")
    if !used.insert_and_check(a) || !used.insert_and_check(z) {
      reject_contract(
        at, "field correspondence must be disjoint and pair distinct fields",
      )
    }
    pairs.push((contract_field(hub, a, at), contract_field(hub, z, at)))
  }
  { hub, a_role, z_role, scope, field_pairs: ReadOnlyArray::from_array(pairs), }
}

///|
fn parse_optional_string(
  object : Map[String, Json],
  path : @model.JsonPointer,
  key : String,
) -> String? raise ContractError {
  match object.get(key) {
    Some(value) =>
      Some(contract_string(value, @diagnostic.pointer_child(path, key)))
    None => None
  }
}

///|
fn parse_optional_bool(
  object : Map[String, Json],
  path : @model.JsonPointer,
  key : String,
  default~ : Bool,
) -> Bool raise ContractError {
  match object.get(key) {
    None => default
    Some(True) => true
    Some(False) => false
    Some(_) =>
      reject_contract(@diagnostic.pointer_child(path, key), "expected boolean")
  }
}

///|
fn parse_optional_relations(
  object : Map[String, Json],
  path : @model.JsonPointer,
  key : String,
) -> ReadOnlyArray[String]? raise ContractError {
  match object.get(key) {
    None => None
    Some(_) => {
      let arr_at = @diagnostic.pointer_child(path, key)
      let raw = contract_array(object, path, key)
      if raw.is_empty() {
        reject_contract(arr_at, "expected a nonempty relation array")
      }
      let seen : Set[String] = Set([])
      let rels = []
      for i, value in raw {
        let item_at = @diagnostic.pointer_index(arr_at, i)
        let rel_id = contract_string(value, item_at)
        if !seen.insert_and_check(rel_id) {
          reject_contract(item_at, "duplicate relation identifier")
        }
        rels.push(rel_id)
      }
      Some(ReadOnlyArray::from_array(rels))
    }
  }
}

///|
fn parse_token_set(
  object : Map[String, Json],
  path : @model.JsonPointer,
  key : String,
) -> @model.TokenSet raise ContractError {
  let at = @diagnostic.pointer_child(path, key)
  let raw = contract_array(object, path, key)
  if raw.is_empty() {
    reject_contract(at, "expected a nonempty token set")
  }
  let seen : Set[String] = Set([])
  let tokens = []
  for i, value in raw {
    let token_at = @diagnostic.pointer_index(at, i)
    let token = contract_string(value, token_at)
    if !seen.insert_and_check(token) {
      reject_contract(token_at, "duplicate token identifier")
    }
    tokens.push(token)
  }
  @model.TokenSet::new(tokens) catch {
    _ =>
      raise Rejected({
        code: "invalid_contract",
        path: at,
        message: "invalid token set",
      })
  }
}

///|
fn parse_optional_token_set(
  object : Map[String, Json],
  path : @model.JsonPointer,
  key : String,
) -> @model.TokenSet? raise ContractError {
  if object.contains(key) {
    Some(parse_token_set(object, path, key))
  } else {
    None
  }
}

///|
fn parse_optional_positive_int(
  object : Map[String, Json],
  path : @model.JsonPointer,
  key : String,
  default~ : Int32,
) -> Int32 raise ContractError {
  match object.get(key) {
    None => default
    Some(Number(value, repr~)) => {
      let item_at = @diagnostic.pointer_child(path, key)
      @model.validate_lossless_number(value, repr?) catch {
        _ =>
          reject_contract(item_at, "lossy integer value", code="lossy_number")
      }
      if value < 1.0 || value > 2147483647.0 || value.floor() != value {
        reject_contract(item_at, "expected positive integer >= 1")
      }
      value.to_int()
    }
    Some(_) =>
      reject_contract(
        @diagnostic.pointer_child(path, key),
        "expected positive integer >= 1",
      )
  }
}

///|
fn parse_optional_cardinality(
  object : Map[String, Json],
  path : @model.JsonPointer,
  key : String,
) -> @model.Cardinality? raise ContractError {
  match parse_optional_string(object, path, key) {
    None => None
    Some(raw) =>
      match parse_contract_cardinality(raw) {
        Some(card) => Some(card)
        None =>
          reject_contract(
            @diagnostic.pointer_child(path, key),
            "expected 'zero_or_one', 'one', 'zero_or_more', or 'one_or_more'",
          )
      }
  }
}

///|
fn parse_optional_direction(
  object : Map[String, Json],
  path : @model.JsonPointer,
  key : String,
) -> @model.LinkDirection? raise ContractError {
  match parse_optional_string(object, path, key) {
    None => None
    Some(raw) =>
      match parse_contract_direction(raw) {
        Some(dir) => Some(dir)
        None =>
          reject_contract(
            @diagnostic.pointer_child(path, key),
            "expected 'undirected', 'bidirectional', 'a_to_z', or 'z_to_a'",
          )
      }
  }
}

///|
fn parse_expected_link_guard(
  object : Map[String, Json],
  rule_at : @model.JsonPointer,
  hub : @model.DatasetRef,
) -> (@model.Guard?, Json)? raise ContractError {
  guard object.get("expected_link_guard") is Some(value) else { return None }
  if value is Null {
    return Some((None, value))
  }
  let at = @diagnostic.pointer_child(rule_at, "expected_link_guard")
  let comparison = contract_object(value, at)
  check_keys(comparison, at, ["field", "operator", "input"])
  let operand = contract_field(
    hub,
    contract_property(comparison, at, "field"),
    @diagnostic.pointer_child(at, "field"),
  )
  let operator = contract_property(comparison, at, "operator")
  let input_at = @diagnostic.pointer_child(at, "input")
  let input = match comparison.get("input") {
    Some(Null) => @model.TypedLiteral::null()
    Some(True) => @model.TypedLiteral::boolean(true)
    Some(False) => @model.TypedLiteral::boolean(false)
    Some(String(token)) => @model.TypedLiteral::string(token)
    Some(Number(number, repr~)) =>
      @model.TypedLiteral::number(number, repr?) catch {
        _ => reject_contract(input_at, "lossy guard input", code="lossy_number")
      }
    _ => reject_contract(input_at, "expected a scalar guard input")
  }
  let comparison = @model.Guard::comparison(operand~, operator~, input~) catch {
    _ =>
      reject_contract(
        @diagnostic.pointer_child(at, "operator"),
        "invalid guard operator",
      )
  }
  Some((Some(comparison), value))
}

///|
fn parse_target_side(
  object : Map[String, Json],
  path : @model.JsonPointer,
) -> TargetSide raise ContractError {
  let side_at = @diagnostic.pointer_child(path, "target_side")
  match contract_property(object, path, "target_side") {
    "subject" => Subject
    "counterpart" => Counterpart
    _ =>
      reject_contract(side_at, "target_side must be 'subject' or 'counterpart'")
  }
}

///|
fn parse_rule(
  value : Json,
  at : @model.JsonPointer,
) -> Rule raise ContractError {
  let object = contract_object(value, at)
  let id = contract_property(object, at, "id")
  let role = contract_property(object, at, "role")
  let required = match object.get("required") {
    None | Some(True) => true
    Some(False) => false
    _ =>
      raise Rejected({
        code: "invalid_contract",
        path: @diagnostic.pointer_child(at, "required"),
        message: "expected boolean",
      })
  }
  let kind = match contract_property(object, at, "kind") {
    "az_coverage" => {
      check_keys(object, at, [
        "id", "role", "required", "kind", "hub", "a_role", "z_role", "scope",
      ])
      AzCoverage(parse_az(object, at))
    }
    "az_parity" => {
      check_keys(object, at, [
        "id", "role", "required", "kind", "hub", "a_role", "z_role", "scope", "field_pairs",
      ])
      AzParity(parse_az(object, at))
    }
    "vendor_groupable" => {
      check_keys(object, at, ["id", "role", "required", "kind"])
      VendorGroupable
    }
    "kpi_clock" => {
      check_keys(object, at, [
        "id", "role", "required", "kind", "required_operators",
      ])
      KpiClock(parse_token_set(object, at, "required_operators"))
    }
    "primary_attribution_shape" => {
      check_keys(object, at, [
        "id", "role", "required", "kind", "source", "require_guard",
      ])
      let source = contract_dataset(
        object.get("source").unwrap_or(Json::null()),
        @diagnostic.pointer_child(at, "source"),
      )
      let require_guard = parse_optional_bool(
        object,
        at,
        "require_guard",
        default=false,
      )
      PrimaryAttributionShape({ source, require_guard, })
    }
    "relation_target_grain" => {
      check_keys(object, at, ["id", "role", "required", "kind", "target_side"])
      RelationTargetGrain({ target_side: parse_target_side(object, at), })
    }
    "kpi_identity" => {
      check_keys(object, at, [
        "id", "role", "required", "kind", "forbid_tenant_in_grain",
      ])
      let forbid_tenant_in_grain = parse_optional_bool(
        object,
        at,
        "forbid_tenant_in_grain",
        default=false,
      )
      KpiIdentity({ forbid_tenant_in_grain, })
    }
    "tenant_lineage" => {
      check_keys(object, at, [
        "id", "role", "required", "kind", "tenant_dataset", "require_host_path",
        "require_tenant_filterable",
      ])
      let tenant_dataset = contract_dataset(
        object.get("tenant_dataset").unwrap_or(Json::null()),
        @diagnostic.pointer_child(at, "tenant_dataset"),
      )
      let require_host_path = parse_optional_bool(
        object,
        at,
        "require_host_path",
        default=true,
      )
      let require_tenant_filterable = parse_optional_bool(
        object,
        at,
        "require_tenant_filterable",
        default=false,
      )
      if !require_host_path && !require_tenant_filterable {
        reject_contract(
          at, "at least one of require_host_path or require_tenant_filterable must be true",
        )
      }
      TenantLineage({
        tenant_dataset,
        require_host_path,
        require_tenant_filterable,
      })
    }
    "sample_statistics" => {
      check_keys(object, at, [
        "id", "role", "required", "kind", "required_primary", "required_summaries",
      ])
      let required_primary = parse_optional_string(
        object, at, "required_primary",
      )
      let required_summaries = parse_token_set(object, at, "required_summaries")
      SampleStatistics({ required_primary, required_summaries, })
    }
    "device_identity" => {
      check_keys(object, at, [
        "id", "role", "required", "kind", "canonical_field", "canonical_column",
        "canonical_filter_dimension", "expected_key_arity", "require_non_null", "require_subject_anchor",
        "require_filter_dimension", "enforce_canonical_name",
      ])
      let canonical_field = parse_optional_string(object, at, "canonical_field")
      let canonical_column = parse_optional_string(
        object, at, "canonical_column",
      )
      let canonical_filter_dimension = parse_optional_string(
        object, at, "canonical_filter_dimension",
      )
      let expected_key_arity = parse_optional_positive_int(
        object,
        at,
        "expected_key_arity",
        default=1,
      )
      let require_non_null = parse_optional_bool(
        object,
        at,
        "require_non_null",
        default=true,
      )
      let require_subject_anchor = parse_optional_bool(
        object,
        at,
        "require_subject_anchor",
        default=true,
      )
      let require_filter_dimension = parse_optional_bool(
        object,
        at,
        "require_filter_dimension",
        default=false,
      )
      let enforce_canonical_name = parse_optional_bool(
        object,
        at,
        "enforce_canonical_name",
        default=false,
      )
      DeviceIdentity({
        canonical_field,
        canonical_column,
        canonical_filter_dimension,
        expected_key_arity,
        require_non_null,
        require_subject_anchor,
        require_filter_dimension,
        enforce_canonical_name,
      })
    }
    "device_property" => {
      check_keys(object, at, [
        "id", "role", "required", "kind", "property_role", "expected_type", "expected_output_type",
        "expected_unit", "check_unit", "allow_conversion", "require_groupable", "require_filterable",
        "require_projectable", "required_operators", "canonical_field", "canonical_dimension",
        "enforce_canonical_name",
      ])
      let property_role = contract_property(object, at, "property_role")
      let expected_type = parse_optional_string(object, at, "expected_type")
      let expected_output_type = parse_optional_string(
        object, at, "expected_output_type",
      )
      let expected_unit = parse_optional_string(object, at, "expected_unit")
      let check_unit = parse_optional_bool(
        object,
        at,
        "check_unit",
        default=expected_unit is Some(_),
      )
      let allow_conversion = parse_optional_bool(
        object,
        at,
        "allow_conversion",
        default=true,
      )
      let require_groupable = parse_optional_bool(
        object,
        at,
        "require_groupable",
        default=false,
      )
      let require_filterable = parse_optional_bool(
        object,
        at,
        "require_filterable",
        default=false,
      )
      let require_projectable = parse_optional_bool(
        object,
        at,
        "require_projectable",
        default=false,
      )
      let required_operators = parse_optional_token_set(
        object, at, "required_operators",
      )
      let canonical_field = parse_optional_string(object, at, "canonical_field")
      let canonical_dimension = parse_optional_string(
        object, at, "canonical_dimension",
      )
      let enforce_canonical_name = parse_optional_bool(
        object,
        at,
        "enforce_canonical_name",
        default=false,
      )
      DeviceProperty({
        property_role,
        expected_type,
        expected_output_type,
        expected_unit,
        check_unit,
        allow_conversion,
        require_groupable,
        require_filterable,
        require_projectable,
        required_operators,
        canonical_field,
        canonical_dimension,
        enforce_canonical_name,
      })
    }
    "endpoint_binding" => {
      check_keys(object, at, [
        "id", "role", "required", "kind", "hub", "scope", "expected_a_field", "expected_z_field",
        "expected_hub_key_type", "expected_hub_cardinality", "expected_participant_cardinality",
        "allow_reverse_orientation", "expected_direction", "expected_link_guard",
      ])
      let hub = contract_dataset(
        object.get("hub").unwrap_or(Json::null()),
        @diagnostic.pointer_child(at, "hub"),
      )
      let scope = parse_scope(object, at)
      let expected_a_field = parse_optional_string(
        object, at, "expected_a_field",
      )
      let expected_z_field = parse_optional_string(
        object, at, "expected_z_field",
      )
      let expected_hub_key_type = parse_optional_string(
        object, at, "expected_hub_key_type",
      )
      let expected_hub_cardinality = parse_optional_cardinality(
        object, at, "expected_hub_cardinality",
      )
      let expected_participant_cardinality = parse_optional_cardinality(
        object, at, "expected_participant_cardinality",
      )
      let allow_reverse_orientation = parse_optional_bool(
        object,
        at,
        "allow_reverse_orientation",
        default=false,
      )
      let expected_direction = parse_optional_direction(
        object, at, "expected_direction",
      )
      let expected_link_guard = parse_expected_link_guard(object, at, hub)
      EndpointBinding({
        hub,
        scope,
        expected_a_field,
        expected_z_field,
        expected_hub_key_type,
        expected_hub_cardinality,
        expected_participant_cardinality,
        allow_reverse_orientation,
        expected_direction,
        expected_link_guard,
      })
    }
    "attached_equivalence" => {
      check_keys(object, at, [
        "id", "role", "required", "kind", "hub", "scope", "forbid_duplicate_branches",
        "require_reversible_for_flip",
      ])
      let hub = contract_dataset(
        object.get("hub").unwrap_or(Json::null()),
        @diagnostic.pointer_child(at, "hub"),
      )
      let scope = parse_scope(object, at)
      let forbid_duplicate_branches = parse_optional_bool(
        object,
        at,
        "forbid_duplicate_branches",
        default=true,
      )
      let require_reversible_for_flip = parse_optional_bool(
        object,
        at,
        "require_reversible_for_flip",
        default=true,
      )
      AttachedEquivalence({
        hub,
        scope,
        forbid_duplicate_branches,
        require_reversible_for_flip,
      })
    }
    "query_substitution" => {
      check_keys(object, at, [
        "id", "role", "required", "kind", "template", "property_role", "expected_output_type",
        "required_operators", "hub", "scope", "require_attached", "expected_direction",
      ])
      let template_at = @diagnostic.pointer_child(at, "template")
      let template : QuerySubstitutionTemplate = match
        contract_property(object, at, "template") {
        "group_by_property" => {
          for
            forbidden in [
              "hub", "scope", "require_attached", "expected_direction",
            ] {
            if object.contains(forbidden) {
              reject_contract(
                @diagnostic.pointer_child(at, forbidden),
                "property not allowed for template 'group_by_property'",
              )
            }
          }
          let property_role = contract_property(object, at, "property_role")
          let expected_output_type = parse_optional_string(
            object, at, "expected_output_type",
          )
          let required_operators = parse_optional_token_set(
            object, at, "required_operators",
          )
          GroupByProperty(
            property_role~,
            expected_output_type~,
            required_operators~,
          )
        }
        "incident_links" => {
          for
            forbidden in [
              "property_role", "expected_output_type", "required_operators",
            ] {
            if object.contains(forbidden) {
              reject_contract(
                @diagnostic.pointer_child(at, forbidden),
                "property not allowed for template 'incident_links'",
              )
            }
          }
          let hub = contract_dataset(
            object.get("hub").unwrap_or(Json::null()),
            @diagnostic.pointer_child(at, "hub"),
          )
          let scope = parse_scope(object, at)
          let require_attached = parse_optional_bool(
            object,
            at,
            "require_attached",
            default=true,
          )
          let expected_direction = parse_optional_direction(
            object, at, "expected_direction",
          )
          IncidentLinks(hub~, scope~, require_attached~, expected_direction~)
        }
        _ =>
          reject_contract(
            template_at, "template must be 'group_by_property' or 'incident_links'",
          )
      }
      QuerySubstitution({ template, })
    }
    _ =>
      raise Rejected({
        code: "invalid_contract",
        path: @diagnostic.pointer_child(at, "kind"),
        message: "unsupported rule kind",
      })
  }
  { id, role, kind, required, at, }
}

///|
fn read_contract(value : Json) -> Contract raise ContractError {
  let root = @model.JsonPointer::root()
  let object = contract_object(value, root)
  check_keys(object, root, ["format", "version", "roles", "rules"])
  if contract_property(object, root, "format") != "ontolens.contract" {
    reject_contract(
      @diagnostic.pointer_child(root, "format"),
      "unsupported contract format",
    )
  }
  let version_at = @diagnostic.pointer_child(root, "version")
  guard object.get("version") is Some(Number(version, repr~)) else {
    reject_contract(version_at, "expected numeric contract version")
  }
  @model.validate_lossless_number(version, repr?) catch {
    _ =>
      reject_contract(version_at, "lossy contract version", code="lossy_number")
  }
  if version != 1.0 {
    reject_contract(
      @diagnostic.pointer_child(root, "version"),
      "unsupported contract version",
    )
  }
  let roles = Map([])
  let roles_at = @diagnostic.pointer_child(root, "roles")
  for i, value in contract_array(object, root, "roles") {
    let at = @diagnostic.pointer_index(roles_at, i)
    let (id, role) = parse_role(value, at)
    if roles.contains(id) {
      reject_contract(
        @diagnostic.pointer_child(at, "id"),
        "duplicate role identifier",
      )
    }
    roles[id] = role
  }
  let rules = []
  let rule_ids : Set[String] = Set([])
  let rules_at = @diagnostic.pointer_child(root, "rules")
  for i, value in contract_array(object, root, "rules") {
    let at = @diagnostic.pointer_index(rules_at, i)
    let rule = parse_rule(value, at)
    if !rule_ids.insert_and_check(rule.id) {
      reject_contract(
        @diagnostic.pointer_child(at, "id"),
        "duplicate rule identifier",
      )
    }
    if !roles.contains(rule.role) {
      reject_contract(@diagnostic.pointer_child(at, "role"), "undeclared role")
    }
    rules.push(rule)
  }
  if rules.is_empty() {
    reject_contract(rules_at, "at least one rule is required")
  }
  rules.sort_by(fn(a, b) { @model.compare_utf8(a.id, b.id) })
  { roles, rules: ReadOnlyArray::from_array(rules), }
}

///|
pub fn parse_contract(text : String) -> ContractOutcome {
  let json = @json.parse(
    text,
    reject_duplicate_keys=true,
    preserve_number_repr=true,
  ) catch {
    err =>
      return Invalid(
        ReadOnlyArray::from_array([
          {
            code: "invalid_json",
            path: @model.JsonPointer::root(),
            message: err.to_string(),
          },
        ]),
      )
  }
  Parsed(read_contract(json)) catch {
    Rejected(diagnostic) => Invalid(ReadOnlyArray::from_array([diagnostic]))
  }
}

///|
pub fn contract_diagnostics_json(
  diagnostics : ReadOnlyArray[ContractDiagnostic],
) -> Json {
  Json::array(
    diagnostics
    .iter()
    .map(fn(diagnostic) -> Json {
      {
        "code": diagnostic.code,
        "path": diagnostic.path.raw,
        "message": diagnostic.message,
      }
    })
    .collect(),
  )
}
