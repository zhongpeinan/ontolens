///|
/// Supported `telora.build.information` container version.
pub let supported_build_info_version : Int32 = 1

///|
/// Supported `ontology.knowledge` contract identifier.
pub let supported_knowledge_contract : String = "ontology-knowledge-javascript-v1"

///|
/// Canonical Model IR source profile emitted by this adapter.
pub let telora_profile : String = "telora/ontology-knowledge-javascript-v1"

///|
/// Adapter identifier recorded in `Source.adapter`.
pub let telora_adapter_id : String = "ontolens/telora-adapter/1.0"

///|
/// Resource bounds enforced while decoding and adapting untrusted Telora metadata.
#derive(Eq, Debug)
pub struct Limits {
  max_section_bytes : Int32
  max_records : Int32
  max_expression_depth : Int32
}

///|
/// Default safety bounds: 16 MiB section, 100,000 records, expression depth 64.
pub fn Limits::default() -> Limits {
  {
    max_section_bytes: 16 * 1024 * 1024,
    max_records: 100_000,
    max_expression_depth: 64,
  }
}

///|
/// Constructs custom adapter resource limits.
pub fn Limits::new(
  max_section_bytes~ : Int32 = 16 * 1024 * 1024,
  max_records~ : Int32 = 100_000,
  max_expression_depth~ : Int32 = 64,
) -> Limits {
  { max_section_bytes, max_records, max_expression_depth, }
}

///|
/// Result of adapting Telora metadata into a validated Model IR snapshot.
#derive(Eq, Debug)
pub enum AdaptOutcome {
  Adapted(@validation.ValidatedSnapshot)
  Failed(ReadOnlyArray[@diagnostic.Diagnostic])
}

///|
/// Returns `true` when adaptation and validation succeeded.
pub fn AdaptOutcome::is_ok(self : AdaptOutcome) -> Bool {
  self is Adapted(_)
}

///|
/// Returns the validated snapshot if adaptation succeeded.
pub fn AdaptOutcome::snapshot(
  self : AdaptOutcome,
) -> @validation.ValidatedSnapshot? {
  match self {
    Adapted(s) => Some(s)
    Failed(_) => None
  }
}

///|
/// Returns diagnostics produced on failure (empty when `Adapted`).
pub fn AdaptOutcome::diagnostics(
  self : AdaptOutcome,
) -> ReadOnlyArray[@diagnostic.Diagnostic] {
  match self {
    Adapted(_) => ReadOnlyArray::from_array([])
    Failed(diags) => diags
  }
}

///|
priv suberror AdaptFail {
  FailDiag(@diagnostic.Diagnostic)
  FailMany(ReadOnlyArray[@diagnostic.Diagnostic])
}

///|
fn fail_adapt(
  code~ : String,
  path~ : @model.JsonPointer,
  subject? : @model.ScopedRef,
  message~ : String,
) -> AdaptFail {
  FailDiag(
    @diagnostic.Diagnostic::error(
      stage=@diagnostic.Stage::Adapt,
      code~,
      path~,
      subject?,
      message~,
    ),
  )
}

///|
fn[T] lift_model(
  f : () -> T raise @model.ModelError,
  path~ : @model.JsonPointer,
  subject? : @model.ScopedRef,
) -> T raise AdaptFail {
  f() catch {
    err => {
      let code = match err {
        InvalidSha256(..) => "invalid_sha256"
        EmptyIdentifier(..) | EmptyToken(..) => "empty_value"
        EmptyMatchInputs(..) | EmptyGuardInputs(..) => "invalid_arity"
        DuplicateKey(..) => "duplicate_json_key"
        LossyNumber(..) => "lossy_number"
        _ => "invalid_value"
      }
      raise fail_adapt(code~, path~, subject?, message=repr(err))
    }
  }
}

///|
priv struct AdaptCtx {
  limits : Limits
  mut record_count : Int32
}

///|
fn AdaptCtx::bump_record(
  self : AdaptCtx,
  path : @model.JsonPointer,
) -> Unit raise AdaptFail {
  self.record_count = self.record_count + 1
  if self.record_count > self.limits.max_records {
    raise fail_adapt(
      code="resource_limit_exceeded",
      path~,
      message="record count exceeds limit of " +
        self.limits.max_records.to_string(),
    )
  }
}

///|
fn expect_object(
  json : Json,
  path : @model.JsonPointer,
) -> Map[String, Json] raise AdaptFail {
  match json {
    Object(map) => map
    _ => raise fail_adapt(code="invalid_type", path~, message="expected object")
  }
}

///|
fn expect_array(
  json : Json,
  path : @model.JsonPointer,
) -> Array[Json] raise AdaptFail {
  match json {
    Array(items) => items
    _ => raise fail_adapt(code="invalid_type", path~, message="expected array")
  }
}

///|
fn expect_string(
  json : Json,
  path : @model.JsonPointer,
) -> String raise AdaptFail {
  match json {
    String(s) => s
    _ => raise fail_adapt(code="invalid_type", path~, message="expected string")
  }
}

///|
fn expect_bool(json : Json, path : @model.JsonPointer) -> Bool raise AdaptFail {
  match json {
    True => true
    False => false
    _ =>
      raise fail_adapt(code="invalid_type", path~, message="expected boolean")
  }
}

///|
fn require_field(
  obj : Map[String, Json],
  key : String,
  obj_path : @model.JsonPointer,
) -> (Json, @model.JsonPointer) raise AdaptFail {
  let field_path = @diagnostic.pointer_child(obj_path, key)
  match obj.get(key) {
    Some(v) => (v, field_path)
    None =>
      raise fail_adapt(
        code="missing_field",
        path=field_path,
        message="missing required field: " + key,
      )
  }
}

///|
fn to_json_value(
  json : Json,
  path : @model.JsonPointer,
) -> @model.JsonValue raise AdaptFail {
  match json {
    Null => @model.JsonValue::null()
    True => @model.JsonValue::boolean(true)
    False => @model.JsonValue::boolean(false)
    Number(n, repr~) =>
      lift_model(() => @model.JsonValue::number(n, repr?), path~)
    String(s) => @model.JsonValue::string(s)
    Array(items) => {
      let out : Array[@model.JsonValue] = []
      for i, item in items {
        out.push(to_json_value(item, @diagnostic.pointer_index(path, i)))
      }
      @model.JsonValue::array(out)
    }
    Object(entries) => {
      let pairs : Array[(String, @model.JsonValue)] = []
      for k, v in entries {
        pairs.push((k, to_json_value(v, @diagnostic.pointer_child(path, k))))
      }
      lift_model(() => @model.JsonValue::object(pairs), path~)
    }
  }
}

///|
fn profile_payload(
  json : Json,
  path : @model.JsonPointer,
) -> @model.ProfilePayload raise AdaptFail {
  let raw = to_json_value(json, path)
  lift_model(
    () => @model.ProfilePayload::new(profile=telora_profile, raw~),
    path~,
  )
}

///|
fn lower_optional_string(
  obj : Map[String, Json],
  key : String,
  parent_ptr : @model.JsonPointer,
) -> @model.Fact[String?] raise AdaptFail {
  match obj.get(key) {
    None =>
      @model.Fact::unavailable(
        @model.UnavailableReason::Omitted,
        at=@model.EvidencePaths::single(parent_ptr),
      )
    Some(Null) =>
      @model.Fact::known(
        None,
        at=@model.EvidencePaths::single(
          @diagnostic.pointer_child(parent_ptr, key),
        ),
      )
    Some(String(s)) =>
      @model.Fact::known(
        Some(s),
        at=@model.EvidencePaths::single(
          @diagnostic.pointer_child(parent_ptr, key),
        ),
      )
    Some(_) =>
      raise fail_adapt(
        code="invalid_type",
        path=@diagnostic.pointer_child(parent_ptr, key),
        message="expected string or null for " + key,
      )
  }
}

///|
fn lower_optional_bool(
  obj : Map[String, Json],
  key : String,
  parent_ptr : @model.JsonPointer,
) -> @model.Fact[Bool] raise AdaptFail {
  match obj.get(key) {
    None =>
      @model.Fact::unavailable(
        @model.UnavailableReason::Omitted,
        at=@model.EvidencePaths::single(parent_ptr),
      )
    Some(v) => {
      let ptr = @diagnostic.pointer_child(parent_ptr, key)
      @model.Fact::known(
        expect_bool(v, ptr),
        at=@model.EvidencePaths::single(ptr),
      )
    }
  }
}

