///|
test "contract rejects empty rules and lossy version literals" {
  let text =
    #|{"format":"ontolens.contract","version":1,"roles":[],"rules":[]}
  guard parse_contract(text) is Invalid(errors) else {
    fail("accepted empty rules")
  }
  assert_eq(errors[0].path.raw, "/rules")
  for raw in ["1.0000000000000001", "10000000000000001e-16"] {
    guard parse_contract(text.replace(old=":1,", new=":" + raw + ","))
      is Invalid(errors) else {
      fail("accepted lossy version")
    }
    assert_eq(errors[0].code, "lossy_number")
    assert_eq(errors[0].path.raw, "/version")
  }
}

///|
test "quantifiers preserve decisive evidence in a partial inventory" {
  let pointer = @model.JsonPointer::parse("/a")
  let evidence = ReadOnlyArray::from_array([evidence_contract(pointer)])
  let probes = [
    Witness(evidence),
    Counterexample(evidence),
    Unresolved(evidence),
  ]
  let found = existential(probes, Partial, [])
  assert_true(found.verdict is Pass)
  assert_true(found.coverage is Partial)
  assert_eq(found.evidence, evidence)
  let rejected = universal(probes, Partial, [])
  assert_true(rejected.verdict is Fail)
  assert_true(universal([Witness(evidence)], Partial, []).verdict is Unknown)
  assert_true(existential([], Complete, []).verdict is Fail)
  assert_true(universal([], Complete, []).verdict is Pass)
  assert_true(existential([], Partial, []).verdict is Unknown)
}

///|
fn test_index() -> @index.SemanticIndex {
  let source =
    #|{"sha256":"0000000000000000000000000000000000000000000000000000000000000000","profile":"test","revision":null,"adapter":"test"}
  let complete =
    #|{"coverage":"complete","items":[],"at":[""]}
  let partial =
    #|{"coverage":"partial","items":[],"reason":"omitted","at":[""]}
  let fixture =
    $|{"format":"ontolens/model-ir","version":{"major":1,"minor":0},"requires":[],"source":\{source},"datasets":\{partial},"relations":\{complete},"links":\{complete}}
  match @codec.decode_str(fixture) {
    Decoded(snapshot) => @index.SemanticIndex::new(snapshot)
    Failed(diagnostics) => abort(repr(diagnostics))
  }
}

///|
test "empty and fully excluded roles cannot silently pass" {
  let contract =
    #|{"format":"ontolens.contract","version":1,
    #|"roles":[{"id":"empty","required_subjects":[]},{"id":"excluded","required_subjects":["device"],"exclusions":["device"]}],
    #|"rules":[{"id":"z","role":"excluded","kind":"vendor_groupable"},{"id":"a","role":"empty","kind":"vendor_groupable"}]}
  guard parse_contract(contract) is Parsed(contract) else {
    fail("invalid test contract")
  }
  let findings = evaluate(test_index(), contract)
  assert_eq(findings.length(), 3)
  assert_eq(findings[0].rule, "a")
  assert_true(findings[0].verdict is Fail)
  assert_true(findings[0].subject is None)
  assert_eq(findings[1].rule, "z")
  assert_true(findings[1].verdict is Fail)
  assert_true(findings[2].verdict is NotApplicable)
  assert_eq(exit_code(findings), 1)
}

///|
test "binding removal and unobserved members preserve ordered requirements" {
  let contract =
    #|{"format":"ontolens.contract","version":1,"roles":[{"id":"role","required_subjects":["z","a"],"bindings":[{"dataset":"a","vendor_dimension":"vendor"}]}],
    #|"rules":[{"id":"vendor","role":"role","kind":"vendor_groupable"}]}
  guard parse_contract(contract) is Parsed(contract) else {
    fail("invalid test contract")
  }
  let findings = evaluate(test_index(), contract)
  assert_eq(findings.length(), 2)
  assert_eq(findings[0].subject.unwrap().dataset_id, "a")
  assert_true(findings[0].verdict is Unknown)
  assert_eq(findings[1].subject.unwrap().dataset_id, "z")
  assert_true(findings[1].verdict is Fail)
  assert_eq(exit_code(ReadOnlyArray::from_array([findings[0]])), 1)
}

///|
test "contract input errors have a JSON Pointer" {
  let contract =
    #|{"format":"ontolens.contract","version":1,"roles":[{"id":"role","required_subjects":["device","device"]}],"rules":[]}
  guard parse_contract(contract) is Invalid(diagnostics) else {
    fail("accepted duplicate subject")
  }
  assert_eq(diagnostics[0].path.raw, "/roles/0/required_subjects/1")
}
