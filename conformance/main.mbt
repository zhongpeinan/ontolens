///|
fn diagnostic_json(diagnostic : @diagnostic.Diagnostic) -> Json {
  let stage = match diagnostic.stage {
    Extract => "extract"
    Utf8 => "utf8"
    JsonParse => "json_parse"
    Adapt => "adapt"
    Decode => "decode"
    Version => "version"
    Validate => "validate"
  }
  let severity = match diagnostic.severity {
    Error => "error"
    Warning => "warning"
  }
  {
    "stage": stage,
    "code": diagnostic.code,
    "path": diagnostic.path.raw,
    "severity": severity,
  }
}

///|
fn failure(diagnostics : ReadOnlyArray[@diagnostic.Diagnostic]) -> Json {
  let entries = [ for diagnostic in diagnostics => diagnostic_json(diagnostic) ]
  { "ok": false, "diagnostics": Json::array(entries) }
}

///|
fn decode_fixture(
  mode : String,
  input : String,
) -> Result[
  @validation.ValidatedSnapshot,
  ReadOnlyArray[@diagnostic.Diagnostic],
] {
  match mode {
    "ir" =>
      match
        @codec.decode_str(
          input,
          supported_features=try! @model.TokenSet::new(["model-ir/core"]),
        ) {
        Decoded(snapshot) => Ok(snapshot)
        Failed(diagnostics) => Err(diagnostics)
      }
    "telora" =>
      match
        @telora.adapt_telora_str(
          input,
          sha256="0000000000000000000000000000000000000000000000000000000000000000",
        ) {
        Adapted(snapshot) => Ok(snapshot)
        Failed(diagnostics) => Err(diagnostics)
      }
    _ => abort("Expected fixture mode ir or telora")
  }
}

///|
fn decoded_value(
  mode : String,
  input : String,
) -> @validation.ValidatedSnapshot {
  match decode_fixture(mode, input) {
    Ok(snapshot) => snapshot
    Err(diagnostics) =>
      abort(
        "Invalid comparison or round-trip fixture: " +
        failure(diagnostics).stringify(),
      )
  }
}

///|
fn relation_keys_equal(
  current : @index.SemanticIndex,
  baseline : @index.SemanticIndex,
) -> Bool? {
  let left = current.relations()
  let right = baseline.relations()
  for relation in left.items {
    guard relation.key.value() is Some(key) && !key.contains_opaque() else {
      return None
    }
  }
  for relation in right.items {
    guard relation.key.value() is Some(key) && !key.contains_opaque() else {
      return None
    }
  }
  if left.items.length() != right.items.length() {
    return Some(false)
  }
  Some(
    for i, relation in left.items {
      let previous = right.items[i]
      if relation.id != previous.id ||
        relation.key.value() != previous.key.value() {
        break false
      }
    } nobreak {
      true
    },
  )
}

///|
fn comparison(
  current : @index.SemanticIndex,
  baseline : @index.SemanticIndex,
) -> Json {
  let keys = relation_keys_equal(current, baseline)
  let actual = current.validated_snapshot().as_snapshot()
  let expected = baseline.validated_snapshot().as_snapshot()
  {
    "sameObservation": actual.same_observation(expected),
    "sameArtifact": actual.same_artifact(expected),
    "sameRelationKeys": match keys {
      Some(equal) => Json::boolean(equal)
      None => Json::null()
    },
    "relationKeysComparable": keys is Some(_),
  }
}

///|
fn index_json(index : @index.SemanticIndex) -> Json raise {
  guard @json.parse(@codec.encode_inspection_overview(index))
    is Object(overview) else {
    abort("Invalid overview encoding")
  }
  let entities : Map[String, Json] = Map([])
  for dataset in index.datasets().items {
    guard @json.parse(@codec.encode_inspection_entity(index, dataset.id))
      is Object(entity) else {
      abort("Invalid entity encoding")
    }
    entities[dataset.id.dataset_id] = {
      "incoming": entity["incoming"],
      "outgoing": entity["outgoing"],
    }
  }
  {
    "datasets": overview["datasets"],
    "relations": overview["relations"],
    "links": overview["links"],
    "entities": Json::object(entities),
    "missingDataset": @json.parse(
      @codec.encode_inspection_entity(index, @model.DatasetRef::new("Z")),
    ),
    "missingRelation": @json.parse(
      @codec.encode_inspection_relation(
        index,
        @model.RelationRef::new("missing"),
      ),
    ),
  }
}

///|
fn run_fixture(mode : String, input : String, baseline : String?) -> Json raise {
  match decode_fixture(mode, input) {
    Err(diagnostics) => failure(diagnostics)
    Ok(validated) => {
      let snapshot = validated.as_snapshot()
      let encoded = @codec.encode_validated_str(validated)
      let decoded = decoded_value("ir", encoded).as_snapshot()
      let index = @index.SemanticIndex::new(validated)
      {
        "ok": true,
        "snapshot": @json.parse(encoded),
        "roundTrip": {
          "equal": encoded == @codec.encode_str(decoded),
          "sameObservation": snapshot.same_observation(decoded),
        },
        "comparison": match baseline {
          Some(input) =>
            comparison(
              index,
              @index.SemanticIndex::new(decoded_value(mode, input)),
            )
          None => Json::null()
        },
        "index": index_json(index),
      }
    }
  }
}

///|
fn verify_fixture(input : String, contract_json : String) -> Json {
  let snapshot = match decode_fixture("ir", input) {
    Ok(snapshot) => snapshot
    Err(diagnostics) => return failure(diagnostics)
  }
  match @verify.parse_contract(contract_json) {
    Invalid(diagnostics) =>
      {
        "ok": false,
        "diagnostics": @verify.contract_diagnostics_json(diagnostics),
      }
    Parsed(contract) => {
      let findings = @verify.evaluate(
        @index.SemanticIndex::new(snapshot),
        contract,
      )
      {
        "ok": true,
        "findings": @verify.findings_json(findings),
        "blocking": @verify.exit_code(findings) != 0,
      }
    }
  }
}

///|
fn main {
  let args = @env.args()
  guard args.search("ONTOLENS_FIXTURE") is Some(start) &&
    args.length() >= start + 3 else {
    abort(
      "Expected ONTOLENS_FIXTURE <ir|telora|verify> <input-json> [comparison-or-contract-json]",
    )
  }
  if args[start + 1] == "verify" {
    guard args.length() == start + 4 else {
      abort("Expected ONTOLENS_FIXTURE verify <input-json> <contract-json>")
    }
    println(verify_fixture(args[start + 2], args[start + 3]).stringify())
    return
  }
  let baseline = if args.length() > start + 3 {
    Some(args[start + 3])
  } else {
    None
  }
  let result = try! run_fixture(args[start + 1], args[start + 2], baseline)
  println(result.stringify())
}