///|
fn lower_type_descriptor(
  json : Json,
  path : @model.JsonPointer,
) -> @model.TypeDescriptor raise AdaptFail {
  match json {
    String(name) =>
      lift_model(() => @model.TypeDescriptor::nominal(name), path~)
    Object(_) => @model.TypeDescriptor::structured(profile_payload(json, path))
    _ =>
      raise fail_adapt(
        code="invalid_type",
        path~,
        message="expected nominal type string or structured type object",
      )
  }
}

///|
fn lower_optional_profile_object(
  obj : Map[String, Json],
  key : String,
  parent_ptr : @model.JsonPointer,
) -> @model.Fact[@model.ProfilePayload?] raise AdaptFail {
  let ptr = @diagnostic.pointer_child(parent_ptr, key)
  match obj.get(key) {
    None =>
      @model.Fact::unavailable(
        @model.UnavailableReason::Omitted,
        at=@model.EvidencePaths::single(parent_ptr),
      )
    Some(Null) => @model.Fact::known(None, at=@model.EvidencePaths::single(ptr))
    Some(Object(_) as value) =>
      @model.Fact::known(
        Some(profile_payload(value, ptr)),
        at=@model.EvidencePaths::single(ptr),
      )
    Some(_) =>
      raise fail_adapt(
        code="invalid_type",
        path=ptr,
        message="expected object or null for " + key,
      )
  }
}

///|
fn lower_cardinality(
  json : Json,
  path : @model.JsonPointer,
) -> @model.Cardinality raise AdaptFail {
  match json {
    String(tag) =>
      match tag {
        "Optional" => @model.Cardinality::ZeroOrOne
        "One" | "Required" | "ExactlyOne" => @model.Cardinality::One
        "Many0" | "Many" | "ZeroOrMore" => @model.Cardinality::ZeroOrMore
        "Many1" | "OneOrMore" => @model.Cardinality::OneOrMore
        _ => @model.Cardinality::Opaque(profile_payload(json, path))
      }
    _ => @model.Cardinality::Opaque(profile_payload(json, path))
  }
}

///|
fn lower_link_direction(
  json : Json,
  path : @model.JsonPointer,
) -> @model.LinkDirection raise AdaptFail {
  match json {
    String(tag) =>
      match tag {
        "Undirected" => @model.LinkDirection::Undirected
        "Directed" => @model.LinkDirection::AToZ
        "Bidirectional" => @model.LinkDirection::Bidirectional
        _ => @model.LinkDirection::Opaque(profile_payload(json, path))
      }
    _ => @model.LinkDirection::Opaque(profile_payload(json, path))
  }
}

///|
fn lower_match_key(
  ctx : AdaptCtx,
  json : Json,
  path : @model.JsonPointer,
  from_ds : String,
  to_ds : String,
  depth : Int32,
) -> @model.MatchKey raise AdaptFail {
  if depth > ctx.limits.max_expression_depth {
    raise fail_adapt(
      code="resource_limit_exceeded",
      path~,
      message="match key depth exceeds limit of " +
        ctx.limits.max_expression_depth.to_string(),
    )
  }
  let obj = expect_object(json, path)
  let (op_json, op_ptr) = require_field(obj, "op", path)
  let op = expect_string(op_json, op_ptr)
  match op {
    "eq" => {
      let (f_json, f_ptr) = require_field(obj, "from", path)
      let from_field = expect_string(f_json, f_ptr)
      let (t_json, t_ptr) = require_field(obj, "to", path)
      let to_field = expect_string(t_json, t_ptr)
      let from_ref = lift_model(
        () => @model.FieldRef::new(dataset_id=from_ds, local_id=from_field),
        path=f_ptr,
      )
      let to_ref = lift_model(
        () => @model.FieldRef::new(dataset_id=to_ds, local_id=to_field),
        path=t_ptr,
      )
      @model.MatchKey::eq(from=from_ref, to=to_ref)
    }
    "and" | "or" => {
      let (inputs_json, inputs_ptr) = require_field(obj, "inputs", path)
      let raw_inputs = expect_array(inputs_json, inputs_ptr)
      if raw_inputs.is_empty() {
        raise fail_adapt(
          code="invalid_arity",
          path=inputs_ptr,
          message="match key '" + op + "' requires at least one operand",
        )
      }
      let out : Array[@model.MatchKey] = []
      for i, item in raw_inputs {
        out.push(
          lower_match_key(
            ctx,
            item,
            @diagnostic.pointer_index(inputs_ptr, i),
            from_ds,
            to_ds,
            depth + 1,
          ),
        )
      }
      lift_model(
        () => {
          if op == "and" {
            @model.MatchKey::and_(out)
          } else {
            @model.MatchKey::or_(out)
          }
        },
        path=inputs_ptr,
      )
    }
    "prefer" => {
      let (inputs_json, inputs_ptr) = require_field(obj, "inputs", path)
      let raw_inputs = expect_array(inputs_json, inputs_ptr)
      if raw_inputs.length() != 2 {
        raise fail_adapt(
          code="invalid_arity",
          path=inputs_ptr,
          message="match key 'prefer' requires exactly 2 operands",
        )
      }
      let primary = lower_match_key(
        ctx,
        raw_inputs[0],
        @diagnostic.pointer_index(inputs_ptr, 0),
        from_ds,
        to_ds,
        depth + 1,
      )
      let fallback = lower_match_key(
        ctx,
        raw_inputs[1],
        @diagnostic.pointer_index(inputs_ptr, 1),
        from_ds,
        to_ds,
        depth + 1,
      )
      @model.MatchKey::prefer(primary~, fallback~)
    }
    _ => @model.MatchKey::opaque_(profile_payload(json, path))
  }
}

///|
fn lower_guard_input(
  json : Json,
  path : @model.JsonPointer,
) -> @model.TypedLiteral raise AdaptFail {
  match json {
    Null => @model.TypedLiteral::null()
    True => @model.TypedLiteral::boolean(true)
    False => @model.TypedLiteral::boolean(false)
    String(s) => @model.TypedLiteral::string(s)
    Number(n, repr~) =>
      lift_model(() => @model.TypedLiteral::number(n, repr?), path~)
    Object(map) if map.length() == 1 =>
      match map.get("Text") {
        Some(String(s)) => @model.TypedLiteral::string(s)
        _ =>
          match map.get("Bool") {
            Some(True) => @model.TypedLiteral::boolean(true)
            Some(False) => @model.TypedLiteral::boolean(false)
            _ =>
              match map.get("Int") {
                Some(String(s)) => {
                  let parsed = @string.parse_int64(s, radix=10) catch {
                    _ =>
                      return @model.TypedLiteral::profile(
                        profile_payload(json, path),
                      )
                  }
                  @model.TypedLiteral::int(parsed)
                }
                _ =>
                  match map.get("Number") {
                    Some(Number(n, repr~)) =>
                      lift_model(
                        () => @model.TypedLiteral::number(n, repr?),
                        path=@diagnostic.pointer_child(path, "Number"),
                      )
                    _ =>
                      match map.get("Float") {
                        Some(Number(n, repr~)) =>
                          lift_model(
                            () => @model.TypedLiteral::number(n, repr?),
                            path=@diagnostic.pointer_child(path, "Float"),
                          )
                        _ =>
                          @model.TypedLiteral::profile(
                            profile_payload(json, path),
                          )
                      }
                  }
              }
          }
      }
    _ => @model.TypedLiteral::profile(profile_payload(json, path))
  }
}

