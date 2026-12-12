import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import { lintTeloraWasm } from "../host/telora_host.mjs";

const digest = (bytes) => createHash("sha256").update(bytes).digest("hex");
const key = ({ rule, subject }) => JSON.stringify([rule, subject]);

async function reconcile([artifact, contractFile, referenceFile]) {
  if (!artifact || !contractFile) throw new Error("Expected artifact and contract paths");
  const contract = readFileSync(contractFile);
  const result = await lintTeloraWasm(readFileSync(artifact), new TextDecoder("utf-8", { fatal: true }).decode(contract));
  if (!result.ok) throw new Error(JSON.stringify(result.diagnostics));
  const { source, findings } = result.report;
  const contractSha256 = digest(contract);
  console.log(JSON.stringify({ sha256: source.sha256, contractSha256, findings }));
  if (!referenceFile) throw new Error("Missing #193 pre-waiver reference");
  const reference = JSON.parse(readFileSync(referenceFile, "utf8"));
  if (reference.sha256 !== source.sha256 || reference.contractSha256 !== contractSha256 ||
      reference.preWaiver !== true || !Array.isArray(reference.findings) || !reference.findings.length) {
    throw new Error("Expected matching artifact, contract and nonempty pre-waiver findings");
  }
  const actual = new Map(findings.map(f => [key(f), f.verdict]));
  const seen = new Set();
  for (const expected of reference.findings) {
    const id = key(expected);
    if (!actual.has(id) || seen.has(id)) throw new Error("Unmatched or duplicate reference " + id);
    seen.add(id);
    if (actual.get(id) !== expected.verdict) {
      console.error(JSON.stringify({ ruleSubject: id, reference: expected.verdict, actual: actual.get(id) }));
      process.exitCode = 1;
    }
  }
  console.log(JSON.stringify({ compared: seen.size, outsideReference: [...actual.keys()].filter(id => !seen.has(id)) }));
}

reconcile(process.argv.slice(2)).catch(error => {
  console.error("Reconciliation blocked: " + error.message);
  process.exitCode = 2;
});
