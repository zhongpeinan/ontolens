import fs from "node:fs/promises";
import { inspectTeloraWasm, lintTeloraWasm } from "./telora_host.mjs";

const USAGE = "Usage: ontolens inspect <model.wasm> [--entity <id> | --relation <id>] [--json]\n" +
  "       ontolens lint <model.wasm> --contract <contract.json> [--json]";

function parseArgs([command, ...args]) {
  if (command !== "inspect" && command !== "lint") {
    throw new Error("expected inspect or lint");
  }

  let artifact;
  let contract;
  let json = false;
  let selector = { kind: "overview" };
  let positionalOnly = false;
  for (let i = 0; i < args.length; i++) {
    const arg = args[i];
    const selectorOption = positionalOnly ? null : /^(--entity|--relation)(?:=([\s\S]*))?$/.exec(arg);
    if (!positionalOnly && arg === "--") {
      positionalOnly = true;
    } else if (!positionalOnly && arg === "--json") {
      if (json) throw new Error("--json must appear only once");
      json = true;
    } else if (command === "lint" && !positionalOnly && arg === "--contract") {
      if (contract) throw new Error("duplicate --contract");
      contract = args[++i];
      if (!contract || contract.startsWith("-")) throw new Error("--contract requires a path");
    } else if (command === "inspect" && selectorOption) {
      if (selector.kind !== "overview") {
        throw new Error("choose at most one selector (--entity or --relation)");
      }
      const [, flag, inlineId] = selectorOption;
      const id = inlineId ?? args[++i];
      if (!id || (inlineId === undefined && id.startsWith("-"))) {
        throw new Error(`${flag} requires an ID`);
      }
      selector = { kind: flag.slice(2), id };
    } else if (!positionalOnly && arg.startsWith("-")) {
      throw new Error(`unknown option ${JSON.stringify(arg)}`);
    } else {
      if (artifact !== undefined) throw new Error("expected exactly one artifact path");
      artifact = arg;
    }
  }

  if (!artifact) throw new Error("an artifact path is required");
  if (command === "lint" && !contract) throw new Error("--contract is required");
  return { artifact, json, selector, contract };
}

function displayString(value) {
  return value.replace(/[\u0000-\u001f\u007f-\u009f]/g, (character) =>
    `\\u${character.charCodeAt(0).toString(16).padStart(4, "0")}`,
  );
}

function formatEvidence(paths) {
  return paths.length ? paths.map(formatJson).join(", ") : "(none)";
}

function formatListing(label, listing, itemLines = listing.items.map((id) => `  ${displayString(id.at(-1))}`)) {
  const { count, coverage, reason, at } = listing;
  const detail = reason === null ? coverage : `${coverage}, ${reason}`;
  return [
    `${label}: ${count} observed (coverage: ${detail})`,
    ...itemLines,
    `  Evidence: ${formatEvidence(at)}`,
  ];
}

function formatJson(value) {
  return displayString(JSON.stringify(value));
}

function formatField(ref) {
  return ref.slice(1).map(formatJson).join(".");
}

function formatPredicate(value) {
  if (value.op === "eq") {
    return `${formatField(value.from)} = ${formatField(value.to)}`;
  }
  if (value.op === "comparison") {
    return `${formatField(value.operand)} ${displayString(value.operator)} ${formatJson(value.input)}`;
  }
  return formatJson(value);
}

function formatExpression(value, indent = "    ") {
  if (value?.inputs) {
    return [
      `${indent}${value.op}`,
      ...value.inputs.flatMap((input, index) => [
        ...(value.op === "prefer" ? [`${indent}  Branch ${index + 1}`] : []),
        ...formatExpression(input, indent + (value.op === "prefer" ? "    " : "  ")),
      ]),
    ];
  }
  return [`${indent}${formatPredicate(value)}`];
}

function formatFact(label, fact, { expression = false, profile = false, indent = "  " } = {}) {
  if (fact === undefined) return [];
  const lines = [];
  const evidenceIndent = `${indent}  `;
  if (fact.state === "unavailable") {
    lines.push(`${indent}${label}: unavailable (${fact.reason})`);
  } else {
    const value = profile && fact.value !== null ? fact.value.raw : fact.value;
    if (expression && value?.inputs) {
      lines.push(`${indent}${label}:`, ...formatExpression(value, evidenceIndent));
    } else if (profile && Array.isArray(value) && value.length > 0) {
      lines.push(`${indent}${label}:`, ...value.map((item) => `${evidenceIndent}${formatJson(item)}`));
    } else {
      const detail = expression && value !== null
        ? formatPredicate(value)
        : (typeof value === "string" ? displayString(value) : formatJson(value));
      lines.push(`${indent}${label}: ${detail}`);
    }
  }
  lines.push(`${evidenceIndent}Evidence: ${formatEvidence(fact.at)}`);
  for (const [pointer, paths] of Object.entries(fact.origins ?? {})) {
    lines.push(`${evidenceIndent}Origin ${formatJson(pointer)}: ${formatEvidence(paths)}`);
  }
  return lines;
}

