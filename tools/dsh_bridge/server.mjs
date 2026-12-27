// SPDX-License-Identifier: GPL-3.0-or-later
// Optional external DeepSeek Harness (@deepseek-ai/dsh + @deepseek-ai/cordis)
// HTTP bridge for PhysicalAirCombat. Listens on loopback (127.0.0.1) only.
//
// Usage:
//   node tools/dsh_bridge/server.mjs [--port 8789]
//
// Environment:
//   DSH_BRIDGE_PORT   Port on 127.0.0.1 (default: 8789)
//   DSH_PACKAGE_DIR   Optional path to installed @deepseek-ai/dsh package

import http from "node:http";
import fs from "node:fs";
import path from "node:path";
import { execSync } from "node:child_process";
import { pathToFileURL } from "node:url";

const portArgIdx = process.argv.indexOf("--port");
const PORT = Number(
  (portArgIdx >= 0 && process.argv[portArgIdx + 1]) ||
    process.env.DSH_BRIDGE_PORT ||
    8789,
);

function findDshPackageDir() {
  if (process.env.DSH_PACKAGE_DIR && fs.existsSync(process.env.DSH_PACKAGE_DIR)) {
    return process.env.DSH_PACKAGE_DIR;
  }
  const candidates = [];
  if (process.env.APPDATA) {
    candidates.push(path.join(process.env.APPDATA, "npm", "node_modules", "@deepseek-ai", "dsh"));
  }
  try {
    const globalRoot = execSync("npm root -g", { encoding: "utf8", stdio: ["ignore", "pipe", "ignore"] }).trim();
    if (globalRoot) candidates.push(path.join(globalRoot, "@deepseek-ai", "dsh"));
  } catch {
    // Ignore if npm is unavailable on PATH
  }
  for (const dir of candidates) {
    if (fs.existsSync(path.join(dir, "package.json"))) return dir;
  }
  return null;
}

async function bootCordisRuntime() {
  const dshDir = findDshPackageDir();
  let dshVersion = "standalone";
  let runtimeName = "cordis-fallback";
  let cordisCtx = null;

  if (dshDir) {
    try {
      const pkg = JSON.parse(fs.readFileSync(path.join(dshDir, "package.json"), "utf8"));
      dshVersion = pkg.version || "unknown";
      const cordisEntry = path.join(dshDir, "node_modules", "@deepseek-ai", "cordis", "lib", "index.js");
      if (fs.existsSync(cordisEntry)) {
        const cordisMod = await import(pathToFileURL(cordisEntry).href);
        const Context = cordisMod.Context || cordisMod.default?.Context;
        if (typeof Context === "function") {
          cordisCtx = new Context();
          runtimeName = "@deepseek-ai/cordis";
          cordisCtx.plugin({
            name: "physical-air-combat-bridge",
            apply(ctx) {
              ctx.on("pac/complete", () => {});
            },
          });
          await cordisCtx.start();
        }
      }
    } catch (err) {
      console.error("[dsh-bridge] Cordis import warning:", err?.message || err);
    }
  }
  return { dshDir, dshVersion, runtimeName, cordisCtx };
}

function endpoint(base, suffix) {
  const clean = String(base || "").trim().replace(/\/+$/, "");
  return clean.endsWith(suffix) ? clean : clean + suffix;
}

function redactKey(text, key) {
  const k = String(key || "").trim();
  return k.length >= 6 ? String(text || "").split(k).join("[REDACTED]") : String(text || "");
}

function sanitizeGeminiSchema(schema) {
  if (Array.isArray(schema)) return schema.map(sanitizeGeminiSchema);
  if (schema && typeof schema === "object") {
    const out = {};
    for (const [k, v] of Object.entries(schema)) {
      if (k === "additionalProperties" || k === "$schema") continue;
      out[k] = sanitizeGeminiSchema(v);
    }
    return out;
  }
  return schema;
}

function appendOrMergeRole(list, role, key, items) {
  if (!items.length) return;
  if (list.length > 0 && list[list.length - 1].role === role) {
    list[list.length - 1][key].push(...items);
  } else {
    list.push({ role, [key]: items });
  }
}

