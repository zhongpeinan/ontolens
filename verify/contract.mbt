///|
priv struct AzSpec {
  hub : @model.DatasetRef
  a_role : String
  z_role : String
  field_pairs : ReadOnlyArray[(@model.FieldRef, @model.FieldRef)]
}

///|
priv enum RuleKind {
  AzCoverage(AzSpec)
  AzParity(AzSpec)
  VendorGroupable
  KpiClock(@model.TokenSet)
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
priv struct Binding {
  at : @model.JsonPointer
  vendor_dimension : String?
  clock_dimension : String?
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
    check_keys(object, at, ["dataset", "vendor_dimension", "clock_dimension"])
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
    let vendor_dimension = match object.get("vendor_dimension") {
      Some(value) =>
        Some(
          contract_string(
            value,
            @diagnostic.pointer_child(at, "vendor_dimension"),
          ),
        )
      None => None
    }
    let clock_dimension = match object.get("clock_dimension") {
      Some(value) =>
        Some(
          contract_string(
            value,
            @diagnostic.pointer_child(at, "clock_dimension"),
          ),
        )
      None => None
    }
    bindings[dataset] = { at, vendor_dimension, clock_dimension, }
  }
  (id, { at: path, required_subjects, exclusions, bindings, })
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
  { hub, a_role, z_role, field_pairs: ReadOnlyArray::from_array(pairs), }
}

///|
fn parse_operators(
  object : Map[String, Json],
  path : @model.JsonPointer,
) -> @model.TokenSet raise ContractError {
  let at = @diagnostic.pointer_child(path, "required_operators")
  let raw = contract_array(object, path, "required_operators")
  if raw.is_empty() {
    reject_contract(at, "expected a nonempty operator set")
  }
  let seen : Set[String] = Set([])
  let tokens = []
  for i, value in raw {
    let token_at = @diagnostic.pointer_index(at, i)
    let token = contract_string(value, token_at)
    if !seen.insert_and_check(token) {
      reject_contract(token_at, "duplicate operator identifier")
    }
    tokens.push(token)
  }
  @model.TokenSet::new(tokens) catch {
    _ =>
      raise Rejected({
        code: "invalid_contract",
        path: at,
        message: "invalid operator set",
      })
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
        "id", "role", "required", "kind", "hub", "a_role", "z_role",
      ])
      AzCoverage(parse_az(object, at))
    }
    "az_parity" => {
      check_keys(object, at, [
        "id", "role", "required", "kind", "hub", "a_role", "z_role", "field_pairs",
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
      KpiClock(parse_operators(object, at))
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
