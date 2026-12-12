///|
/// Declared multiplicity at one endpoint of a relationship.
#derive(Eq, Debug)
pub(all) enum Cardinality {
  ZeroOrOne
  One
  ZeroOrMore
  OneOrMore
  Opaque(ProfilePayload)
}

///|
/// Traversal direction of a link record.
///
/// `AToZ` denotes directed traversal along `a_relation -> z_relation` (for
/// example, a producer's `"Directed"` link), `ZToA` denotes the inverted
/// direction, `Undirected` and `Bidirectional` are symmetric, and
/// producer-specific tokens without portable orientation belong in `Opaque`.
#derive(Eq, Debug)
pub(all) enum LinkDirection {
  Undirected
  AToZ
  ZToA
  Bidirectional
  Opaque(ProfilePayload)
}

///|
/// Guard predicate attached to a relation or link.
///
/// Preserves exact nesting, operand order, and duplicate branches—never
/// flattening, sorting, or deduplicating `All` or `Any`.
#derive(Eq, Debug)
pub enum Guard {
  Comparison(operand~ : FieldRef, operator~ : String, input~ : TypedLiteral)
  All(ReadOnlyArray[Guard])
  Any(ReadOnlyArray[Guard])
  Opaque(ProfilePayload)
}

///|
/// Constructs a comparison `Guard`, rejecting an empty operator token.
pub fn Guard::comparison(
  operand~ : FieldRef,
  operator~ : String,
  input~ : TypedLiteral,
) -> Guard raise ModelError {
  if operator.is_empty() {
    raise EmptyToken(kind="guard_operator")
  }
  Comparison(operand~, operator~, input~)
}

///|
/// Constructs an ordered `All` guard combinator, rejecting an empty input list.
pub fn Guard::all(inputs : ArrayView[Guard]) -> Guard raise ModelError {
  if inputs.is_empty() {
    raise EmptyGuardInputs(op="all")
  }
  All(ReadOnlyArray::from_array(inputs))
}

///|
/// Constructs an ordered `Any` guard combinator, rejecting an empty input list.
pub fn Guard::any(inputs : ArrayView[Guard]) -> Guard raise ModelError {
  if inputs.is_empty() {
    raise EmptyGuardInputs(op="any")
  }
  Any(ReadOnlyArray::from_array(inputs))
}

///|
/// Constructs a profile-tagged opaque `Guard`.
pub fn Guard::opaque_(payload : ProfilePayload) -> Guard {
  Opaque(payload)
}

///|
/// Returns `true` if this guard or any nested branch contains an `Opaque` node.
pub fn Guard::contains_opaque(self : Guard) -> Bool {
  match self {
    Comparison(..) => false
    Opaque(_) => true
    All(inputs) | Any(inputs) => inputs.any(Guard::contains_opaque)
  }
}

///|
/// Ordered relationship match expression tree.
///
/// Preserves exact nesting, evaluation order, and duplicate operands—never
/// flattening, sorting, deduplicating, or lowering `Prefer` into `Or`.
#derive(Eq, Debug)
pub enum MatchKey {
  Eq(from~ : FieldRef, to~ : FieldRef)
  And(ReadOnlyArray[MatchKey])
  Or(ReadOnlyArray[MatchKey])
  Prefer(primary~ : MatchKey, fallback~ : MatchKey)
  Opaque(ProfilePayload)
}

///|
/// Constructs an equality match leaf between `from` and `to` fields.
pub fn MatchKey::eq(from~ : FieldRef, to~ : FieldRef) -> MatchKey {
  Eq(from~, to~)
}

///|
/// Constructs an ordered `And` combinator, rejecting an empty input list.
pub fn MatchKey::and_(
  inputs : ArrayView[MatchKey],
) -> MatchKey raise ModelError {
  if inputs.is_empty() {
    raise EmptyMatchInputs(op="and")
  }
  And(ReadOnlyArray::from_array(inputs))
}

///|
/// Constructs an ordered `Or` combinator, rejecting an empty input list.
pub fn MatchKey::or_(inputs : ArrayView[MatchKey]) -> MatchKey raise ModelError {
  if inputs.is_empty() {
    raise EmptyMatchInputs(op="or")
  }
  Or(ReadOnlyArray::from_array(inputs))
}

///|
/// Constructs an ordered `Prefer(primary, fallback)` match combinator.
pub fn MatchKey::prefer(primary~ : MatchKey, fallback~ : MatchKey) -> MatchKey {
  Prefer(primary~, fallback~)
}

///|
/// Constructs a profile-tagged `Opaque` match subtree.
pub fn MatchKey::opaque_(payload : ProfilePayload) -> MatchKey {
  Opaque(payload)
}

///|
/// Returns `true` if this match tree or any descendant contains an `Opaque` node.
pub fn MatchKey::contains_opaque(self : MatchKey) -> Bool {
  match self {
    Eq(..) => false
    Opaque(_) => true
    Prefer(primary~, fallback~) =>
      primary.contains_opaque() || fallback.contains_opaque()
    And(inputs) | Or(inputs) => inputs.any(MatchKey::contains_opaque)
  }
}

///|
/// Returns the direct branch count at this node (`1` for `Eq`/`Opaque`, `2` for `Prefer`, `inputs.length()` for `And`/`Or`).
pub fn MatchKey::branch_count(self : MatchKey) -> Int32 {
  match self {
    Eq(..) | Opaque(_) => 1
    Prefer(..) => 2
    And(inputs) | Or(inputs) => inputs.length()
  }
}
