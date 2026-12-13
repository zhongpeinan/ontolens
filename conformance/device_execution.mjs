// Opt-in execution with a trusted IC artifact and DARI model adapter.
import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { readFile } from "node:fs/promises";
import { createRequire } from "node:module";
import { resolve } from "node:path";
import { DatabaseSync } from "node:sqlite";
import { pathToFileURL } from "node:url";

const [artifact, adapter] = process.argv.slice(2);
assert(artifact && adapter, "Usage: node conformance/device_execution.mjs model.wasm path/to/telora-model.ts");
const url = pathToFileURL(resolve(adapter));
const requireAdapter = createRequire(url);
const dependencies = requireAdapter("../package.json").dependencies;
const core = Object.keys(dependencies).find(key => key.endsWith("/dari-core"));
assert(core, "Expected the model adapter's dari-core dependency");
const { check } = await import(pathToFileURL(requireAdapter.resolve(core)));
const { openModel } = await import(url);
const contract = JSON.parse(await readFile(new URL("../examples/ic-device-symmetry.contract.json", import.meta.url)));
const bindings = contract.roles.find(role => role.id === "device_families").bindings;
const tables = {
  network_device: "EntNetworkElementView",
  pon_device: "EntPonElement",
  server_device: "PhysicalServerView",
  source_FCSwitchDevice: "FCSwitchDevice",
  storage_device: "HuaweiStorageDevice",
};
assert.deepEqual(bindings.map(b => b.dataset).sort(), Object.keys(tables).sort());
const sha256 = createHash("sha256").update(await readFile(artifact)).digest("hex");
const host = await openModel(artifact);
const db = new DatabaseSync(":memory:");
function execute(plan) {
  const program = check(`data result = query_remote! { ${plan} }; answer tree! { Answer ["IC"] };`, host.model);
  const query = host.bind(program.bindings.get("result").modelPlan, []);
  return db.prepare(query.sql).all(...query.bindings).map(row => ({ ...row }));
}

try {
  db.exec(`CREATE TABLE EnterprisePhysicalLink(id TEXT, aNeResId TEXT, zNeResId TEXT);
    INSERT INTO EnterprisePhysicalLink VALUES ('a','1','3'),('z','3','2'),('both','1','2'),('other','3','4');`);
  for (const { dataset, properties, endpoints } of bindings) {
    // Only the current family has a table. A cross-family binding cannot pass accidentally.
    const table = tables[dataset];
    db.exec(`CREATE TABLE ${table}(id TEXT, manufacturer TEXT);
      INSERT INTO ${table} VALUES ('1','A'),('2','A'),('3','B');`);
    const maker = properties.find(p => p.role === "manufacturer").dimension;
    const source = `let d = from(ic::${dataset});`;
    const groups = execute(`${source}
      let g = d |> group_by({maker:d.${maker}});
      let r = g |> project({maker:g.maker,n:count()});
      r |> order_by(asc(r.maker)) |> truncate(20)`);
    assert.deepEqual(groups, [{ maker: "A", n: 2 }, { maker: "B", n: 1 }], dataset);
    const symbol = endpoints.attached_relation.toUpperCase();
    const links = execute(`${source}
      let l = from(ic::physical_link);
      let r = l |> exists(ic::${symbol},l,d,(d.${maker} == "A") |> unwrap_or(False))
                |> project({id:l.physical_link_id});
      r |> order_by(asc(r.id)) |> truncate(20)`);
    assert.deepEqual(links, [{ id: "a" }, { id: "both" }, { id: "z" }], dataset);
    console.log(JSON.stringify({ evidence_kind: "execution", sha256, dataset, groups, links }));
    db.exec(`DROP TABLE ${table}`);
  }
} finally {
  db.close();
  await host.close();
}
