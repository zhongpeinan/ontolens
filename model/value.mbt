///|
/// Immutable JSON value representation for profile-tagged payloads.
///
/// Unlike `@json.Json`, `Array` and `Object` back onto immutable structures
/// (`ReadOnlyArray` and `@sorted_map.SortedMap`), and object construction checks
/// for duplicate keys.
#derive(Debug)
pub enum JsonValue {
  Null
  Bool(Bool)
  Number(Double, repr~ : String?)
  String(String)
  Array(ReadOnlyArray[JsonValue])
  Object(@sorted_map.SortedMap[String, JsonValue])
}

///|
pub impl Eq for JsonValue with fn equal(self, other) {
  match (self, other) {
    (Null, Null) => true
    (Bool(a), Bool(b)) => a == b
    (Number(a, ..), Number(b, ..)) => a == b
    (String(a), String(b)) => a == b
    (Array(a), Array(b)) => a == b
    (Object(a), Object(b)) => a == b
    _ => false
  }
}

///|
/// Returns a JSON `null` value.
pub fn JsonValue::null() -> JsonValue {
  Null
}

///|
/// Returns a JSON boolean value.
pub fn JsonValue::boolean(value : Bool) -> JsonValue {
  Bool(value)
}

///|
/// Returns a JSON number value, optionally preserving its source representation.
pub fn JsonValue::number(value : Double, repr? : String) -> JsonValue {
  Number(value, repr~)
}

///|
/// Returns a JSON string value.
pub fn JsonValue::string(value : String) -> JsonValue {
  String(value)
}

///|
/// Returns an immutable JSON array value.
pub fn JsonValue::array(items : ArrayView[JsonValue]) -> JsonValue {
  Array(ReadOnlyArray::from_array(items))
}

///|
/// Returns an immutable JSON object value, rejecting duplicate keys.
pub fn JsonValue::object(
  entries : ArrayView[(String, JsonValue)],
) -> JsonValue raise ModelError {
  let mut map = @sorted_map.SortedMap::empty()
  for entry in entries {
    let (key, value) = entry
    if map.contains(key) {
      raise DuplicateKey(key~)
    }
    map = map.insert(key, value)
  }
  Object(map)
}

///|
/// Converts a standard `@json.Json` tree into an immutable `JsonValue`.
pub fn JsonValue::from_json(json : Json) -> JsonValue {
  match json {
    Null => Null
    True => Bool(true)
    False => Bool(false)
    Number(n, repr~) => Number(n, repr~)
    String(s) => String(s)
    Array(items) =>
      Array(ReadOnlyArray::from_iter(items.iter().map(JsonValue::from_json)))
    Object(entries) => {
      let mut map = @sorted_map.SortedMap::empty()
      entries.each(fn(k, v) { map = map.insert(k, JsonValue::from_json(v)) })
      Object(map)
    }
  }
}

///|
/// Converts an immutable `JsonValue` back into `@json.Json`.
pub fn JsonValue::to_json(self : JsonValue) -> Json {
  match self {
    Null => Json::null()
    Bool(b) => Json::boolean(b)
    Number(n, repr~) => Json::number(n, repr?)
    String(s) => Json::string(s)
    Array(items) => Json::array(items.iter().map(JsonValue::to_json).collect())
    Object(entries) => {
      let map : Map[String, Json] = Map([])
      entries.each(fn(k, v) { map[k] = v.to_json() })
      Json::object(map)
    }
  }
}

///|
/// Profile-tagged raw payload preserved when the core lacks a portable interpretation.
#derive(Eq, Debug)
pub struct ProfilePayload {
  profile : String
  raw : JsonValue
}

///|
/// Constructs a `ProfilePayload`, rejecting an empty profile identifier.
pub fn ProfilePayload::new(
  profile~ : String,
  raw~ : JsonValue,
) -> ProfilePayload raise ModelError {
  ignore(require_non_empty(profile, kind="profile"))
  { profile, raw, }
}

///|
/// Logical or storage type descriptor: either a case-sensitive nominal name
/// or a profile-tagged structured descriptor.
#derive(Eq, Debug)
pub enum TypeDescriptor {
  Nominal(String)
  Structured(ProfilePayload)
}

///|
/// Constructs a nominal `TypeDescriptor`, rejecting empty names.
pub fn TypeDescriptor::nominal(
  name : String,
) -> TypeDescriptor raise ModelError {
  ignore(require_non_empty(name, kind="type_name"))
  Nominal(name)
}

///|
/// Constructs a structured `TypeDescriptor` from a `ProfilePayload`.
pub fn TypeDescriptor::structured(payload : ProfilePayload) -> TypeDescriptor {
  Structured(payload)
}

///|
/// Typed literal operand used in guards and other preserved expressions.
#derive(Debug)
pub enum TypedLiteral {
  Null
  Bool(Bool)
  Int(Int64)
  Number(Double, repr~ : String?)
  String(String)
  Array(ReadOnlyArray[TypedLiteral])
  Profile(ProfilePayload)
}

///|
pub impl Eq for TypedLiteral with fn equal(self, other) {
  match (self, other) {
    (Null, Null) => true
    (Bool(a), Bool(b)) => a == b
    (Int(a), Int(b)) => a == b
    (Number(a, ..), Number(b, ..)) => a == b
    (String(a), String(b)) => a == b
    (Array(a), Array(b)) => a == b
    (Profile(a), Profile(b)) => a == b
    _ => false
  }
}

///|
/// Returns a typed `null` literal.
pub fn TypedLiteral::null() -> TypedLiteral {
  Null
}

///|
/// Returns a typed boolean literal.
pub fn TypedLiteral::boolean(value : Bool) -> TypedLiteral {
  Bool(value)
}

///|
/// Returns a typed 64-bit integer literal.
pub fn TypedLiteral::int(value : Int64) -> TypedLiteral {
  Int(value)
}

///|
/// Returns a typed floating-point literal, optionally preserving source text.
pub fn TypedLiteral::number(value : Double, repr? : String) -> TypedLiteral {
  Number(value, repr~)
}

///|
/// Returns a typed string literal.
pub fn TypedLiteral::string(value : String) -> TypedLiteral {
  String(value)
}

///|
/// Returns an immutable typed array literal.
pub fn TypedLiteral::array(items : ArrayView[TypedLiteral]) -> TypedLiteral {
  Array(ReadOnlyArray::from_array(items))
}

///|
/// Returns a profile-tagged typed literal.
pub fn TypedLiteral::profile(payload : ProfilePayload) -> TypedLiteral {
  Profile(payload)
}