function formatInspection(inspection) {
  const { kind, source } = inspection;
  const lines = [
    `Artifact SHA-256: ${source.sha256}`,
    `Profile: ${displayString(source.profile)}`,
    `Adapter: ${displayString(source.adapter)}`,
  ];
  if (source.revision !== null) {
    lines.push(`Revision: ${displayString(source.revision)}`);
  }
  if (kind === "overview") {
    return lines.concat(
      formatListing("Datasets", inspection.datasets),
      formatListing("Relations", inspection.relations),
      formatListing("Links", inspection.links),
    );
  }

  const { id, status, at, record } = inspection;
  lines.push(`${kind === "entity" ? "Entity" : "Relation"} ${displayString(id)} — ${status}`);
  lines.push(`  Evidence: ${formatEvidence(at)}`);
  if (status !== "found") {
    const { coverage, reason } = inspection;
    lines.push(`  Coverage: ${reason === null ? coverage : `${coverage} (${reason})`}`);
    return lines;
  }

  if (kind === "entity") {
    const fields = record.fields.items.flatMap((field) => [
      `  ${displayString(field.id.at(-1))}`,
      ...formatFact("Key", field.key, { indent: "    " }),
      ...formatFact("Time", field.time, { indent: "    ", profile: true }),
    ]);
    return lines.concat(
      formatFact("Symbol", record.symbol),
      formatFact("Kind", record.kind),
      formatFact("Source", record.source),
      formatFact("Grain", record.grain),
      formatFact("Group identity", record.group_identity, { profile: true }),
      formatFact("Samples", record.samples, { profile: true }),
      formatListing("Fields", inspection.fields, fields),
      formatListing("Dimensions", inspection.dimensions),
      formatListing("Measures", inspection.measures),
      formatListing("Incoming", inspection.incoming),
      formatListing("Outgoing", inspection.outgoing),
    );
  }
  return lines.concat(
    formatFact("From", record.from),
    formatFact("To", record.to),
    formatFact("From cardinality", record.from_cardinality),
    formatFact("To cardinality", record.to_cardinality),
    formatFact("Key", record.key, { expression: true }),
    formatFact("Guard", record.guard, { expression: true }),
    formatFact("From role", record.from_role),
    formatFact("To role", record.to_role),
  );
}

function errorMessage(error) {
  return displayString(error instanceof Error ? error.message : String(error));
}

function formatLint({ source, findings, blocking }) {
  const lines = [`Artifact SHA-256: ${source.sha256}`];
  for (const finding of findings) {
    const { rule, subject, verdict, required, expected, observed, coverage, evidence } = finding;
    lines.push(
      `${verdict} ${displayString(rule)} ${formatJson(subject)} (${required ? "required" : "optional"})`,
      `  Expected: ${formatJson(expected)}`,
      `  Observed: ${formatJson(observed)}`,
      `  Coverage: ${coverage}`,
      `  Evidence: ${formatJson(evidence)}`,
    );
  }
  lines.push(blocking ? "Blocking" : "Non-blocking");
  return lines.join("\n");
}

export async function main(args) {
  const helpArgs = ["inspect", "lint"].includes(args[0]) ? args.slice(1) : args;
  if (helpArgs.length === 1 && ["--help", "-h"].includes(helpArgs[0])) {
    console.log(USAGE);
    return 0;
  }

  let options;
  try {
    options = parseArgs(args);
  } catch (error) {
    console.error(`usage: ${errorMessage(error)}\n${USAGE}`);
    return 2;
  }

  let bytes;
  try {
    bytes = await fs.readFile(options.artifact);
  } catch (error) {
    console.error(`read error [${error.code ?? "read_failed"}]: ${errorMessage(error)}`);
    return options.contract ? 2 : 1;
  }

  if (options.contract) {
    let contract;
    try {
      contract = new TextDecoder("utf-8", { fatal: true }).decode(await fs.readFile(options.contract));
    } catch (error) {
      console.error(`contract read error: ${errorMessage(error)}`);
      return 2;
    }
    try {
      const result = await lintTeloraWasm(bytes, contract);
      if (!result.ok) {
        for (const { stage = "contract", code, path, message } of result.diagnostics) {
          console.error(`${stage} error [${code}] at ${formatJson(path)}: ${displayString(message)}`);
        }
        return 2;
      }
      console.log(options.json ? JSON.stringify(result.report) : formatLint(result.report));
      return result.report.blocking ? 1 : 0;
    } catch (error) {
      console.error(`lint error [bridge_failed]: ${errorMessage(error)}`);
      return 2;
    }
  }

  try {
    const result = await inspectTeloraWasm(bytes, options.selector);
    for (const diagnostic of result.diagnostics) {
      const { stage, severity, code, path, message } = diagnostic;
      const location = path ? ` at ${formatJson(path)}` : "";
      console.error(`${stage} ${severity} [${code}]${location}: ${displayString(message)}`);
    }
    if (!result.ok) return 1;

    const { inspection } = result;
    console.log(options.json ? JSON.stringify(inspection) : formatInspection(inspection).join("\n"));
    switch (inspection.status) {
      case "absent":
        return 3;
      case "unobserved":
        return 4;
      default:
        return 0;
    }
  } catch (error) {
    console.error(`inspect error [bridge_failed]: ${errorMessage(error)}`);
    return 1;
  }
}
