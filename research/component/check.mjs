import assert from "node:assert/strict";
import { statSync, writeFileSync } from "node:fs";
import path from "node:path";
import { pathToFileURL } from "node:url";
import { DEFAULT_LIMITS, extractTeloraSection, inspectTeloraWasm, TELORA_SECTION_NAME } from "../../host/telora_host.mjs";
import { buildTestWasm, SYNTHETIC_TELORA_JSON } from "../../host/telora_fixture.mjs";

const output = path.resolve(process.argv[2]);
const mode = process.argv[3] ?? "check";
const cases = [
  ["overview", ""], ["entity", "alarm"], ["entity", "absent"],
  ["relation", "alarm_main_device"], ["relation", "absent"], ["entity", "不存在🔎"],
];
function artifact(payload, trappingStart = false) {
  const sections = buildTestWasm([{ name: TELORA_SECTION_NAME, payload }]);
  if (!trappingStart) return sections;
  const start = [
    1, 4, 1, 0x60, 0, 0, // One () -> () type.
    3, 2, 1, 0, // Function 0 uses that type.
    8, 1, 0, // Call function 0 on instantiation.
    10, 5, 1, 3, 0, 0, 0x0b, // Function 0 traps with unreachable.
  ];
  return Uint8Array.from([...sections.subarray(0, 8), ...start, ...sections.subarray(8)]);
}
function argumentsFor(wasm) {
  const section = extractTeloraSection(wasm);
  assert.equal(section.ok, true);
  return [
    new TextDecoder("utf-8", { fatal: true }).decode(section.sectionBytes),
    section.sha256,
    DEFAULT_LIMITS.maxSectionBytes,
    DEFAULT_LIMITS.maxRecords,
    DEFAULT_LIMITS.maxExpressionDepth,
  ];
}
const fixture = artifact(mode === "check"
  ? SYNTHETIC_TELORA_JSON.replace("synthetic-v1", "合成🔎")
  : SYNTHETIC_TELORA_JSON, mode === "check");
const args = argumentsFor(fixture);

const implementations = {
  async js() {
    const js = await import(pathToFileURL(path.join(output, "reused-js.mjs")));
    return (...input) => {
      const result = JSON.parse(js.load(...input));
      if (result.error) throw Object.assign(new Error("load failed"), { payload: result.error });
      const id = result.id;
      return {
        overview: () => js.overview(id),
        lookup: (kind, key) => js.lookup(id, kind === "relation", key),
        [Symbol.dispose]: () => js.drop(id),
      };
    };
  },
  async component() {
    const { inspection } = await import(pathToFileURL(path.join(output, "jco/inspection.js")));
    return inspection.load;
  },
};

function query(session, kind, id) {
  return kind === "overview" ? session.overview() : session.lookup(kind, id);
}
if (mode === "check") {
  const expectedCases = [];
  const expectedErrors = [];
  for (const [name, initialize] of Object.entries(implementations)) {
    const load = await initialize();
    const session = load(...args);
    for (const [kind, id] of cases) {
      const expected = await inspectTeloraWasm(fixture, { kind, id }, {
        bridgePath: path.join(output, "bridge.mjs"),
      });
      assert.equal(expected.ok, true);
      assert.deepEqual(JSON.parse(query(session, kind, id)), expected.inspection);
      if (name === "js") expectedCases.push({ kind, id, inspection: expected.inspection });
    }
    const invalidArtifacts = [
      artifact("{"),
      artifact('{"version":2,"entries":{}}'),
      artifact(SYNTHETIC_TELORA_JSON.replace('"to_dataset":"device"', '"to_dataset":"no-device"')),
    ];
    for (const invalid of invalidArtifacts) {
      const expected = await inspectTeloraWasm(invalid, { kind: "overview" }, {
        bridgePath: path.join(output, "bridge.mjs"),
      });
      assert.equal(expected.ok, false);
      if (name === "js") expectedErrors.push({ args: argumentsFor(invalid), diagnostics: expected.diagnostics });
      assert.throws(() => load(...argumentsFor(invalid)), ({ payload }) => {
        assert.deepEqual(JSON.parse(payload), expected.diagnostics);
        return true;
      });
    }

    const other = load(...args);
    session[Symbol.dispose]();
    assert.throws(() => session.overview());
    assert.equal(other.overview(), loadAndDrop(load));
    other[Symbol.dispose]();
    for (let i = 0; i < 1_000; i++) loadAndDrop(load);
    console.log(name, "matches #5 inspection evidence and load diagnostics, rejects use after disposal");
  }
  writeFileSync(path.join(output, "cases.json"), JSON.stringify({ args, expectedCases, expectedErrors }));
  for (const file of ["bridge.mjs", "reused-js.mjs", "inspection.wasm", "jco/inspection.js", "jco/inspection.core.wasm"]) {
    console.log(file, statSync(path.join(output, file)).size);
  }
} else {
  assert.equal(typeof global.gc, "function", "run with --expose-gc");
  const load = await implementations[mode]();
  const lookups = Number(process.argv[4] ?? 100_000);
  assert.ok(Number.isSafeInteger(lookups) && lookups > 0);
  for (let i = 0; i < 100; i++) loadAndDrop(load);
  const baseline = memory();
  const loadMs = elapsed(1_000, () => load(...args)[Symbol.dispose]());
  const session = load(...args);
  const lookupMs = elapsed(lookups, i => {
    const [kind, id] = cases[1 + i % 4];
    return query(session, kind, id).length;
  });
  const live = memory();
  session[Symbol.dispose]();
  const disposed = memory();
  console.log(JSON.stringify({ mode, loadMs, lookupMs, lookups, baseline, live, disposed }));
}
function loadAndDrop(load) {
  const handle = load(...args);
  const value = handle.overview();
  handle[Symbol.dispose]();
  return value;
}
function elapsed(count, operation) {
  const start = performance.now();
  for (let i = 0; i < count; i++) operation(i);
  return performance.now() - start;
}
function memory() {
  global.gc();
  const { rss, heapUsed, external } = process.memoryUsage();
  return { rss, heapUsed, external };
}
