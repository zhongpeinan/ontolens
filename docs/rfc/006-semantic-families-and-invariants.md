# RFC 006 — Semantic Families and Invariants

- **Status** — Draft, open for review in [#30](https://github.com/zhongpeinan/ontolens/issues/30)
- **Milestone** — [v0.5](https://github.com/zhongpeinan/ontolens/milestone/5)
- **Baseline** — RFC 002 evidence, RFC 003 contracts and RFC 005 device substitution (#24)

## Decision proposed

Keep the v1 contract format. Treat a role with an explicit participant list as
a family and its property bindings as local implementations of semantic roles.
Factor reusable checks out of the device evaluator before introducing a new
wire format. A domain author chooses which operations must survive substitution.

A manufacturer dimension and a raw sample clock can both support equality
filtering. Grouping belongs to the manufacturer example. Ordered comparisons
and raw clock provenance belong to the sample clock example. A successful
filter test cannot establish either stronger claim.

## Model

A family F consists of a stable ID, a finite participant set D, typed semantic
roles R, bindings B and obligations C. A dataset may belong to several families.
Resolve each binding by (family, dataset, semantic role, member kind). A role
can bind both a dimension and its source field. Preserve the original member
IDs and evidence alongside the normalized projection.

For obligation c, let D_c be the required participants after explicit
exclusions. Let P_c(d) project the facts needed by c through the bindings of d.
Two independent properties matter.

1. **Conformance** requires c(P_c(d)) for every d in D_c. If every member
   loses Eq, every member fails even though the observations agree.
2. **Substitution** requires equivalent promised observations under each
   permitted permutation of D_c. Compare normalized types and required
   operations. Extra operators are allowed. Preserve nominal identity types
   when rebinding references. Raw spelling is a separate naming obligation.

Check each member against the shared requirement once. This suffices for
constant requirements such as operator inclusion. For a relative constraint
such as equal units without a chosen canonical unit, compare known normalized
values within the same scope. Two distinct known values refute equality but
cannot identify which member should change. Defer relative constraints to a
separate rule until group evidence and attribution have a reviewed format.

## Lowering to v1

| Concept | Current representation |
|---|---|
| Family and members | roles[].id and required_subjects |
| Effective population | role exclusions, with a separate role for a different exclusion set |
| Typed binding | bindings[].properties[] with role, field and dimension scoped to the dataset |
| Required capability | device_property with require_filterable and required_operators |
| Domain-specific premise | kpi_clock with a bound clock_dimension |
| Severity | required flag independent of verdict |

Keep family names out of the predicate implementation. Resolve the member,
read each fact with its coverage, evaluate the predicate, then attach the
original rule ID, dataset and JSON pointers. Reuse the RFC 003 finding shape
and exit policy. Rule IDs remain globally unique. If one logical clock binds
both a property and clock_dimension, the authoring layer must ensure the IDs
agree. The current v1 parser treats the two bindings independently.

## Evidence and counterexamples

| Input | Expected outcome |
|---|---|
| Duplicate binding for one dataset in a role | Invalid contract with the conflicting pointer |
| Applicable subject lacks a required binding | Fail with contract evidence |
| Excluded subject | Not applicable, with the exclusion pointer |
| No effective participants | Role-level failure even if all were excluded |
| Bound dimension absent from a complete list | Fail |
| Miss in a partial listing or unresolved required fact | Unknown unless a known violation decides the conjunction |
| Known false flag or missing operator in a known complete set | Fail |
| Additional operator or family-specific extension | Preserve the result for the shared projection |

Keep a subject in scope even if it disappears from a snapshot. Never infer
membership by scanning only the objects that already have the desired field.
Reordering can change evidence offsets. Compare rule, subject, verdict and
normalized facts, then dereference evidence against each original input.
Execution evidence remains separate from declaration checks.

## First experiment

Run the working-tree RFC 005 verifier with the adjacent example.

```sh
moon build --target js
bin/ontolens lint "$ONTOLENS_IC_WASM" --contract examples/ic-semantic-families.contract.json --json
```

The IC build from lab-ontology 4894a20 with SHA-256
`bc84521c32f85174af0cf129a4ebfaeb54af63827589ece61b2aa2e0b5e7514a`
gave the following results. Exit 1 is expected because grouping is required.

| Family | Subject | Filter with Eq | Additional obligation |
|---|---|---|---|
| manufactured | network_device | pass | grouping passes |
| manufactured | source_FCSwitchDevice | pass | grouping fails |
| sampled | device_kpi | pass | raw clock with six operators passes |
| sampled | server_kpi | pass | raw clock with six operators passes |

This experiment establishes that the same evaluator handles both families.
It does not establish runtime query rejection for FC. The next implementation
step is extracting common capability evaluation with v1 differential tests.

## Review and sequencing

- #31 defines transformation domains and result mappings, including directed edges.
- #32 supplies proofs from keys and functional dependencies.
- #33 proposes candidate families for review. Discovered regularities carry no enforcement authority.
- #34 compares declarations with compilation and controlled execution.

Review whether to expose a neutral rule name as a v1 alias and whether to
reject inconsistent multi-role clock bindings at parse time. Keep existing
v1 contracts readable and default scopes unchanged during migration.