///|
fn lower_guard_expr(
  ctx : AdaptCtx,
  json : Json,
  path : @model.JsonPointer,
  default_ds : String,
  from_ds : String,
  to_ds : String,
  depth : Int32,
) -> @model.Guard raise AdaptFail {
  if depth > ctx.limits.max_expression_depth {
    raise fail_adapt(
      code="resource_limit_exceeded",
      path~,
      message="guard depth exceeds limit of " +
        ctx.limits.max_expression_depth.to_string(),
    )
  }
  let obj = expect_object(json, path)
  match obj.get("any") {
    Some(arr_json) => {
      let arr_ptr = @diagnostic.pointer_child(path, "any")
      let items = expect_array(arr_json, arr_ptr)
      if items.is_empty() {
        raise fail_adapt(
          code="invalid_arity",
          path=arr_ptr,
          message="guard 'any' requires at least one operand",
        )
      }
      let out : Array[@model.Guard] = []
      for i, item in items {
        out.push(
          lower_guard_expr(
            ctx,
            item,
            @diagnostic.pointer_index(arr_ptr, i),
            default_ds,
            from_ds,
            to_ds,
            depth + 1,
          ),
        )
      }
      return lift_model(() => @model.Guard::any(out), path=arr_ptr)
    }
    None => ()
  }
  match obj.get("all") {
    Some(arr_json) => {
      let arr_ptr = @diagnostic.pointer_child(path, "all")
      let items = expect_array(arr_json, arr_ptr)
      if items.is_empty() {
        raise fail_adapt(
          code="invalid_arity",
          path=arr_ptr,
          message="guard 'all' requires at least one operand",
        )
      }
      let out : Array[@model.Guard] = []
      for i, item in items {
        out.push(
          lower_guard_expr(
            ctx,
            item,
            @diagnostic.pointer_index(arr_ptr, i),
            default_ds,
            from_ds,
            to_ds,
            depth + 1,
          ),
        )
      }
      return lift_model(() => @model.Guard::all(out), path=arr_ptr)
    }
    None => ()
  }
  match obj.get("to") {
    Some(inner) =>
      return lower_guard_expr(
        ctx,
        inner,
        @diagnostic.pointer_child(path, "to"),
        to_ds,
        from_ds,
        to_ds,
        depth + 1,
      )
    None => ()
  }
  match obj.get("from") {
    Some(inner) =>
      return lower_guard_expr(
        ctx,
        inner,
        @diagnostic.pointer_child(path, "from"),
        from_ds,
        from_ds,
        to_ds,
        depth + 1,
      )
    None => ()
  }
  match (obj.get("field"), obj.get("op"), obj.get("input")) {
    (Some(f_json), Some(op_json), Some(in_json)) => {
      let f_ptr = @diagnostic.pointer_child(path, "field")
      let op_ptr = @diagnostic.pointer_child(path, "op")
      let field_name = expect_string(f_json, f_ptr)
      let operator = expect_string(op_json, op_ptr)
      let operand = lift_model(
        () => @model.FieldRef::new(dataset_id=default_ds, local_id=field_name),
        path=f_ptr,
      )
      let input = lower_guard_input(
        in_json,
        @diagnostic.pointer_child(path, "input"),
      )
      lift_model(
        () => @model.Guard::comparison(operand~, operator~, input~),
        path=op_ptr,
      )
    }
    _ => @model.Guard::opaque_(profile_payload(json, path))
  }
}

///|
fn lower_guard_fact(
  ctx : AdaptCtx,
  obj : Map[String, Json],
  parent_ptr : @model.JsonPointer,
  default_ds : String,
  from_ds : String,
  to_ds : String,
) -> @model.Fact[@model.Guard?] raise AdaptFail {
  match obj.get("guard") {
    None =>
      @model.Fact::unavailable(
        @model.UnavailableReason::Omitted,
        at=@model.EvidencePaths::single(parent_ptr),
      )
    Some(Null) =>
      @model.Fact::known(
        None,
        at=@model.EvidencePaths::single(
          @diagnostic.pointer_child(parent_ptr, "guard"),
        ),
      )
    Some(guard_json) => {
      let guard_ptr = @diagnostic.pointer_child(parent_ptr, "guard")
      let lowered = lower_guard_expr(
        ctx, guard_json, guard_ptr, default_ds, from_ds, to_ds, 0,
      )
      @model.Fact::known(
        Some(lowered),
        at=@model.EvidencePaths::single(guard_ptr),
      )
    }
  }
}

///|
priv struct DeclRel {
  from_ds : String
  to_ds : String
  from_role : String?
  to_role : String?
  from_role_ptr : @model.JsonPointer
  to_role_ptr : @model.JsonPointer
  decl_ptr : @model.JsonPointer
}

///|
priv struct DeclAlternative {
  choices : Json?
  choices_ptr : @model.JsonPointer
}

///|
priv struct RelationDeclarations {
  direct : Map[String, Array[DeclRel]]
  alternatives : Map[String, DeclAlternative?]
}

///|
fn alternative_endpoint_matches(endpoint : Json?, dataset : String) -> Bool {
  endpoint is Some(Object(endpoint_obj)) &&
  endpoint_obj.get("dataset") is Some(String(endpoint_dataset)) &&
  endpoint_dataset == dataset &&
  endpoint_obj.get("role") is Some(String(role)) &&
  !role.is_empty()
}

///|
fn DeclAlternative::matches(
  self : DeclAlternative,
  from_ds : String,
  to_ds : String,
) -> Bool {
  guard self.choices is Some(Array(choices)) && !choices.is_empty() else {
    return false
  }
  for choice in choices {
    guard choice is Object(choice_obj) &&
      alternative_endpoint_matches(choice_obj.get("from"), from_ds) &&
      alternative_endpoint_matches(choice_obj.get("to"), to_ds) else {
      return false
    }
  }
  true
}

///|
fn parse_decl_endpoint(
  obj : Map[String, Json],
  side : String,
  decl_ptr : @model.JsonPointer,
) -> (String, String?, @model.JsonPointer) raise AdaptFail {
  let (ep_json, ep_ptr) = require_field(obj, side, decl_ptr)
  let ep_obj = expect_object(ep_json, ep_ptr)
  let (ds_json, ds_ptr) = require_field(ep_obj, "dataset", ep_ptr)
  let ds = expect_string(ds_json, ds_ptr)
  let role_ptr = @diagnostic.pointer_child(ep_ptr, "role")
  let role = match ep_obj.get("role") {
    None | Some(Null) => None
    Some(String(r)) => Some(r)
    Some(_) =>
      raise fail_adapt(
        code="invalid_type",
        path=role_ptr,
        message="expected string or null for role",
      )
  }
  (ds, role, role_ptr)
}

///|
fn resolve_supplemental_roles(
  decls : Array[DeclRel]?,
  alternative : DeclAlternative?,
  rel_ptr : @model.JsonPointer,
  from_ds : String,
  to_ds : String,
  rel_ref : @model.ScopedRef,
) -> (@model.Fact[String?], @model.Fact[String?]) raise AdaptFail {
  match decls {
    None => {
      // Alternative roles belong to individual choices.
      if alternative is Some(decl) && decl.matches(from_ds, to_ds) {
        let at = @model.EvidencePaths::single(decl.choices_ptr)
        return (@model.Fact::known(None, at~), @model.Fact::known(None, at~))
      }
      let at = @model.EvidencePaths::single(rel_ptr)
      (
        @model.Fact::unavailable(@model.UnavailableReason::Omitted, at~),
        @model.Fact::unavailable(@model.UnavailableReason::Omitted, at~),
      )
    }
    Some(entries) => {
      let mut from_val : String? = None
      let mut has_from = false
      let from_ptrs : Array[@model.JsonPointer] = []
      let mut to_val : String? = None
      let mut has_to = false
      let to_ptrs : Array[@model.JsonPointer] = []
      for entry in entries {
        if entry.from_ds != from_ds || entry.to_ds != to_ds {
          raise fail_adapt(
            code="conflicting_facts",
            path=entry.decl_ptr,
            subject=rel_ref,
            message="supplemental relation endpoints disagree with capability relation",
          )
        }
        if !has_from {
          has_from = true
          from_val = entry.from_role
        } else if entry.from_role != from_val {
          raise fail_adapt(
            code="conflicting_facts",
            path=entry.from_role_ptr,
            subject=rel_ref,
            message="conflicting supplemental from.role declarations",
          )
        }
        from_ptrs.push(entry.from_role_ptr)

        if !has_to {
          has_to = true
          to_val = entry.to_role
        } else if entry.to_role != to_val {
          raise fail_adapt(
            code="conflicting_facts",
            path=entry.to_role_ptr,
            subject=rel_ref,
            message="conflicting supplemental to.role declarations",
          )
        }
        to_ptrs.push(entry.to_role_ptr)
      }
      let from_ev = lift_model(
        () => @model.EvidencePaths::new(from_ptrs),
        path=rel_ptr,
      )
      let to_ev = lift_model(
        () => @model.EvidencePaths::new(to_ptrs),
        path=rel_ptr,
      )
      (
        @model.Fact::known(from_val, at=from_ev),
        @model.Fact::known(to_val, at=to_ev),
      )
    }
  }
}

