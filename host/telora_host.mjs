import crypto from "node:crypto";
import fs from "node:fs/promises";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

export const TELORA_SECTION_NAME = "telora.build.information";

export const DEFAULT_LIMITS = Object.freeze({
  maxSectionBytes: 16 * 1024 * 1024,
  maxRecords: 100_000,
  maxExpressionDepth: 64,
});

function diagError(stage, code, message, pathPtr = "") {
  return {
    stage,
    severity: "error",
    code,
    path: pathPtr,
    subject: null,
    message,
  };
}

function normalizeBytes(input) {
  if (input instanceof Uint8Array) {
    return input;
  }
  if (input instanceof ArrayBuffer) {
    return new Uint8Array(input);
  }
  throw new TypeError("wasmBytes must be a Uint8Array, Buffer, or ArrayBuffer");
}

/**
 * Extracts exactly one `telora.build.information` custom section from Wasm
 * bytes without instantiating or executing the module.
 */
export function extractTeloraSection(wasmBytes, options = {}) {
  const bytes = normalizeBytes(wasmBytes);
  const maxSectionBytes =
    options.maxSectionBytes ?? DEFAULT_LIMITS.maxSectionBytes;
  if (!Number.isInteger(maxSectionBytes) || maxSectionBytes < 0) {
    return {
      ok: false,
      diagnostics: [
        diagError(
          "extract",
          "invalid_limit",
          `maxSectionBytes must be a non-negative integer, got ${maxSectionBytes}`,
        ),
      ],
    };
  }

  const sha256 = crypto.createHash("sha256").update(bytes).digest("hex");

  let mod;
  try {
    mod = new WebAssembly.Module(bytes);
  } catch (err) {
    return {
      ok: false,
      sha256,
      diagnostics: [
        diagError(
          "extract",
          "invalid_wasm",
          err instanceof Error ? err.message : String(err),
        ),
      ],
    };
  }

  const sections = WebAssembly.Module.customSections(mod, TELORA_SECTION_NAME);
  if (sections.length === 0) {
    return {
      ok: false,
      sha256,
      diagnostics: [
        diagError(
          "extract",
          "missing_custom_section",
          `missing required custom section '${TELORA_SECTION_NAME}'`,
        ),
      ],
    };
  }
  if (sections.length > 1) {
    return {
      ok: false,
      sha256,
      diagnostics: [
        diagError(
          "extract",
          "ambiguous_custom_section",
          `expected exactly 1 '${TELORA_SECTION_NAME}' section, found ${sections.length}`,
        ),
      ],
    };
  }

  const sectionBytes = new Uint8Array(sections[0]);
  if (sectionBytes.byteLength > maxSectionBytes) {
    return {
      ok: false,
      sha256,
      diagnostics: [
        diagError(
          "extract",
          "resource_limit_exceeded",
          `custom section size ${sectionBytes.byteLength} exceeds limit of ${maxSectionBytes} bytes`,
        ),
      ],
    };
  }

  return { ok: true, sha256, sectionBytes };
}

async function resolveDefaultBridgePath() {
  const here = path.dirname(fileURLToPath(import.meta.url));
  const repoRoot = path.resolve(here, "..");
  const candidates = [
    path.join(repoRoot, "_build/js/debug/build/host/bridge/bridge.js"),
    path.join(repoRoot, "_build/js/release/build/host/bridge/bridge.js"),
  ];
  for (const candidate of candidates) {
    try {
      await fs.access(candidate);
      return candidate;
    } catch {
      // try next candidate
    }
  }
  throw new Error(
    `MoonBit JS bridge not found; run 'moon build --target js' first (checked: ${candidates.join(", ")})`,
  );
}

const bridgeCache = new Map();

async function loadBridge(bridgePath) {
  const resolved = bridgePath
    ? path.resolve(bridgePath)
    : await resolveDefaultBridgePath();
  if (!bridgeCache.has(resolved)) {
    const modPromise = import(pathToFileURL(resolved).href);
    bridgeCache.set(resolved, modPromise);
  }
  return bridgeCache.get(resolved);
}

async function withTeloraSection(wasmBytes, options, runBridge) {
  const limits = {
    maxSectionBytes:
      options.limits?.maxSectionBytes ?? DEFAULT_LIMITS.maxSectionBytes,
    maxRecords: options.limits?.maxRecords ?? DEFAULT_LIMITS.maxRecords,
    maxExpressionDepth:
      options.limits?.maxExpressionDepth ?? DEFAULT_LIMITS.maxExpressionDepth,
  };

  const extracted = extractTeloraSection(wasmBytes, {
    maxSectionBytes: limits.maxSectionBytes,
  });
  if (!extracted.ok) {
    return extracted;
  }

  let sectionJson;
  try {
    sectionJson = new TextDecoder("utf-8", { fatal: true }).decode(
      extracted.sectionBytes,
    );
  } catch (err) {
    return {
      ok: false,
      sha256: extracted.sha256,
      diagnostics: [
        diagError(
          "utf8",
          "invalid_utf8",
          err instanceof Error ? err.message : String(err),
        ),
      ],
    };
  }

  const bridge = await loadBridge(options.bridgePath);
  const rawResult = runBridge(bridge, [
    sectionJson,
    extracted.sha256,
    limits.maxSectionBytes,
    limits.maxRecords,
    limits.maxExpressionDepth,
  ]);
  return {
    sha256: extracted.sha256,
    ...JSON.parse(rawResult),
  };
}

/**
 * Extracts `telora.build.information` from Wasm bytes and adapts it to a
 * validated Model IR snapshot via the pure MoonBit core.
 */
export async function adaptTeloraWasm(wasmBytes, options = {}) {
  return withTeloraSection(wasmBytes, options, (bridge, args) =>
    bridge.adapt_telora_to_json(...args),
  );
}

export async function lintTeloraWasm(wasmBytes, contract, options = {}) {
  return withTeloraSection(wasmBytes, options, (bridge, args) =>
    bridge.lint_telora_to_json(...args, contract),
  );
}

/** Queries the semantic index for the artifact's overview, entity, or relation. */
export async function inspectTeloraWasm(wasmBytes, { kind, id = "" }, options = {}) {
  return withTeloraSection(wasmBytes, options, (bridge, args) =>
    bridge.inspect_telora_to_json(...args, kind, id),
  );
}

/**
 * Reads a `.wasm` file from disk and adapts its `telora.build.information` section.
 */
export async function adaptTeloraWasmFile(wasmPath, options = {}) {
  const bytes = await fs.readFile(wasmPath);
  return adaptTeloraWasm(bytes, options);
}
