# RFC 001: OntoLens Architecture — Verifiable Semantic Contracts for Ontologies

- **Status:** Draft (Pending Review)
- **Date:** 2026-12-11
- **Tracking / Initial Target:** [lab-ontology #193](https://github.com/hh9527/lab-ontology/issues/193)
- **Decision Scope:** Project boundaries, core abstractions, verification strategy, and initial delivery criteria

## Summary

OntoLens is a standalone static and behavioral analysis toolkit for compiled ontology artifacts. It turns implicit modeling conventions into explicit, machine-checkable **semantic contracts**—commitments bounded by preconditions, backed by traceable artifact evidence, and falsifiable via minimal counterexamples.

This RFC establishes the architectural foundation for OntoLens:

1. **Semantic contracts as the primary unit of design**, separating published model facts, domain role bindings, reusable invariants, and governance policies.
2. **A library-first MoonBit core paired with a Node.js host**, enabling exhaustive analysis of relational expressions without coupling to a specific ontology compiler or domain schema.
3. **Four-valued verdict semantics** (`pass`, `fail`, `unknown`, `not_applicable`) where missing evidence blocks required checks rather than silently passing.
4. **A phased verification architecture** scaling from static structural inspection (`v0.1`–`v0.2`) to semantic diffing, metamorphic/mutation testing, SMT-based counterexample search (Z3), and formal proof (Lean).

---

## 1. Motivation

### 1.1 A Minimal Counterexample: Silent Metric Inflation

Consider a synthetic review scenario (not a production incident) with two devices belonging to the same tenant and device family, and one alarm referencing conflicting keys across them:

| Fact | Device ID | Serial |
|---|---|---|
| Device A | `1` | `A` |
| Device B | `2` | `B` |
| Alarm E | `1` | `B` |

Suppose a report computes *"the count of **primary-attributed** alarms per device."*

Originally, the model defines the relationship match strategy as `Prefer(id, serial)`: resolve by `id` first, falling back to `serial` only when `id` yields no match. A subsequent change replaces it with `Or(id, serial)` (candidate union). Public names, field types, relationship direction, and declared target cardinality remain identical—naive schema checks pass without warning.

Evaluating both match expressions reveals the behavioral divergence:

| Query Observable | `Prefer(id, serial)` | `Or(id, serial)` |
|---|---|---|
| Matched devices for `E` | `{A}` | `{A, B}` |
| `sum(count by device)` | `1` | `2` |
| Global distinct alarm count | `1` | `1` |

Two conclusions follow:

- **Coarse regression checks mask semantic regressions.** A test asserting only the global distinct alarm count (`1 == 1`) misses the double-counting completely.
- **Correctness is role- and observable-dependent.** If the query instead asks *"which devices may be **related** to `E`?"*, retaining `B` is the intended behavior.

OntoLens exists to answer a concrete question during code review: **which semantic commitment did this change alter, under what conditions do consumers observe a difference, and what is the minimal counterexample?**

```text
diff    MainDevice.match: Prefer(id, serial) -> Or(id, serial)
risk    MainDevice requires at most one target per alarm
case    E(id=1, serial=B) matches {1, 2}
impact  sum(count by device): 1 -> 2
```

Here, the first two lines are derivable statically from the model artifact; the latter two require query execution or constraint solving. Crucially, a static expression diff reports *risk*, not certainty that production reports are inflated. If domain invariants guarantee that `id` and `serial` are each unique and co-referential, the counterexample is unreachable under that assumption. The tool must surface such assumptions explicitly so reviewers can validate them.

### 1.2 From Ad-Hoc Audits to Reusable Contracts

The [device-family, metric, and component consistency audit (#193)](https://github.com/hh9527/lab-ontology/issues/193) originated from a recurring modeling failure mode: substituting one device family for another in an existing query sometimes requires renaming fields, sometimes fails to compile `GROUP BY` clauses, and sometimes executes cleanly while silently altering aggregation semantics.

Each failure requires a different class of evidence:

- Field renames stem from the **public interface**.
- Grouping failures stem from **published query capabilities**.
- Metric shifts stem from **join expressions and aggregation semantics**.

Ad-hoc spreadsheet diffs can patch today's schema, but they provide no durable contract for the next modeler adding a tenth device view: which capabilities are mandatory to inherit, and which divergences are legitimate?

By making **verifiable semantic contracts** the core asset, OntoLens constrains future additions, enables version-to-version comparison, produces falsifiable counterexamples, and feeds stabilized patterns back into Telora's constructors.

---

## 2. Goals, Non-Goals, and Boundaries

### 2.1 Stakeholders and Deliverables

| Stakeholder | Core Question | OntoLens Deliverable |
|---|---|---|
| **Modeler** | Can a new device family reuse existing queries? | Role requirements, missing capabilities, reproducible queries showing behavioral gaps |
| **Reviewer** | Does this change break existing consumers? | Semantic diff, impacted contracts, replayable counterexamples |
| **Domain Maintainer** | Is a discrepancy a defect or an intentional domain boundary? | Cross-peer evidence, documented override rationales, historical drift |
| **Compiler Developer** | Do constructors or query rewrites preserve semantics? | Implementation-independent property tests and shrunk failure fixtures |

### 2.2 Capability Pillars

OntoLens is structured around four progressive capabilities:

1. **Observe** published facts directly from compiled artifacts.
2. **Analyze** structural properties across entities, members, and relationships.
3. **Verify** explicitly declared semantic commitments against artifacts and query behavior.
4. **Discover** undocumented regularities or counterexamples for human review.

Discovered patterns are strictly advisory until ratified by domain maintainers. Uniformity across existing tables does not imply correctness—nine datasets missing tenant scoping may simply share the same defect.

### 2.3 Repository Boundaries & Non-Goals

| System | Ownership |
|---|---|
| **Telora** | Ontology authoring, compilation, constructors, and build-time checks |
| **Domain Repos (e.g., IC)** | Domain contracts, role bindings, legitimate overrides, and remediation debt |
| **OntoLens** | Reusable observation, structural/semantic comparison, and verification engine |

**Non-Goals (Initial Releases):**

- Defining a new ontology authoring language or general-purpose rule DSL.
- Replacing the query planner or execution engine.
- Automatically adjudicating domain truth without explicit contracts.
- Requiring Telora to alter its published artifact format in `v0.x`.

---

## 3. Guide-Level Explanation: Contracts via Invariance and Symmetry

### 3.1 Formulation

Model an observation as `observe(M, Q, D)` over a model `M`, query `Q`, and dataset `D`. Depending on the check, `observe` may read published metadata, compile a query, or execute it to obtain results. A contract states how an observable must behave under a controlled transformation:

```text
Given precondition P(M, Q, D), let (M', Q', D') = T(M, Q, D).
Require: observe(M', Q', D') ≈ R(observe(M, Q, D))
```

- `T` is an **input transformation** (e.g., substituting a device family, swapping link endpoints, injecting cross-tenant records).
- `R` is the **expected output transformation** (e.g., reversing directed edges; the identity function `id` for strict invariants).
- `≈` specifies the **equivalence relation**—type compatibility, set equality, multiset equality, ordering, or scalar aggregate equality. Choosing an overly coarse `≈` hides bugs, just as global distinct counts masked double-counting in [Section 1.1](#11-a-minimal-counterexample-silent-metric-inflation).

Symmetry holds over *selected observables*, not entire objects. Substituting a server for a network device requires shared queries to compile with compatible types and granularity, not identical row counts. Conversely, swapping A/Z endpoints in an undirected topology must preserve the exact neighbor set.

Not every constraint is naturally expressed as a symmetry. Primary-key uniqueness, required member presence, and non-invertible subset restrictions are direct predicates. The core library must support direct predicates natively rather than forcing artificial inverse transformations.

### 3.2 Candidate Contract Families (from IC)

The following six contract families—distilled from the [symmetry analysis in #193](https://github.com/hh9527/lab-ontology/issues/193#issuecomment-7614219811)—serve as initial design targets, not universal axioms for all ontologies:

| Contract Family | Semantic Commitment | Falsifying Counterexample |
|---|---|---|
| **Tenant & Site Projection** | Direct `Component -> Tenant` agrees with `Component -> Host -> Tenant`; injecting foreign-tenant data leaves local results invariant | Both paths are individually unique yet resolve to different tenants; `site` may legitimately be null |
| **Device Family Substitution** | Substituting a peer entity in the same role preserves shared members, query capabilities, and output types | Terminal block timestamp masquerades as creation time; `searchable` does not imply `groupable` |
| **Relationship Direction & Cardinality** | Expanding dimensions along unique attribution preserves fact granularity without dropping fact rows | Target declared optional actually matches two rows; inner join drops unattributed facts |
| **Time-Series Observations** | Peer metrics share temporal comparison operators, UTC bucketing, and comparable statistical roles | Identically named averages apply different weightings; whether sampling keys require tenant scoping depends on actual uniqueness |
| **Link Endpoint Involution** | A/Z edges appear in matching pairs, merged links cover both ends, and undirected neighbors are invariant under A/Z swap | Both paired edges reference the A-end; directed downstream must invert to upstream under swap |
| **Subsets, Duality & State Decomposition** | Restricted views equal parent plus predicate; primary attribution and relatedness carry distinct contracts; health and operational states remain orthogonal | OLT classification is fixed; primary vs. related alarms must not be forced into identical match semantics |

### 3.3 Closed-World Coverage

All six families share a prerequisite: **the analyzer must know what is in scope.** Within a contract's declared scope, every new dataset or relationship must be explicitly classified or excluded.

- Auditing only entities that already have a `manufacturer` field silently misses devices lacking it altogether.
- Auditing only A-end relationships silently misses entities that declare only a Z-end.
- Outside declared scope, the analyzer must never infer roles via naming heuristics.

---

## 4. Reference-Level Explanation

### 4.1 Separation of Concerns

OntoLens enforces strict separation across four layers:

| Layer | Responsibility | Link Example | Owner |
|---|---|---|---|
| **Model Facts** | What the artifact actually publishes | Endpoints, direction, join keys, and cardinality of two edges | Publisher (extracted by adapter) |
| **Domain Contracts** | Which entities fulfill which roles and capabilities | Which devices participate in links; which fields denote A/Z ends | Domain repository |
| **Invariants** | Under which preconditions and transforms an observable holds | Swapping A/Z yields a 1-to-1 bijection of edge signatures | OntoLens core (parameterized by contract) |
| **Governance Policy** | How findings affect CI gates and release workflows | Whether legacy gaps are temporarily waived | Domain repository |

**Epistemic boundary:** Only information directly traceable to the input artifact is recorded as a *Model Fact*. Role bindings, derived indices, and verdicts are stored separately. The analyzer must never backfill missing artifact metadata with contract defaults and subsequently report `pass`.

Shared-interface invariants apply strictly to contract-bound slots: two device families may share `manufacturer` groupability while employing different identity-resolution strategies.

### 4.2 Data Flow and Dependency Direction

```text
Telora Wasm -> Node.js Host -> Telora Adapter -> Model IR -> Semantic Index -> inspect
                                                    |              |
Domain Contract ------------------------------------+--------------+-> Rule Evaluator
                                                                             |
Governance Policy ----------------------------------------------------> Diagnostics & Exit Code
```

1. **Host (Node.js):** Reads the artifact and extracts the `telora.build.information` WebAssembly custom section via the standard WebAssembly API. Static analysis never instantiates or executes the target Wasm module.
2. **Telora Adapter:** Parses `ontology.knowledge`, validates schema version and required fields, lowers it into **Model IR**, and attaches capability flags plus provenance paths.
3. **MoonBit Core:** Builds a read-only **Semantic Index** supporting lookup by stable ID, member enumeration, and incoming/outgoing edge traversal. The graph representation preserves parallel edges, self-loops, and direction—never collapsing distinct relationships between identical endpoints.
4. **Rule Evaluator:** Purely evaluates obligations over `(Model IR, Semantic Index, Domain Contract)` and returns per-subject verdicts with evidence. Rules perform no filesystem I/O and have no visibility into waiver ledgers.
5. **Host Governance & Reporting:** Applies governance policy (`overrides` / `debt`), renders deterministic terminal or JSON output, and computes the process exit code. Waivers alter gate disposition only; underlying violations remain visible in reports.

The MoonBit core has zero dependency on Node.js, Telora JSON paths, or IC-specific domain names. Initially, Node.js invokes MoonBit's JavaScript build artifact to reuse existing artifact-reading utilities while keeping MoonBit's default Wasm target active and cross-validating both backends against identical core fixtures. No cross-Wasm ABI is defined in `v0.x`.

### 4.3 Model IR Minimum Requirements

Model IR is the canonical internal representation of published facts. Its schema, version negotiation, identity stability, and serialization format will be specified in **RFC 002**. At minimum, Model IR must satisfy:

- **Identity:** Distinguish datasets, scoped members, and relationships; decouple public names from stable object identities.
- **Semantics:** Preserve logical types, nullability, filter/group capabilities, granularity, subset scopes, and endpoint cardinalities.
- **Expressions:** Preserve the tree structure and evaluation order of join expressions; specifically, never lower `Prefer` into `Or`.
- **Observability:** Record artifact format, version, capability coverage, and provenance paths; explicitly distinguish *known empty*, *omitted*, and *uninterpretable*.
- **Forward Compatibility:** Never silently discard unknown required semantics; isolatable omissions may degrade only the checks that depend on them.

The Semantic Index is strictly derived, rebuildable state.

### 4.4 Library-First API and Role Binding

Callers must be able to execute a complete analysis in memory without spawning a CLI or assuming a repository layout. The conceptual pipeline (not a frozen MoonBit signature) is:

```text
decode(artifact)                   -> Model + Capabilities + Origins
index(model)                       -> SemanticIndex
bind(contract, index)              -> Subjects + Obligations
evaluate(obligations, index)       -> Findings + Coverage
compare(before, after, identities) -> SemanticDelta
decide(findings, policy)           -> GateDecision
```

`bind` defines the domain isolation boundary. Domain projects map concrete public symbols onto abstract roles; core rules operate exclusively on role selections, member signatures, relationship projections, and transformations. Rules never inspect raw Telora JSON, and report renderers never reinterpret match semantics.

For example, a domain contract might define a role for devices supporting vendor-level reporting (illustrative JSON only, not a frozen parser schema):

```json
{
  "role": "VendorReportableDevice",
  "slot": "manufacturer",
  "requires": ["present", "groupable"],
  "bindings": {
    "network_device": "device_manufacturer",
    "source_FCSwitchDevice": "manufacturer"
  }
}
```

Two safeguards apply to role binding:

1. **Capability equivalence is distinct from query portability.** Mapping `device_manufacturer` and `manufacturer` to the same slot verifies shared capabilities, not identical SQL/query identifiers. Requiring a uniform public name must be declared as a separate public-symbol check.
2. **Role membership must be independent of slot bindings.** Otherwise, deleting a binding entry would silently drop the entity from validation.

Core rules will first be implemented directly in MoonBit; recurring primitives (presence, signature compatibility, pairing, uniqueness, restriction inheritance, path agreement) will be extracted from concrete usage. Simple declarative checks belong in configuration; expression traversals and path compositions remain code.

### 4.5 Evaluation Semantics and Verdicts

Each rule declares a stable ID, target scope, required evidence capabilities, and predicate. Evaluation first resolves scope; when no subjects match, coverage is reported explicitly, and non-empty role requirements are enforced via dedicated coverage checks.

| Verdict | Condition | Default Disposition (Required Rule) |
|---|---|---|
| `pass` | Required evidence is present and the predicate holds | Allow |
| `fail` | A concrete counterexample violates the predicate | Block unless matched by an active waiver |
| `unknown` | Required evidence is missing or uninterpretable | Block and report missing capabilities |
| `not_applicable` | Subject is known to fall outside the rule's scope | Exclude from pass count |

- **Fatal Execution Errors:** Corrupted artifacts, missing required Wasm sections, or malformed contracts terminate with a non-zero exit code and diagnostic stage—never an empty or passing report.
- **Diagnostic Payload:** Every finding must include rule ID, subject, expected condition, actual observation, and provenance path (or missing capability).
- **Determinism:** Given identical model, contract, and tool versions, findings are stably ordered by `(rule_id, subject)` for reproducible CI diffs.

### 4.6 Semantic Diffing

To prevent simultaneous schema regression and contract relaxation from masking each other as a green build, semantic diffing separates changes along two axes:

1. Compare `artifact_before` vs. `artifact_after` under the **same contract**.
2. Compare `contract_before` vs. `contract_after` against the **same artifact**.

Renames are reported only when backed by stable IDs or explicit identity mappings; structural similarity produces rename *candidates* only.

| Change | Expected Review Signal |
|---|---|
| Physical column refactored; public interface and match semantics unchanged | Provenance change; no public capability regression |
| `manufacturer` downgraded from `groupable` to `searchable` only | Filtering preserved; existing grouping templates may fail to compile |
| `MainDevice.match` changed from `Prefer` to `Or` | Match strategy change; surfaces conflicting-key counterexample |
| Artifact stops emitting join keys | Evidence coverage drop; prior `pass` verdicts invalidated |

### 4.7 Dual-Ledger Governance

Adopting the dual-ledger model piloted in `#193`, exceptions are partitioned into two mutually exclusive ledgers:

- **`overrides`**: Legitimate, permanent domain boundaries.
- **`debt`**: Known violations tracked for remediation.

Each entry pins `(rule_id, subject, violation_fingerprint, rationale, review_condition)`. Stale entries must be pruned once resolved; an `unknown` verdict (insufficient evidence) must never clear a `debt` entry.

CI must diff **exact violation fingerprints and coverage**, not aggregate violation counts. If a device carries a waiver for *"manufacturer is not groupable"* and a later commit removes the `manufacturer` field entirely, the total violation count remains `1`, but the violation fingerprint has changed—the existing waiver must not permit the new regression. Reports always preserve both the raw verdict and the governing waiver entry so reviewers can audit why a change was allowed to merge.

---

## 5. End-to-End Case Study: Physical Link A/Z Involution

### 5.1 Static Parity and Coverage

A domain contract declares participating link roles, A/Z endpoint field correspondences, and the signature components that must remain invariant. The generic verifier takes an involution `swap`—a transformation swapping endpoint roles and corresponding join-key fields while preserving subject, direction, cardinality, and auxiliary predicates, such that `swap(swap(s)) == s` for all mapped signatures `s`.

For each subject `d`, collect the **multisets** of A-end and Z-end relationship signatures `A(d)` and `Z(d)` and check:

```text
coverage(d):  required(d) => size(A(d)) + size(Z(d)) > 0
parity(d):    map(swap, A(d)) == Z(d)
```

Using multisets detects duplicate edges. Anchoring `coverage(d)` on the contract's required subject set catches simultaneous deletion of both endpoints. Enforcing *exactly one* edge per end is expressed as a separate uniqueness obligation.

| Minimal Fixture | Expected Verdict |
|---|---|
| One A-end and one Z-end edge whose signatures match under `swap` | `coverage`: `pass`; `parity`: `pass` |
| Z-end edge deleted | `parity`: `fail` (cites A-end provenance and expected Z-end signature) |
| Z-end edge retains name, but join key still references A-end | `parity`: `fail` (pinpoints mismatched key) |
| Both endpoints deleted for a required subject | `coverage`: `fail` |
| Artifact provides edge summaries only (incomplete edge set) | `parity`: `unknown` (reports missing complete-edge capability) |
| Unrelated non-link entity in the same artifact | `not_applicable` |

Static parity does not guarantee runtime query correctness, nor does it imply that a merged link relation covers both endpoints; merged-edge coverage is verified independently.

### 5.2 Full Verification Lifecycle

Consider devices `A` and `B` connected by an undirected link `L(A -> A-end, B -> Z-end)`, with a query computing neighbors of `A`. Swapping `L`'s endpoints without altering device identities must leave the result invariant. However, a query planner that traverses only the A-end relation returns `{B}` before the swap and `{}` after—even when both endpoint edges and the merged relation are validly published.

| Stage | Mechanism | Durable Artifact / Evidence |
|---|---|---|
| **1. Observe** | Extract endpoint edges and merged join keys from the same artifact | Provenance-linked edge signatures |
| **2. Static Verify** | Check A/Z parity and independently verify merged-key coverage | Exact missing or mismatched branch |
| **3. Metamorphic Test** | Host compiles and executes query on original vs. endpoint-swapped data | Input fixture, query, expected transform `R`, actual results |
| **4. Mutation Test** | Deliberately drop Z branch, corrupt join key, or flip direction | Matrix mapping each fault to the rule/test that caught it |
| **5. Regression** | Shrink failing counterexample to minimal fixture (two devices, one link) | Self-contained, database-free replayable text fixture |
| **6. Constructive Guarantee** | Add paired-endpoint constructor in Telora emitting both ends and merge atomically | Structural correctness by construction, still externally verified |

Two testing disciplines play complementary roles:

- **Metamorphic testing** applies *valid* transformations to inputs and asserts output covariance under `R`. Failures indicate defects in the model, compiler, or property assumptions.
- **Mutation testing** injects *deliberate faults* into models or implementations. Failures indicate blind spots in the test suite (or an equivalent mutant).

Metamorphic equality alone is vulnerable to vacuous satisfaction (a broken implementation returning `{}` on every input satisfies `f(D) == f(swap(D))`). Minimal fixtures must therefore pair metamorphic relations with **anchor assertions** (e.g., `neighbors(A) == {B}`), then expand systematically to self-loops, parallel edges, and identically named devices across tenants to pin down deduplication and isolation semantics. Randomized exploration records PRNG seeds, artifact versions, and shrunk fixtures; CI replays known counterexamples first.

---

## 6. Verification Tiers and Formal Boundaries

OntoLens is designed as a tiered verification stack where each backend operates within an explicit soundness boundary:

| Tier / Engine | Best-Suited Role | Soundness Boundary |
|---|---|---|
| **Telora** | Prevent local errors via types, constructors, and publish-time checks | Authoring and compilation invariants |
| **MoonBit Core** | Exhaustively inspect published structure; generate transforms and counterexamples | Current artifact and declared contracts |
| **Test Host** | Execute queries, check metamorphic relations, replay counterexamples | Executed fixtures and target query backend |
| **Z3 (SMT)** | Check satisfiability of `A ∧ ¬P` under explicit assumptions `A` | Encoded assumptions, logic fragment, and domain bounds |
| **Lean** | Prove general theorems over formalized relational and query semantics | Formalized definitions and hypotheses |

### 6.1 When to Invoke Solvers and Theorem Provers

Local structural checks cannot discharge global path invariants. Consider `Component -> Tenant`, `Component -> Device`, and `Device -> Tenant`. Ensuring that every component with a matched host shares its host's tenant cannot be proven by checking `cardinality <= 1` on each edge independently: a component `C` in tenant `T1` hosted by device `D` in tenant `T2` satisfies every local cardinality constraint while violating the global invariant.

When static structural checks are insufficient, the verification pipeline escalates in four steps:

1. **Obligation Extraction (MoonBit):** Emit explicit assumptions `A` and goal `P`, fixing nullability, missing-path, and identity-equality semantics. (For instance, `P` compares tenants only where both paths are defined; missing attribution is enforced by a separate coverage rule.)
2. **Consistency & Refutation (Z3 via SMT-LIB):** First check `sat(A)` to detect vacuous/contradictory assumptions, then check `sat(A ∧ ¬P)`. A `sat` result yields a model counterexample; `unsat` establishes validity strictly within the encoded fragment. Unsatisfiable assumptions, timeouts, `unknown`, or incomplete encodings must **never** be promoted to `pass`.
3. **Concrete Replay (Test Host):** Translate realizable SMT models into minimal datasets and replay them through the real query pipeline. If replay diverges from the solver prediction, inspect the logical encoding for omitted join predicates.
4. **Reusable Proofs (Lean):** Formalize high-leverage, recurring theorems (e.g., a left join preserves left-side row count under multiset semantics when every left row matches at most one right row and no post-filter applies). Proofs checked by Lake certify the formal specification only; alignment with production SQL generation and the analyzer remains subject to empirical testing.

### 6.2 Model IR vs. Logic IR

Future solver integrations will introduce a dedicated **Logic IR** representing proof obligations (variables, domains, assumptions, goals, bounds, provenance), kept strictly separate from **Model IR** (published facts). This separation allows the same model artifact to be evaluated under alternative assumption sets and prevents unproved properties from being encoded circularly as facts. Neither Z3 nor Lean is a runtime dependency for initial CLI releases.

---

## 7. Rationale and Alternatives Considered

### 7.1 Why MoonBit Core + Node.js Host

Relational match expressions evolve over time: `Prefer` is order-sensitive, `Or` branches may overlap, and unknown strategies must never silently degrade to plain equi-joins. MoonBit's algebraic data types and exhaustive pattern matching ensure that adapters, traversals, comparators, and diagnostics explicitly handle every variant as the IR grows. Multi-backend compilation (JS and Wasm) is a valuable secondary benefit, not the primary driver.

| Alternative | Strengths | Trade-Off for Current Phase |
|---|---|---|
| **Implement entirely inside Telora** | Immediate feedback during model authoring | Compiler and checker risk sharing the same blind spots; awkward for comparing two historical artifacts |
| **Stay entirely in JS/TS (from #193)** | Fastest reuse of existing tooling and test ecosystem | Retained as the host and differential reference; core semantic algorithms benefit from exhaustive ADTs |
| **TypeScript Host + Rust Engine** | Mature native parsing, graph, and solver ecosystems | No immediate need for native bindings; avoids cross-platform native binary distribution overhead early on |
| **MoonBit Core + Node.js Host (Selected)** | Core verified on both JS and Wasm; host reuses existing artifact loading and SQLite | Incurs newer-toolchain and dual-backend parity costs, mitigated by shared fixture suites |

Telora emitting Wasm and OntoLens compiling to Wasm are orthogonal choices—the two do not inherently share runtime objects or an ABI. If future analyses incur heavy host round-trips, we will profile serialization overhead and diagnostic latency on real artifacts before considering a native host.

---

## 8. Delivery Roadmap and Acceptance Criteria

All CLI invocations below are proposed interfaces. Input paths are supplied explicitly by callers; standard OntoLens test suites must not depend on sibling repositories.

### 8.1 `v0.1` — Observe

```sh
ontolens inspect model.wasm --json
ontolens inspect model.wasm --entity network_device
```

**Acceptance Criteria:**

- Minimal text fixtures verify adaptation, indexing, parallel edges, self-loops, empty collections, and unobserved fields.
- Against a real IC artifact, dataset IDs, relationship IDs, selected join keys, and provenance paths match published metadata item-for-item (without hardcoding point-in-time entity counts into generic rules).
- Corrupted artifacts or missing required custom sections exit non-zero and identify the failing pipeline stage.
- MoonBit's JS and Wasm backends produce identical structured outputs across the core fixture suite.

### 8.2 `v0.2` — Verify Structure

```sh
ontolens lint model.wasm --contract ic-contract.json --json
```

**Acceptance Criteria:**

- All six fixtures from [Section 5.1](#51-static-parity-and-coverage) pass, alongside vendor groupability and KPI temporal filter operator checks.
- Fault injection (deleting an endpoint edge, removing groupability, dropping a comparison operator from valid fixtures) triggers the exact expected rule and subject.
- Overlapping rules from `#193` are shadow-compared per subject on the same artifact and contract *prior to waivers*, with every discrepancy accounted for.
- CI fails (never passes on zero violations) when a required rule evaluates to `unknown`.

### 8.3 Subsequent Milestones and Entry Gates

| Milestone | Scope | Gate to Proceed |
|---|---|---|
| **`v0.3` Governance** | `diff`, role contracts, `overrides`/`debt` reconciliation | Replayable before/after artifact pairs exist with stable object and violation identities |
| **`v0.4` Behavioral** | `verify`, `mutate`, counterexample shrinking and replay | Real cases exist where static checks cannot distinguish valid from buggy query implementations |
| **`v0.5` Reasoning** | Z3-backed search for locally valid, globally violating models | Null, key, and relational semantics are formally pinned and counterexamples replay reliably |
| **`v0.6` Theory** | Lean proofs for reusable relational and aggregation theorems | Multiple rules repeatedly rely on the same mathematical lemmas |
| **`v1.0` Stabilization** | Stable library API, CLI, protocol compatibility, packaging | Domain maintainers author contracts independently and detect semantic drift across upgrades |

Later milestones represent research and engineering directions, not unconditional commitments to pull in heavy dependencies. Discovery will start pragmatically with signature clustering—surfacing diffs, samples, and counterexamples so humans decide whether to codify a rule, record an override, or split a role.

### 8.4 Go / No-Go Criteria

Initial review will validate architectural fitness via three concrete demonstrations:

1. **Zero-engine-change extensibility:** Adding a new device family to an existing role checks its shared capabilities without modifying core code.
2. **Actionable diagnostics:** Corrupting a published endpoint edge pinpoints the subject, missing counterpart signature, and artifact provenance.
3. **Honest degradation:** Substituting an incomplete artifact transitions the same check from a definitive verdict to an explainable `unknown`.

Failure on any of the three blocks expanding rule coverage until the observation layer or rule boundary is fixed. Long-term success returns to [Section 1.1](#11-a-minimal-counterexample-silent-metric-inflation): a reviewer traces an innocuous relationship edit to affected queries, inspects a single concrete alarm that inflates aggregates, and commits that counterexample as a permanent regression fixture.

---

## 9. Unresolved Questions and Review Decisions

This RFC requests sign-off on four decisions:

1. **Core abstraction:** Adopt *"precondition-bounded, observable, falsifiable semantic contracts"* as the fundamental unit of OntoLens, with domain repositories owning roles, bindings, and exception ledgers.
2. **Runtime & tooling boundary:** Approve the MoonBit core + Node.js host architecture for standalone artifact analysis, deferring any general-purpose rule DSL and cross-Wasm ABI.
3. **Fail-closed evidence policy:** Block CI when required checks evaluate to `unknown`, and treat drops in evidence coverage as first-class review signals.
4. **Anchor scenarios:** Use physical link A/Z involution as the first end-to-end case study, and retain primary alarm attribution (`Prefer` vs. `Or`) and cross-tenant projection as stress tests for abstraction adequacy.

### Handoff to RFC 002 (Model IR and Versioning Protocol)

Using the scenarios above, **RFC 002** must resolve three concrete design questions against real artifacts and minimal fixtures before freezing `v1` IR types:

1. How to losslessly represent `Prefer` vs. `Or` (and extensible match combinators) in Model IR.
2. How to cleanly separate *absent edge* from *unobserved edge* in capability and provenance metadata.
3. How to preserve stable object identity across public symbol renames.