///|
fn lower_field(
  ctx : AdaptCtx,
  ds_id : String,
  json : Json,
  f_ptr : @model.JsonPointer,
) -> @model.Field raise AdaptFail {
  ctx.bump_record(f_ptr)
  let obj = expect_object(json, f_ptr)
  let (name_json, name_ptr) = require_field(obj, "name", f_ptr)
  let name = expect_string(name_json, name_ptr)
  let id = lift_model(
    () => @model.FieldRef::new(dataset_id=ds_id, local_id=name),
    path=name_ptr,
  )
  let subject = @model.ScopedRef::Field(id)
  let at = @model.EvidencePaths::single(f_ptr)
  let persistent_id : @model.Fact[@model.PersistentId?] = @model.Fact::unavailable(
    @model.UnavailableReason::Omitted,
    at~,
  )
  let physical_column = lower_optional_string(obj, "column", f_ptr)

  let (lt_json, lt_ptr) = require_field(obj, "type", f_ptr)
  let logical_type = @model.Fact::known(
    lower_type_descriptor(lt_json, lt_ptr),
    at=@model.EvidencePaths::single(lt_ptr),
  )

  let storage_type : @model.Fact[@model.TypeDescriptor?] = match
    obj.get("storage_type") {
    None =>
      @model.Fact::unavailable(
        @model.UnavailableReason::Omitted,
        at=@model.EvidencePaths::single(f_ptr),
      )
    Some(Null) =>
      @model.Fact::known(
        None,
        at=@model.EvidencePaths::single(
          @diagnostic.pointer_child(f_ptr, "storage_type"),
        ),
      )
    Some(st_json) => {
      let st_ptr = @diagnostic.pointer_child(f_ptr, "storage_type")
      @model.Fact::known(
        Some(lower_type_descriptor(st_json, st_ptr)),
        at=@model.EvidencePaths::single(st_ptr),
      )
    }
  }

  let nullable = lower_optional_bool(obj, "nullable", f_ptr)

  let unit : @model.Fact[String?] = match obj.get("unit") {
    None =>
      @model.Fact::unavailable(
        @model.UnavailableReason::Omitted,
        at=@model.EvidencePaths::single(f_ptr),
      )
    Some(Null) =>
      @model.Fact::known(
        None,
        at=@model.EvidencePaths::single(
          @diagnostic.pointer_child(f_ptr, "unit"),
        ),
      )
    Some(String(u)) =>
      @model.Fact::known(
        Some(u),
        at=@model.EvidencePaths::single(
          @diagnostic.pointer_child(f_ptr, "unit"),
        ),
      )
    Some(Object(unit_obj)) => {
      let unit_ptr = @diagnostic.pointer_child(f_ptr, "unit")
      match unit_obj.get("symbol") {
        Some(String(sym)) =>
          @model.Fact::known(
            Some(sym),
            at=@model.EvidencePaths::single(
              @diagnostic.pointer_child(unit_ptr, "symbol"),
            ),
          )
        _ =>
          raise fail_adapt(
            code="invalid_type",
            path=unit_ptr,
            subject~,
            message="unit object must contain string 'symbol'",
          )
      }
    }
    Some(_) =>
      raise fail_adapt(
        code="invalid_type",
        path=@diagnostic.pointer_child(f_ptr, "unit"),
        subject~,
        message="expected string, unit object, or null for unit",
      )
  }

  let declared_roles : @model.Fact[@model.TokenSet] = match obj.get("roles") {
    None =>
      @model.Fact::unavailable(
        @model.UnavailableReason::Omitted,
        at=@model.EvidencePaths::single(f_ptr),
      )
    Some(roles_json) => {
      let roles_ptr = @diagnostic.pointer_child(f_ptr, "roles")
      let items = expect_array(roles_json, roles_ptr)
      let tokens : Array[String] = []
      for i, item in items {
        tokens.push(
          expect_string(item, @diagnostic.pointer_index(roles_ptr, i)),
        )
      }
      @model.Fact::known(
        lift_model(() => @model.TokenSet::new(tokens), path=roles_ptr, subject~),
        at=@model.EvidencePaths::single(roles_ptr),
      )
    }
  }

  @model.Field::new(
    id~,
    persistent_id~,
    at~,
    physical_column~,
    logical_type~,
    storage_type~,
    nullable~,
    unit~,
    declared_roles~,
    key=lower_optional_bool(obj, "key", f_ptr),
    time=lower_optional_profile_object(obj, "time", f_ptr),
  )
}

///|
fn lower_dimension(
  ctx : AdaptCtx,
  json : Json,
  dim_ptr : @model.JsonPointer,
) -> (String, @model.Dimension) raise AdaptFail {
  ctx.bump_record(dim_ptr)
  let obj = expect_object(json, dim_ptr)
  let (ds_json, ds_ptr) = require_field(obj, "dataset", dim_ptr)
  let ds_id = expect_string(ds_json, ds_ptr)
  let (id_json, id_ptr) = require_field(obj, "id", dim_ptr)
  let dim_id = expect_string(id_json, id_ptr)
  let id = lift_model(
    () => @model.DimensionRef::new(dataset_id=ds_id, local_id=dim_id),
    path=dim_ptr,
  )
  let subject = @model.ScopedRef::Dimension(id)
  let at = @model.EvidencePaths::single(dim_ptr)
  let persistent_id : @model.Fact[@model.PersistentId?] = @model.Fact::unavailable(
    @model.UnavailableReason::Omitted,
    at~,
  )
  let symbol = @model.Fact::known(
    dim_id,
    at=@model.EvidencePaths::single(id_ptr),
  )

  let source_field : @model.Fact[@model.FieldRef?] = match obj.get("field") {
    None => @model.Fact::unavailable(@model.UnavailableReason::Omitted, at~)
    Some(Null) =>
      @model.Fact::known(
        None,
        at=@model.EvidencePaths::single(
          @diagnostic.pointer_child(dim_ptr, "field"),
        ),
      )
    Some(String(f_name)) => {
      let f_ptr = @diagnostic.pointer_child(dim_ptr, "field")
      let f_ref = lift_model(
        () => @model.FieldRef::new(dataset_id=ds_id, local_id=f_name),
        path=f_ptr,
        subject~,
      )
      @model.Fact::known(Some(f_ref), at=@model.EvidencePaths::single(f_ptr))
    }
    Some(_) =>
      raise fail_adapt(
        code="invalid_type",
        path=@diagnostic.pointer_child(dim_ptr, "field"),
        subject~,
        message="expected field name string or null",
      )
  }

  let (ot_json, ot_ptr) = require_field(obj, "output_type", dim_ptr)
  let output_type = @model.Fact::known(
    lower_type_descriptor(ot_json, ot_ptr),
    at=@model.EvidencePaths::single(ot_ptr),
  )

  let groupable = lower_optional_bool(obj, "groupable", dim_ptr)
  let filterable = lower_optional_bool(obj, "filterable", dim_ptr)
  let computed = if obj.contains("computed") {
    Some(lower_optional_bool(obj, "computed", dim_ptr))
  } else {
    None
  }
  let projectable = lower_optional_bool(obj, "projectable", dim_ptr)

  let operators : @model.Fact[@model.TokenSet] = match obj.get("ops") {
    None => @model.Fact::unavailable(@model.UnavailableReason::Omitted, at~)
    Some(ops_json) => {
      let ops_ptr = @diagnostic.pointer_child(dim_ptr, "ops")
      let items = expect_array(ops_json, ops_ptr)
      let tokens : Array[String] = []
      for i, item in items {
        tokens.push(expect_string(item, @diagnostic.pointer_index(ops_ptr, i)))
      }
      @model.Fact::known(
        lift_model(() => @model.TokenSet::new(tokens), path=ops_ptr, subject~),
        at=@model.EvidencePaths::single(ops_ptr),
      )
    }
  }

  let utc_bucket : @model.Fact[String?] = match obj.get("utc_bucket") {
    None => @model.Fact::unavailable(@model.UnavailableReason::Omitted, at~)
    Some(Null) =>
      @model.Fact::known(
        None,
        at=@model.EvidencePaths::single(
          @diagnostic.pointer_child(dim_ptr, "utc_bucket"),
        ),
      )
    Some(String(u)) =>
      @model.Fact::known(
        Some(u),
        at=@model.EvidencePaths::single(
          @diagnostic.pointer_child(dim_ptr, "utc_bucket"),
        ),
      )
    Some(Object(utc_obj)) => {
      let utc_ptr = @diagnostic.pointer_child(dim_ptr, "utc_bucket")
      match utc_obj.get("unit") {
        Some(String(unit_str)) =>
          @model.Fact::known(
            Some(unit_str),
            at=@model.EvidencePaths::single(
              @diagnostic.pointer_child(utc_ptr, "unit"),
            ),
          )
        _ =>
          raise fail_adapt(
            code="invalid_type",
            path=utc_ptr,
            subject~,
            message="utc_bucket object must contain string 'unit'",
          )
      }
    }
    Some(_) =>
      raise fail_adapt(
        code="invalid_type",
        path=@diagnostic.pointer_child(dim_ptr, "utc_bucket"),
        subject~,
        message="expected string, utc_bucket object, or null",
      )
  }

  (
    ds_id,
    @model.Dimension::new(
      id~,
      persistent_id~,
      at~,
      symbol~,
      source_field~,
      output_type~,
      groupable~,
      filterable~,
      projectable~,
      operators~,
      utc_bucket~,
      computed?,
    ),
  )
}