function buildOpenAIBody(req) {
  const outMsgs = [];
  if (req.system) outMsgs.push({ role: "system", content: req.system });
  for (const m of req.messages || []) {
    if (m.role === "user") {
      const blocks = Array.isArray(m.content) ? m.content : [];
      const hasImg = blocks.some((b) => b && b.type === "image");
      if (hasImg) {
        outMsgs.push({
          role: "user",
          content: blocks.map((b) =>
            b.type === "image"
              ? { type: "image_url", image_url: { url: `data:${b.mimeType || "image/jpeg"};base64,${b.data}` } }
              : { type: "text", text: String(b.text || "") },
          ),
        });
      } else {
        outMsgs.push({ role: "user", content: blocks.map((b) => String(b.text || "")).join("\n") });
      }
    } else if (m.role === "assistant") {
      const amsg = { role: "assistant", content: m.content || null };
      if (Array.isArray(m.tool_calls) && m.tool_calls.length > 0) {
        if (m.reasoning) amsg.reasoning_content = String(m.reasoning);
        amsg.tool_calls = m.tool_calls.map((tc, i) => ({
          id: tc.id || `call_${i}`,
          type: "function",
          function: { name: tc.name, arguments: JSON.stringify(tc.arguments || {}) },
        }));
      }
      outMsgs.push(amsg);
    } else if (m.role === "tool") {
      outMsgs.push({ role: "tool", tool_call_id: m.tool_call_id, content: String(m.content || "{}") });
    }
  }
  const body = {
    model: req.model,
    messages: outMsgs,
    max_tokens: Number(req.max_tokens || 2048),
  };
  if (!/^(o1|o3|o4)|reasoner/i.test(String(req.model || ""))) {
    body.temperature = Number(req.temperature ?? 0.3);
  }
  if (Array.isArray(req.tools) && req.tools.length > 0) {
    body.tools = req.tools.map((t) => ({
      type: "function",
      function: { name: t.name, description: t.description, parameters: t.parameters },
    }));
    body.tool_choice = "auto";
  }
  return body;
}

