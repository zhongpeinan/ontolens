///|
/// A scoped probe carries evidence for one item of an inventory.
#derive(Eq, @debug.Debug)
pub(all) enum Probe {
  Witness(ReadOnlyArray[Evidence])
  Counterexample(ReadOnlyArray[Evidence])
  Unresolved(ReadOnlyArray[Evidence])
}

///|
#derive(Eq, @debug.Debug)
pub struct Evaluation {
  verdict : Verdict
  coverage : @model.Coverage
  evidence : ReadOnlyArray[Evidence]
}

///|
fn quantify(
  probes : ArrayView[Probe],
  inventory : @model.Coverage,
  inventory_evidence : ArrayView[Evidence],
  existential : Bool,
) -> Evaluation {
  let evidence = inventory_evidence.to_owned()
  let decisive : Array[Evidence] = []
  let mut has_decisive = false
  let mut unresolved = false
  for probe in probes {
    let (observations, outcome) = match probe {
      Witness(at) => (at, Some(true))
      Counterexample(at) => (at, Some(false))
      Unresolved(at) => (at, None)
    }
    for item in observations {
      evidence.push(item)
    }
    match outcome {
      Some(value) if value == existential => {
        has_decisive = true
        for item in observations {
          decisive.push(item)
        }
      }
      None => unresolved = true
      _ => ()
    }
  }
  let coverage = if unresolved && inventory is Complete {
    @model.Coverage::Partial
  } else {
    inventory
  }
  let verdict = if has_decisive {
    if existential {
      Pass
    } else {
      Fail
    }
  } else if unresolved || inventory != @model.Coverage::Complete {
    Unknown
  } else if existential {
    Fail
  } else {
    Pass
  }
  if has_decisive {
    for item in inventory_evidence {
      decisive.push(item)
    }
  }
  {
    verdict,
    coverage,
    evidence: ordered_evidence(if has_decisive { decisive } else { evidence }),
  }
}

///|
pub fn existential(
  probes : ArrayView[Probe],
  inventory : @model.Coverage,
  evidence : ArrayView[Evidence],
) -> Evaluation {
  quantify(probes, inventory, evidence, true)
}

///|
pub fn universal(
  probes : ArrayView[Probe],
  inventory : @model.Coverage,
  evidence : ArrayView[Evidence],
) -> Evaluation {
  quantify(probes, inventory, evidence, false)
}