///|
fn lower_measure(
  ctx : AdaptCtx,
  json : Json,
  m_ptr : @model.JsonPointer,
) -> (String, @model.Measure) raise AdaptFail {
  ctx.bump_record(m_ptr)
  let obj = expect_object(json, m_ptr)
  let (ds_json, ds_ptr) = require_field(obj, "dataset", m_ptr)
  let ds_id = expect_string(ds_json, ds_ptr)
  let (id_json, id_ptr) = require_field(obj, "id", m_ptr)
  let m_id = expect_string(id_json, id_ptr)
  let id = lift_model(
    () => @model.MeasureRef::new(dataset_id=ds_id, local_id=m_id),
    path=m_ptr,
  )
  let subject = @model.ScopedRef::Measure(id)
  let at = @model.EvidencePaths::single(m_ptr)
  let persistent_id : @model.Fact[@model.PersistentId?] = @model.Fact::unavailable(
    @model.UnavailableReason::Omitted,
    at~,
  )
  let symbol = @model.Fact::known(m_id, at=@model.EvidencePaths::single(id_ptr))

  let anchor : @model.Fact[@model.FieldRef?] = match obj.get("anchor_field") {
    None => @model.Fact::unavailable(@model.UnavailableReason::Omitted, at~)
    Some(Null) =>
      @model.Fact::known(
        None,
        at=@model.EvidencePaths::single(
          @diagnostic.pointer_child(m_ptr, "anchor_field"),
        ),
      )
    Some(String(f_name)) => {
      let a_ptr = @diagnostic.pointer_child(m_ptr, "anchor_field")
      let f_ref = lift_model(
        () => @model.FieldRef::new(dataset_id=ds_id, local_id=f_name),
        path=a_ptr,
        subject~,
      )
      @model.Fact::known(Some(f_ref), at=@model.EvidencePaths::single(a_ptr))
    }
    Some(_) =>
      raise fail_adapt(
        code="invalid_type",
        path=@diagnostic.pointer_child(m_ptr, "anchor_field"),
        subject~,
        message="expected anchor field string or null",
      )
  }

  let (agg_json, agg_ptr) = require_field(obj, "aggregate", m_ptr)
  let aggregation = @model.Fact::known(
    expect_string(agg_json, agg_ptr),
    at=@model.EvidencePaths::single(agg_ptr),
  )

  let lower_opt_profile = (key : String) => {
    match obj.get(key) {
      None => @model.Fact::unavailable(@model.UnavailableReason::Omitted, at~)
      Some(Null) =>
        @model.Fact::known(
          None,
          at=@model.EvidencePaths::single(@diagnostic.pointer_child(m_ptr, key)),
        )
      Some(v) => {
        let p = @diagnostic.pointer_child(m_ptr, key)
        @model.Fact::known(
          Some(profile_payload(v, p)),
          at=@model.EvidencePaths::single(p),
        )
      }
    }
  }

  let sampling = lower_opt_profile("sampling")
  let statistics = lower_opt_profile("statistics")

  (
    ds_id,
    @model.Measure::new(
      id~,
      persistent_id~,
      at~,
      symbol~,
      anchor~,
      aggregation~,
      sampling~,
      statistics~,
    ),
  )
}

///|
fn lower_dataset(
  ctx : AdaptCtx,
  json : Json,
  ds_ptr : @model.JsonPointer,
  dims_by_ds : Map[String, Array[@model.Dimension]],
  dims_listing_at : @model.EvidencePaths,
  dims_missing : Bool,
  meas_by_ds : Map[String, Array[@model.Measure]],
  meas_listing_at : @model.EvidencePaths,
  meas_missing : Bool,
) -> @model.Dataset raise AdaptFail {
  ctx.bump_record(ds_ptr)
  let obj = expect_object(json, ds_ptr)
  let (id_json, id_ptr) = require_field(obj, "id", ds_ptr)
  let ds_id_str = expect_string(id_json, id_ptr)
  let id = lift_model(() => @model.DatasetRef::new(ds_id_str), path=id_ptr)
  let subject = @model.ScopedRef::Dataset(id)
  let at = @model.EvidencePaths::single(ds_ptr)
  let persistent_id : @model.Fact[@model.PersistentId?] = @model.Fact::unavailable(
    @model.UnavailableReason::Omitted,
    at~,
  )
  let symbol = @model.Fact::known(
    ds_id_str,
    at=@model.EvidencePaths::single(id_ptr),
  )

  let (kind_json, kind_ptr) = require_field(obj, "kind", ds_ptr)
  let kind = @model.Fact::known(
    expect_string(kind_json, kind_ptr),
    at=@model.EvidencePaths::single(kind_ptr),
  )

  let source = lower_optional_string(obj, "source", ds_ptr)

  let subjects : @model.Fact[ReadOnlyArray[@model.SubjectBinding]] = match
    obj.get("subjects") {
    None => @model.Fact::unavailable(@model.UnavailableReason::Omitted, at~)
    Some(subj_json) => {
      let subj_ptr = @diagnostic.pointer_child(ds_ptr, "subjects")
      let raw_items = expect_array(subj_json, subj_ptr)
      let bindings : Array[@model.SubjectBinding] = []
      for i, item in raw_items {
        let item_ptr = @diagnostic.pointer_index(subj_ptr, i)
        match item {
          String(s) =>
            bindings.push(
              lift_model(
                () => @model.SubjectBinding::new(entity=s),
                path=item_ptr,
                subject~,
              ),
            )
          Object(subj_obj) => {
            let (ent_json, ent_ptr) = require_field(
              subj_obj, "entity", item_ptr,
            )
            let entity = expect_string(ent_json, ent_ptr)
            let field : @model.FieldRef? = match subj_obj.get("field") {
              None | Some(Null) => None
              Some(String(fname)) => {
                let fld_ptr = @diagnostic.pointer_child(item_ptr, "field")
                Some(
                  lift_model(
                    () => {
                      @model.FieldRef::new(dataset_id=ds_id_str, local_id=fname)
                    },
                    path=fld_ptr,
                    subject~,
                  ),
                )
              }
              Some(_) =>
                raise fail_adapt(
                  code="invalid_type",
                  path=@diagnostic.pointer_child(item_ptr, "field"),
                  subject~,
                  message="expected field name string or null for subject binding",
                )
            }
            bindings.push(
              lift_model(
                () => {
                  match field {
                    Some(f) => @model.SubjectBinding::new(entity~, field=f)
                    None => @model.SubjectBinding::new(entity~)
                  }
                },
                path=ent_ptr,
                subject~,
              ),
            )
          }
          _ =>
            raise fail_adapt(
              code="invalid_type",
              path=item_ptr,
              subject~,
              message="expected subject object or string",
            )
        }
      }
      @model.Fact::known(
        ReadOnlyArray::from_array(bindings),
        at=@model.EvidencePaths::single(subj_ptr),
      )
    }
  }

  let grain : @model.Fact[ReadOnlyArray[@model.FieldRef]] = match
    obj.get("grain") {
    None => @model.Fact::unavailable(@model.UnavailableReason::Omitted, at~)
    Some(grain_json) => {
      let grain_ptr = @diagnostic.pointer_child(ds_ptr, "grain")
      let raw_grain = expect_array(grain_json, grain_ptr)
      let refs : Array[@model.FieldRef] = []
      for i, item in raw_grain {
        let item_ptr = @diagnostic.pointer_index(grain_ptr, i)
        let fname = expect_string(item, item_ptr)
        refs.push(
          lift_model(
            () => @model.FieldRef::new(dataset_id=ds_id_str, local_id=fname),
            path=item_ptr,
            subject~,
          ),
        )
      }
      @model.Fact::known(
        ReadOnlyArray::from_array(refs),
        at=@model.EvidencePaths::single(grain_ptr),
      )
    }
  }

  let scope : @model.Fact[@model.ProfilePayload?] = match obj.get("scope") {
    None => @model.Fact::unavailable(@model.UnavailableReason::Omitted, at~)
    Some(Null) =>
      @model.Fact::known(
        None,
        at=@model.EvidencePaths::single(
          @diagnostic.pointer_child(ds_ptr, "scope"),
        ),
      )
    Some(Array(items)) if items.is_empty() =>
      @model.Fact::known(
        None,
        at=@model.EvidencePaths::single(
          @diagnostic.pointer_child(ds_ptr, "scope"),
        ),
      )
    Some(v) => {
      let scope_ptr = @diagnostic.pointer_child(ds_ptr, "scope")
      @model.Fact::known(
        Some(profile_payload(v, scope_ptr)),
        at=@model.EvidencePaths::single(scope_ptr),
      )
    }
  }

  let parent : @model.Fact[@model.DatasetRef?] = @model.Fact::unavailable(
    @model.UnavailableReason::Omitted,
    at~,
  )

  let clock : @model.Fact[@model.ProfilePayload?] = match obj.get("clock") {
    None => @model.Fact::unavailable(@model.UnavailableReason::Omitted, at~)
    Some(Null) =>
      @model.Fact::known(
        None,
        at=@model.EvidencePaths::single(
          @diagnostic.pointer_child(ds_ptr, "clock"),
        ),
      )
    Some(v) => {
      let clock_ptr = @diagnostic.pointer_child(ds_ptr, "clock")
      @model.Fact::known(
        Some(profile_payload(v, clock_ptr)),
        at=@model.EvidencePaths::single(clock_ptr),
      )
    }
  }

  let group_identity = lower_optional_profile_object(
    obj, "group_identity", ds_ptr,
  )
  let samples : @model.Fact[@model.ProfilePayload] = match obj.get("samples") {
    None => @model.Fact::unavailable(@model.UnavailableReason::Omitted, at~)
    Some(value) => {
      let ptr = @diagnostic.pointer_child(ds_ptr, "samples")
      ignore(expect_array(value, ptr))
      @model.Fact::known(
        profile_payload(value, ptr),
        at=@model.EvidencePaths::single(ptr),
      )
    }
  }

  let fields : @model.Listing[@model.Field] = match obj.get("fields") {
    None =>
      @model.Listing::unavailable(reason=@model.UnavailableReason::Omitted, at~)
    Some(fields_json) => {
      let fields_ptr = @diagnostic.pointer_child(ds_ptr, "fields")
      let raw_fields = expect_array(fields_json, fields_ptr)
      let lowered_fields : Array[@model.Field] = []
      for j, item in raw_fields {
        lowered_fields.push(
          lower_field(
            ctx,
            ds_id_str,
            item,
            @diagnostic.pointer_index(fields_ptr, j),
          ),
        )
      }
      @model.Listing::partial(
        lowered_fields,
        reason=@model.UnavailableReason::Unsupported,
        at=@model.EvidencePaths::single(fields_ptr),
      )
    }
  }

  let dimensions : @model.Listing[@model.Dimension] = if dims_missing {
    @model.Listing::unavailable(
      reason=@model.UnavailableReason::Omitted,
      at=dims_listing_at,
    )
  } else {
    let items = match dims_by_ds.get(ds_id_str) {
      Some(arr) => arr
      None => []
    }
    @model.Listing::partial(
      items,
      reason=@model.UnavailableReason::Unsupported,
      at=dims_listing_at,
    )
  }

  let measures : @model.Listing[@model.Measure] = if meas_missing {
    @model.Listing::unavailable(
      reason=@model.UnavailableReason::Omitted,
      at=meas_listing_at,
    )
  } else {
    let items = match meas_by_ds.get(ds_id_str) {
      Some(arr) => arr
      None => []
    }
    @model.Listing::partial(
      items,
      reason=@model.UnavailableReason::Unsupported,
      at=meas_listing_at,
    )
  }

  @model.Dataset::new(
    id~,
    persistent_id~,
    at~,
    symbol~,
    kind~,
    source~,
    subjects~,
    grain~,
    scope~,
    parent~,
    clock~,
    fields~,
    dimensions~,
    measures~,
    group_identity~,
    samples~,
  )
}

