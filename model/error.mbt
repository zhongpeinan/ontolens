///|
/// Errors raised when constructing invalid in-memory Model IR values.
#derive(Eq, Debug)
pub(all) suberror ModelError {
  EmptyIdentifier(kind~ : String)
  InvalidJsonPointer(raw~ : String)
  EmptyEvidencePaths
  InvalidVersion(major~ : Int32, minor~ : Int32)
  InvalidSha256(raw~ : String)
  EmptyMatchInputs(op~ : String)
  EmptyGuardInputs(op~ : String)
  EmptyToken(kind~ : String)
  DuplicateKey(key~ : String)
  LossyNumber(raw~ : String)
}

///|
/// Compare two strings in unsigned UTF-8 byte order (by Unicode scalar value).
///
/// UTF-8 preserves Unicode scalar value ordering, unlike UTF-16 code-unit
/// comparison where supplementary characters (`>= U+10000`) sort before `U+E000..U+FFFF`.
pub fn compare_utf8(a : String, b : String) -> Int32 {
  let ia = a.iter()
  let ib = b.iter()
  while true {
    match (ia.next(), ib.next()) {
      (None, None) => return 0
      (None, Some(_)) => return -1
      (Some(_), None) => return 1
      (Some(ca), Some(cb)) => {
        let ord = ca.to_int().compare(cb.to_int())
        if ord != 0 {
          return ord
        }
      }
    }
  }
  0
}

///|
fn require_non_empty(value : String, kind~ : String) -> String raise ModelError {
  if value.is_empty() {
    raise EmptyIdentifier(kind~)
  }
  value
}

///|
fn[T] compare_readonly_array(
  a : ReadOnlyArray[T],
  b : ReadOnlyArray[T],
  cmp : (T, T) -> Int32,
) -> Int32 {
  let len_a = a.length()
  let len_b = b.length()
  let min_len = if len_a < len_b { len_a } else { len_b }
  for i = 0; i < min_len; i = i + 1 {
    let ord = cmp(a[i], b[i])
    if ord != 0 {
      return ord
    }
  }
  len_a.compare(len_b)
}

///|
/// An immutable, deduplicated set of non-empty tokens sorted in unsigned UTF-8 order.
#derive(Eq, Hash, Debug)
pub struct TokenSet {
  items : ReadOnlyArray[String]
}

///|
pub impl Compare for TokenSet with fn compare(self, other) {
  compare_readonly_array(self.items, other.items, compare_utf8)
}

///|
/// Returns an empty `TokenSet`.
pub fn TokenSet::empty() -> TokenSet {
  { items: ReadOnlyArray::from_array([]), }
}

///|
/// Constructs a `TokenSet` from tokens, rejecting empty tokens and deduplicating in UTF-8 order.
pub fn TokenSet::new(tokens : ArrayView[String]) -> TokenSet raise ModelError {
  let sorted : Array[String] = []
  for token in tokens {
    if token.is_empty() {
      raise EmptyToken(kind="token")
    }
    sorted.push(token)
  }
  sorted.sort_by(compare_utf8)
  let deduped : Array[String] = []
  for token in sorted {
    match deduped.last() {
      Some(prev) if prev == token => ()
      _ => deduped.push(token)
    }
  }
  { items: ReadOnlyArray::from_array(deduped), }
}

///|
/// Checks whether `token` is present in the set.
pub fn TokenSet::contains(self : TokenSet, token : String) -> Bool {
  self.items.binary_search_by(fn(x) { compare_utf8(x, token) }) is Ok(_)
}

///|
/// Returns the number of distinct tokens in the set.
pub fn TokenSet::length(self : TokenSet) -> Int32 {
  self.items.length()
}

///|
/// Returns `true` when the set contains no tokens.
pub fn TokenSet::is_empty(self : TokenSet) -> Bool {
  self.items.is_empty()
}