async function dispatchUpstream(req) {
  const protocol = String(req.protocol || "openai");
  const headers = { "Content-Type": "application/json" };
  let url = "";
  let body = {};

  if (protocol === "anthropic") {
    url = endpoint(req.base_url, "/messages");
    headers["anthropic-version"] = "2023-06-01";
    if (req.api_key) headers["x-api-key"] = req.api_key;
    const msgs = [];
    for (const m of req.messages || []) {
      if (m.role === "user") {
        appendOrMergeRole(msgs, "user", "content", (m.content || []).map((b) =>
          b.type === "image"
            ? { type: "image", source: { type: "base64", media_type: b.mimeType || "image/jpeg", data: b.data } }
            : { type: "text", text: String(b.text || "") },
        ));
      } else if (m.role === "assistant") {
        const c = [];
        if (m.content) c.push({ type: "text", text: String(m.content) });
        for (const tc of m.tool_calls || []) {
          c.push({ type: "tool_use", id: tc.id, name: tc.name, input: tc.arguments || {} });
        }
        appendOrMergeRole(msgs, "assistant", "content", c.length ? c : [{ type: "text", text: " " }]);
      } else if (m.role === "tool") {
        appendOrMergeRole(msgs, "user", "content", [{ type: "tool_result", tool_use_id: m.tool_call_id, content: String(m.content || "{}") }]);
      }
    }
    body = {
      model: req.model,
      max_tokens: Number(req.max_tokens || 2048),
      temperature: Number(req.temperature ?? 0.3),
      system: req.system || undefined,
      messages: msgs,
      tools: (req.tools || []).map((t) => ({ name: t.name, description: t.description, input_schema: t.parameters })),
    };
  } else if (protocol === "gemini") {
    const mid = String(req.model || "").replace(/^models\//, "");
    url = `${String(req.base_url || "").replace(/\/+$/, "")}/models/${mid}:generateContent` +
      (req.api_key ? `?key=${encodeURIComponent(req.api_key)}` : "");
    const contents = [];
    for (const m of req.messages || []) {
      if (m.role === "user") {
        appendOrMergeRole(contents, "user", "parts", (m.content || []).map((b) =>
          b.type === "image" ? { inlineData: { mimeType: b.mimeType || "image/jpeg", data: b.data } } : { text: String(b.text || "") },
        ));
      } else if (m.role === "assistant") {
        const parts = [];
        if (m.content) parts.push({ text: String(m.content) });
        for (const tc of m.tool_calls || []) parts.push({ functionCall: { name: tc.name, args: tc.arguments || {} } });
        appendOrMergeRole(contents, "model", "parts", parts);
      } else if (m.role === "tool") {
        let parsed = {};
        try { parsed = JSON.parse(m.content || "{}"); } catch { parsed = { raw: m.content }; }
        appendOrMergeRole(contents, "user", "parts", [{ functionResponse: { name: m.name || "tool", response: parsed } }]);
      }
    }
    body = {
      systemInstruction: req.system ? { parts: [{ text: req.system }] } : undefined,
      contents,
      generationConfig: { temperature: Number(req.temperature ?? 0.3), maxOutputTokens: Number(req.max_tokens || 2048) },
      tools: req.tools?.length ? [{ functionDeclarations: req.tools.map((t) => ({ name: t.name, description: t.description, parameters: sanitizeGeminiSchema(t.parameters) })) }] : undefined,
    };
  } else {
    url = endpoint(req.base_url, "/chat/completions");
    if (req.api_key) headers.Authorization = `Bearer ${req.api_key}`;
    body = buildOpenAIBody(req);
  }

  const res = await fetch(url, { method: "POST", headers, body: JSON.stringify(body) });
  const raw = await res.text();
  let data = null;
  try { data = JSON.parse(raw); } catch { /* handled below */ }
  if (!res.ok) {
    return { ok: false, error: redactKey(`Upstream HTTP ${res.status}: ${data?.error?.message || raw.slice(0, 220)}`, req.api_key) };
  }
  if (!data) return { ok: false, error: "Upstream returned non-JSON payload" };

  if (protocol === "anthropic") {
    const blocks = data.content || [];
    return {
      ok: true,
      text: blocks.filter((b) => b.type === "text").map((b) => b.text).join("\n"),
      reasoning: blocks.filter((b) => b.type === "thinking").map((b) => b.thinking).join("\n"),
      tool_calls: blocks.filter((b) => b.type === "tool_use").map((b) => ({ id: b.id, name: b.name, arguments: b.input || {} })),
      usage: data.usage || {},
      stop_reason: data.stop_reason || "end_turn",
    };
  }
  if (protocol === "gemini") {
    const parts = data.candidates?.[0]?.content?.parts || [];
    return {
      ok: true,
      text: parts.filter((p) => p.text && !p.thought).map((p) => p.text).join("\n"),
      reasoning: parts.filter((p) => p.text && p.thought).map((p) => p.text).join("\n"),
      tool_calls: parts.filter((p) => p.functionCall).map((p, i) => ({
        id: `gemini_${Date.now()}_${i}`,
        name: p.functionCall.name,
        arguments: p.functionCall.args || {},
      })),
      usage: data.usageMetadata || {},
      stop_reason: data.candidates?.[0]?.finishReason || "STOP",
    };
  }
  const msg = data.choices?.[0]?.message || {};
  const tcalls = (msg.tool_calls || []).map((tc, i) => {
    let args = {};
    try { args = typeof tc.function?.arguments === "string" ? JSON.parse(tc.function.arguments || "{}") : tc.function?.arguments || {}; }
    catch { args = { _raw: tc.function?.arguments }; }
    return { id: tc.id || `call_${i}`, name: tc.function?.name || "", arguments: args };
  });
  return {
    ok: true,
    text: typeof msg.content === "string" ? msg.content : "",
    reasoning: msg.reasoning_content || msg.reasoning || "",
    tool_calls: tcalls,
    usage: data.usage || {},
    stop_reason: data.choices?.[0]?.finish_reason || "stop",
  };
}

const runtime = await bootCordisRuntime();
const server = http.createServer(async (req, res) => {
  res.setHeader("Content-Type", "application/json; charset=utf-8");
  if (req.method === "GET" && req.url === "/health") {
    res.end(JSON.stringify({
      ok: true,
      service: "physical-air-combat-dsh-bridge",
      runtime: runtime.runtimeName,
      dshVersion: runtime.dshVersion,
      dshFound: Boolean(runtime.dshDir),
    }));
    return;
  }
  if (req.method === "POST" && req.url === "/v1/dsh/complete") {
    const chunks = [];
    let total = 0;
    for await (const chunk of req) {
      total += chunk.length;
      if (total > 24 * 1024 * 1024) {
        res.statusCode = 413;
        res.end(JSON.stringify({ ok: false, error: "Payload too large" }));
        return;
      }
      chunks.push(chunk);
    }
    try {
      const payload = JSON.parse(Buffer.concat(chunks).toString("utf8"));
      if (runtime.cordisCtx) runtime.cordisCtx.emit("pac/complete", { model: payload.model });
      const out = await dispatchUpstream(payload);
      res.end(JSON.stringify(out));
    } catch (err) {
      res.statusCode = 500;
      res.end(JSON.stringify({ ok: false, error: err?.message || "Bridge error" }));
    }
    return;
  }
  res.statusCode = 404;
  res.end(JSON.stringify({ ok: false, error: "Not found" }));
});

server.listen(PORT, "127.0.0.1", () => {
  console.log(`[dsh-bridge] listening on http://127.0.0.1:${PORT} (${runtime.runtimeName} / dsh ${runtime.dshVersion})`);
});