///|
fn lower_relation(
  ctx : AdaptCtx,
  json : Json,
  rel_ptr : @model.JsonPointer,
  declarations : RelationDeclarations,
) -> @model.Relation raise AdaptFail {
  ctx.bump_record(rel_ptr)
  let obj = expect_object(json, rel_ptr)
  let (id_json, id_ptr) = require_field(obj, "id", rel_ptr)
  let rel_id_str = expect_string(id_json, id_ptr)
  let id = lift_model(() => @model.RelationRef::new(rel_id_str), path=id_ptr)
  let subject = @model.ScopedRef::Relation(id)
  let at = @model.EvidencePaths::single(rel_ptr)
  let persistent_id : @model.Fact[@model.PersistentId?] = @model.Fact::unavailable(
    @model.UnavailableReason::Omitted,
    at~,
  )

  let (from_json, from_ptr) = require_field(obj, "from_dataset", rel_ptr)
  let from_ds_str = expect_string(from_json, from_ptr)
  let from_ds = lift_model(
    () => @model.DatasetRef::new(from_ds_str),
    path=from_ptr,
    subject~,
  )
  let from = @model.Fact::known(
    from_ds,
    at=@model.EvidencePaths::single(from_ptr),
  )

  let (to_json, to_ptr) = require_field(obj, "to_dataset", rel_ptr)
  let to_ds_str = expect_string(to_json, to_ptr)
  let to_ds = lift_model(
    () => @model.DatasetRef::new(to_ds_str),
    path=to_ptr,
    subject~,
  )
  let to = @model.Fact::known(to_ds, at=@model.EvidencePaths::single(to_ptr))

  let (from_cardinality, to_cardinality) = match obj.get("cardinality") {
    None =>
      (
        @model.Fact::unavailable(@model.UnavailableReason::Omitted, at~),
        @model.Fact::unavailable(@model.UnavailableReason::Omitted, at~),
      )
    Some(card_json) => {
      let card_ptr = @diagnostic.pointer_child(rel_ptr, "cardinality")
      let card_obj = expect_object(card_json, card_ptr)
      let fc = match card_obj.get("from") {
        None =>
          @model.Fact::unavailable(
            @model.UnavailableReason::Omitted,
            at=@model.EvidencePaths::single(card_ptr),
          )
        Some(v) => {
          let p = @diagnostic.pointer_child(card_ptr, "from")
          @model.Fact::known(
            lower_cardinality(v, p),
            at=@model.EvidencePaths::single(p),
          )
        }
      }
      let tc = match card_obj.get("to") {
        None =>
          @model.Fact::unavailable(
            @model.UnavailableReason::Omitted,
            at=@model.EvidencePaths::single(card_ptr),
          )
        Some(v) => {
          let p = @diagnostic.pointer_child(card_ptr, "to")
          @model.Fact::known(
            lower_cardinality(v, p),
            at=@model.EvidencePaths::single(p),
          )
        }
      }
      (fc, tc)
    }
  }

  let key : @model.Fact[@model.MatchKey] = match obj.get("key") {
    None => @model.Fact::unavailable(@model.UnavailableReason::Omitted, at~)
    Some(key_json) => {
      let key_ptr = @diagnostic.pointer_child(rel_ptr, "key")
      let lowered = lower_match_key(
        ctx, key_json, key_ptr, from_ds_str, to_ds_str, 0,
      )
      @model.Fact::known(lowered, at=@model.EvidencePaths::single(key_ptr))
    }
  }

  let guard_ = lower_guard_fact(
    ctx, obj, rel_ptr, from_ds_str, from_ds_str, to_ds_str,
  )

  let (from_role, to_role) = resolve_supplemental_roles(
    declarations.direct.get(rel_id_str),
    declarations.alternatives.get(rel_id_str).unwrap_or(None),
    rel_ptr,
    from_ds_str,
    to_ds_str,
    subject,
  )

  @model.Relation::new(
    id~,
    persistent_id~,
    at~,
    from~,
    to~,
    from_cardinality~,
    to_cardinality~,
    key~,
    guard_~,
    from_role~,
    to_role~,
  )
}

///|
fn lower_link(
  ctx : AdaptCtx,
  json : Json,
  lnk_ptr : @model.JsonPointer,
) -> @model.Link raise AdaptFail {
  ctx.bump_record(lnk_ptr)
  let obj = expect_object(json, lnk_ptr)
  let (id_json, id_ptr) = require_field(obj, "id", lnk_ptr)
  let link_id_str = expect_string(id_json, id_ptr)
  let id = lift_model(() => @model.LinkRef::new(link_id_str), path=id_ptr)
  let subject = @model.ScopedRef::Link(id)
  let at = @model.EvidencePaths::single(lnk_ptr)
  let persistent_id : @model.Fact[@model.PersistentId?] = @model.Fact::unavailable(
    @model.UnavailableReason::Omitted,
    at~,
  )

  let (hub_json, hub_ptr) = require_field(obj, "hub", lnk_ptr)
  let hub_str = expect_string(hub_json, hub_ptr)
  let hub = @model.Fact::known(
    lift_model(() => @model.DatasetRef::new(hub_str), path=hub_ptr, subject~),
    at=@model.EvidencePaths::single(hub_ptr),
  )

  let (part_json, part_ptr) = require_field(obj, "participant", lnk_ptr)
  let part_str = expect_string(part_json, part_ptr)
  let participant = @model.Fact::known(
    lift_model(() => @model.DatasetRef::new(part_str), path=part_ptr, subject~),
    at=@model.EvidencePaths::single(part_ptr),
  )

  let lower_rel_end = (key : String) => {
    match obj.get(key) {
      None => @model.Fact::unavailable(@model.UnavailableReason::Omitted, at~)
      Some(Null) =>
        @model.Fact::known(
          None,
          at=@model.EvidencePaths::single(
            @diagnostic.pointer_child(lnk_ptr, key),
          ),
        )
      Some(String(r)) => {
        let p = @diagnostic.pointer_child(lnk_ptr, key)
        let rr = lift_model(() => @model.RelationRef::new(r), path=p, subject~)
        @model.Fact::known(Some(rr), at=@model.EvidencePaths::single(p))
      }
      Some(_) =>
        raise fail_adapt(
          code="invalid_type",
          path=@diagnostic.pointer_child(lnk_ptr, key),
          subject~,
          message="expected relation id string or null",
        )
    }
  }

  let a_relation = lower_rel_end("a_relation")
  let z_relation = lower_rel_end("z_relation")

  let (dir_json, dir_ptr) = require_field(obj, "direction", lnk_ptr)
  let direction = @model.Fact::known(
    lower_link_direction(dir_json, dir_ptr),
    at=@model.EvidencePaths::single(dir_ptr),
  )

  let guard_ = lower_guard_fact(ctx, obj, lnk_ptr, hub_str, hub_str, part_str)

  @model.Link::new(
    id~,
    persistent_id~,
    at~,
    hub~,
    participant~,
    a_relation~,
    z_relation~,
    direction~,
    guard_~,
  )
}

///|
fn adapt_parsed_json(
  root_json : Json,
  sha256 : String,
  limits : Limits,
) -> @validation.ValidatedSnapshot raise AdaptFail {
  let ctx : AdaptCtx = { limits, record_count: 0, }
  let root_ptr = @model.JsonPointer::root()
  let root_obj = expect_object(root_json, root_ptr)

  // Validate build info version == 1
  let (ver_json, ver_ptr) = require_field(root_obj, "version", root_ptr)
  match ver_json {
    Number(n, repr~) => {
      lift_model(() => @model.validate_lossless_number(n, repr?), path=ver_ptr)
      if n != supported_build_info_version.to_double() || n != n.floor() {
        raise fail_adapt(
          code="unsupported_build_info_version",
          path=ver_ptr,
          message="unsupported telora.build.information version",
        )
      }
    }
    _ =>
      raise fail_adapt(
        code="unsupported_build_info_version",
        path=ver_ptr,
        message="telora.build.information version must be integer 1",
      )
  }

  // Locate entries.ontology.knowledge
  let (entries_json, entries_ptr) = require_field(root_obj, "entries", root_ptr)
  let entries_obj = expect_object(entries_json, entries_ptr)
  let ok_ptr = @diagnostic.pointer_child(entries_ptr, "ontology.knowledge")
  let ok_json = match entries_obj.get("ontology.knowledge") {
    Some(v) => v
    None =>
      raise fail_adapt(
        code="missing_entry",
        path=ok_ptr,
        message="missing 'ontology.knowledge' entry",
      )
  }
  let ok_obj = expect_object(ok_json, ok_ptr)

  // Validate knowledge_contract
  let (kc_json, kc_ptr) = require_field(ok_obj, "knowledge_contract", ok_ptr)
  let kc = expect_string(kc_json, kc_ptr)
  if kc != supported_knowledge_contract {
    raise fail_adapt(
      code="unsupported_profile",
      path=kc_ptr,
      message="unsupported knowledge_contract: " + kc,
    )
  }

  // Locate data.revision & data.instructions
  let (data_json, data_ptr) = require_field(ok_obj, "data", ok_ptr)
  let data_obj = expect_object(data_json, data_ptr)
  let revision : String? = match data_obj.get("revision") {
    None | Some(Null) => None
    Some(String(r)) => Some(r)
    Some(_) =>
      raise fail_adapt(
        code="invalid_type",
        path=@diagnostic.pointer_child(data_ptr, "revision"),
        message="expected string or null for revision",
      )
  }

  let (insts_json, insts_ptr) = require_field(
    data_obj, "instructions", data_ptr,
  )
  let insts = expect_array(insts_json, insts_ptr)

  // Discover instructions strictly by tag, preserving original indices
  let dataset_entries : Array[(@model.JsonPointer, Json)] = []
  let mut caps_entry : (@model.JsonPointer, Json)? = None
  let mut rels_entry : (@model.JsonPointer, Json)? = None

  for idx, inst in insts {
    let inst_ptr = @diagnostic.pointer_index(insts_ptr, idx)
    let pair = expect_array(inst, inst_ptr)
    if pair.length() != 2 {
      raise fail_adapt(
        code="invalid_instruction",
        path=inst_ptr,
        message="instruction must be a [tag, payload] pair",
      )
    }
    let tag = expect_string(pair[0], @diagnostic.pointer_index(inst_ptr, 0))
    let payload_ptr = @diagnostic.pointer_index(inst_ptr, 1)
    match tag {
      "dataset" => dataset_entries.push((payload_ptr, pair[1]))
      "capabilities" =>
        match caps_entry {
          Some(_) =>
            raise fail_adapt(
              code="duplicate_instruction",
              path=inst_ptr,
              message="duplicate 'capabilities' instruction",
            )
          None => caps_entry = Some((payload_ptr, pair[1]))
        }
      "relations" =>
        match rels_entry {
          Some(_) =>
            raise fail_adapt(
              code="duplicate_instruction",
              path=inst_ptr,
              message="duplicate 'relations' instruction",
            )
          None => rels_entry = Some((payload_ptr, pair[1]))
        }
      _ => ()
    }
  }

  let (caps_ptr, caps_json) = match caps_entry {
    Some(e) => e
    None =>
      raise fail_adapt(
        code="missing_instruction",
        path=insts_ptr,
        message="missing required 'capabilities' instruction",
      )
  }
  let caps_obj = expect_object(caps_json, caps_ptr)

  // Index supplemental declarations for capabilities.relations.
  let declarations : RelationDeclarations = {
    direct: Map([]),
    alternatives: Map([]),
  }
  match rels_entry {
    None => ()
    Some((rels_ptr, rels_json)) => {
      let rels_obj = expect_object(rels_json, rels_ptr)
      match rels_obj.get("alternatives") {
        None => ()
        Some(alt_json) => {
          let alt_list_ptr = @diagnostic.pointer_child(rels_ptr, "alternatives")
          let alternatives = expect_array(alt_json, alt_list_ptr)
          for index, alternative in alternatives {
            if alternative is Object(alt_obj) &&
              alt_obj.get("id") is Some(String(id)) &&
              !id.is_empty() {
              // A duplicate declaration ID is ambiguous.
              declarations.alternatives[id] = if declarations.alternatives.contains(
                  id,
                ) {
                None
              } else {
                Some({
                  choices: alt_obj.get("choices"),
                  choices_ptr: @diagnostic.pointer_child(
                    @diagnostic.pointer_index(alt_list_ptr, index),
                    "choices",
                  ),
                })
              }
            }
          }
        }
      }
      match rels_obj.get("relations") {
        None => ()
        Some(decl_list_json) => {
          let decl_list_ptr = @diagnostic.pointer_child(rels_ptr, "relations")
          let decl_list = expect_array(decl_list_json, decl_list_ptr)
          for m, decl_json in decl_list {
            let decl_ptr = @diagnostic.pointer_index(decl_list_ptr, m)
            let decl_obj = expect_object(decl_json, decl_ptr)
            let (id_json, id_ptr) = require_field(decl_obj, "id", decl_ptr)
            let rel_id = expect_string(id_json, id_ptr)
            let (from_ds, from_role, from_role_ptr) = parse_decl_endpoint(
              decl_obj, "from", decl_ptr,
            )
            let (to_ds, to_role, to_role_ptr) = parse_decl_endpoint(
              decl_obj, "to", decl_ptr,
            )
            let entry : DeclRel = {
              from_ds,
              to_ds,
              from_role,
              to_role,
              from_role_ptr,
              to_role_ptr,
              decl_ptr,
            }
            match declarations.direct.get(rel_id) {
              Some(arr) => arr.push(entry)
              None => declarations.direct[rel_id] = [entry]
            }
          }
        }
      }
    }
  }

  // Collect declared dataset IDs up front to validate dimension/measure owners
  let declared_ds_ids : Set[String] = Set([])
  for entry in dataset_entries {
    let (ds_ptr, ds_json) = entry
    let ds_obj = expect_object(ds_json, ds_ptr)
    let (id_json, id_ptr) = require_field(ds_obj, "id", ds_ptr)
    let id_str = expect_string(id_json, id_ptr)
    if !declared_ds_ids.insert_and_check(id_str) {
      raise fail_adapt(
        code="duplicate_id",
        path=id_ptr,
        message="duplicate dataset instruction id: " + id_str,
      )
    }
  }

  // Group capabilities.dimensions by dataset
  let dims_by_ds : Map[String, Array[@model.Dimension]] = Map([])
  let mut dims_missing = false
  let dims_listing_at = match caps_obj.get("dimensions") {
    None => {
      dims_missing = true
      @model.EvidencePaths::single(caps_ptr)
    }
    Some(dims_json) => {
      let dims_ptr = @diagnostic.pointer_child(caps_ptr, "dimensions")
      let raw_dims = expect_array(dims_json, dims_ptr)
      for k, dim_json in raw_dims {
        let dim_ptr = @diagnostic.pointer_index(dims_ptr, k)
        let (ds_id, dim) = lower_dimension(ctx, dim_json, dim_ptr)
        if !declared_ds_ids.contains(ds_id) {
          raise fail_adapt(
            code="unknown_dataset",
            path=@diagnostic.pointer_child(dim_ptr, "dataset"),
            subject=dim.scoped_ref(),
            message="dimension references undeclared dataset: " + ds_id,
          )
        }
        match dims_by_ds.get(ds_id) {
          Some(arr) => arr.push(dim)
          None => dims_by_ds[ds_id] = [dim]
        }
      }
      @model.EvidencePaths::single(dims_ptr)
    }
  }

  // Group capabilities.measures by dataset
  let meas_by_ds : Map[String, Array[@model.Measure]] = Map([])
  let mut meas_missing = false
  let meas_listing_at = match caps_obj.get("measures") {
    None => {
      meas_missing = true
      @model.EvidencePaths::single(caps_ptr)
    }
    Some(meas_json) => {
      let meas_ptr = @diagnostic.pointer_child(caps_ptr, "measures")
      let raw_meas = expect_array(meas_json, meas_ptr)
      for k, m_json in raw_meas {
        let m_ptr = @diagnostic.pointer_index(meas_ptr, k)
        let (ds_id, meas) = lower_measure(ctx, m_json, m_ptr)
        if !declared_ds_ids.contains(ds_id) {
          raise fail_adapt(
            code="unknown_dataset",
            path=@diagnostic.pointer_child(m_ptr, "dataset"),
            subject=meas.scoped_ref(),
            message="measure references undeclared dataset: " + ds_id,
          )
        }
        match meas_by_ds.get(ds_id) {
          Some(arr) => arr.push(meas)
          None => meas_by_ds[ds_id] = [meas]
        }
      }
      @model.EvidencePaths::single(meas_ptr)
    }
  }

  // Lower datasets
  let datasets : Array[@model.Dataset] = []
  for entry in dataset_entries {
    let (ds_ptr, ds_json) = entry
    datasets.push(
      lower_dataset(
        ctx, ds_json, ds_ptr, dims_by_ds, dims_listing_at, dims_missing, meas_by_ds,
        meas_listing_at, meas_missing,
      ),
    )
  }

  // Lower capabilities.relations
  let (rels_json, rels_ptr) = require_field(caps_obj, "relations", caps_ptr)
  let raw_rels = expect_array(rels_json, rels_ptr)
  let relations : Array[@model.Relation] = []
  for k, rel_json in raw_rels {
    relations.push(
      lower_relation(
        ctx,
        rel_json,
        @diagnostic.pointer_index(rels_ptr, k),
        declarations,
      ),
    )
  }

  // Lower capabilities.links
  let links_listing : @model.Listing[@model.Link] = match
    caps_obj.get("links") {
    None =>
      @model.Listing::unavailable(
        reason=@model.UnavailableReason::Omitted,
        at=@model.EvidencePaths::single(caps_ptr),
      )
    Some(links_json) => {
      let links_ptr = @diagnostic.pointer_child(caps_ptr, "links")
      let raw_links = expect_array(links_json, links_ptr)
      let links : Array[@model.Link] = []
      for k, lnk_json in raw_links {
        links.push(
          lower_link(ctx, lnk_json, @diagnostic.pointer_index(links_ptr, k)),
        )
      }
      @model.Listing::partial(
        links,
        reason=@model.UnavailableReason::Unsupported,
        at=@model.EvidencePaths::single(links_ptr),
      )
    }
  }

  let source = lift_model(
    () => {
      match revision {
        Some(rev) =>
          @model.Source::new(
            sha256~,
            profile=telora_profile,
            revision=rev,
            adapter=telora_adapter_id,
          )
        None =>
          @model.Source::new(
            sha256~,
            profile=telora_profile,
            adapter=telora_adapter_id,
          )
      }
    },
    path=root_ptr,
  )

  let snapshot = lift_model(
    () => {
      @model.Snapshot::new(
        source~,
        datasets=@model.Listing::partial(
          datasets,
          reason=@model.UnavailableReason::Unsupported,
          at=@model.EvidencePaths::single(insts_ptr),
        ),
        relations=@model.Listing::partial(
          relations,
          reason=@model.UnavailableReason::Unsupported,
          at=@model.EvidencePaths::single(rels_ptr),
        ),
        links=links_listing,
      )
    },
    path=root_ptr,
  )

  match @validation.validate(snapshot) {
    Valid(validated) => validated
    Invalid(diags) => raise FailMany(diags)
  }
}

///|
fn check_limits(limits : Limits) -> Unit raise AdaptFail {
  let root = @model.JsonPointer::root()
  if limits.max_section_bytes < 0 ||
    limits.max_records < 0 ||
    limits.max_expression_depth < 0 {
    raise fail_adapt(
      code="invalid_limit",
      path=root,
      message="adapter limits must be non-negative",
    )
  }
}

///|
fn parse_telora_json(text : String) -> Json raise AdaptFail {
  let root = @model.JsonPointer::root()
  @json.parse(text, reject_duplicate_keys=true, preserve_number_repr=true) catch {
    err => {
      let msg = err.to_string()
      let code = if msg.has_prefix("Duplicate key ") {
        "duplicate_json_key"
      } else if msg.has_prefix("Depth limit exceeded") {
        "depth_limit_exceeded"
      } else {
        "json_syntax"
      }
      raise FailDiag(
        @diagnostic.Diagnostic::error(
          stage=@diagnostic.Stage::JsonParse,
          code~,
          path=root,
          message=msg,
        ),
      )
    }
  }
}

///|
fn adapt_text_checked(
  text : String,
  sha256 : String,
  limits : Limits,
) -> AdaptOutcome {
  try {
    let parsed = parse_telora_json(text)
    Adapted(adapt_parsed_json(parsed, sha256, limits))
  } catch {
    FailDiag(d) => Failed(ReadOnlyArray::from_array([d]))
    FailMany(ds) => Failed(ds)
  }
}

///|
/// Adapts raw UTF-8 bytes of a `telora.build.information` custom section into
/// a validated Model IR snapshot, without host I/O or Wasm execution.
pub fn adapt_telora_bytes(
  section_bytes : BytesView,
  sha256~ : String,
  limits~ : Limits = Limits::default(),
) -> AdaptOutcome {
  try {
    check_limits(limits)
    if section_bytes.length() > limits.max_section_bytes {
      raise fail_adapt(
        code="resource_limit_exceeded",
        path=@model.JsonPointer::root(),
        message="section byte length exceeds limit of " +
          limits.max_section_bytes.to_string(),
      )
    }
    let text = @utf8.decode(section_bytes) catch {
      err =>
        raise FailDiag(
          @diagnostic.Diagnostic::error(
            stage=@diagnostic.Stage::Utf8,
            code="invalid_utf8",
            path=@model.JsonPointer::root(),
            message=repr(err),
          ),
        )
    }
    adapt_text_checked(text, sha256, limits)
  } catch {
    FailDiag(d) => Failed(ReadOnlyArray::from_array([d]))
    FailMany(ds) => Failed(ds)
  }
}

///|
/// Adapts a decoded UTF-8 JSON string of a `telora.build.information` custom
/// section into a validated Model IR snapshot.
pub fn adapt_telora_str(
  section_json : String,
  sha256~ : String,
  limits~ : Limits = Limits::default(),
) -> AdaptOutcome {
  try {
    check_limits(limits)
    let byte_len = @utf8.encode(section_json).length()
    if byte_len > limits.max_section_bytes {
      raise fail_adapt(
        code="resource_limit_exceeded",
        path=@model.JsonPointer::root(),
        message="section byte length exceeds limit of " +
          limits.max_section_bytes.to_string(),
      )
    }
    adapt_text_checked(section_json, sha256, limits)
  } catch {
    FailDiag(d) => Failed(ReadOnlyArray::from_array([d]))
    FailMany(ds) => Failed(ds)
  }
}
