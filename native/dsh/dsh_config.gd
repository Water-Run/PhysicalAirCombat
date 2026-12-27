# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Configuration store for LLM services and the DeepSeek Harness (DSH) kernel.
## Credentials are persisted exclusively in user://llm.cfg (never in display.ini,
## flight dumps, telemetry snapshots, or Git repositories).

const CONFIG_PATH := "user://llm.cfg"
const QA_CONFIG_PATH := "user://qa-llm.cfg"

const PROVIDERS := [
	{
		"id": "deepseek",
		"label": "DeepSeek",
		"protocol": "openai",
		"base_url": "https://api.deepseek.com/v1",
		"model": "deepseek-flash",
		"models": ["deepseek-flash", "deepseek-v4-pro"],
		"vision": true,
		"requires_key": true,
		"hint": "DeepSeek Flash 支持图像。Pro 使用文本输入。"
	},
	{
		"id": "openai",
		"label": "OpenAI",
		"protocol": "openai",
		"base_url": "https://api.openai.com/v1",
		"model": "gpt-6.3-astra",
		"models": ["gpt-6.3-astra", "gpt-6.2-sol", "gpt-6.1-terra"],
		"vision": true,
		"requires_key": true,
		"hint": "使用 OpenAI Chat Completions 接口。"
	},
	{
		"id": "dashscope",
		"label": "通义千问",
		"protocol": "openai",
		"base_url": "https://dashscope.aliyuncs.com/compatible-mode/v1",
		"model": "qwen3.8-flash",
		"models": ["qwen3.8-flash", "qwen3.7-plus", "qwen4-max"],
		"vision": true,
		"requires_key": true,
		"hint": "通义千问兼容接口，支持文本和图像。"
	},
	{
		"id": "siliconflow",
		"label": "硅基流动",
		"protocol": "openai",
		"base_url": "https://api.siliconflow.cn/v1",
		"model": "deepseek-ai/DeepSeek-V4.1-Flash",
		"models": ["deepseek-ai/DeepSeek-V4.1-Flash", "deepseek-ai/DeepSeek-V4-Pro"],
		"vision": false,
		"requires_key": true,
		"hint": "硅基流动聚合服务。多模态能力以所选模型为准。"
	},
	{
		"id": "anthropic",
		"label": "Anthropic",
		"protocol": "anthropic",
		"base_url": "https://api.anthropic.com/v1",
		"model": "claude-sonnet-5-6",
		"models": ["claude-sonnet-5-6", "claude-opus-5-6", "claude-haiku-5-5"],
		"vision": true,
		"requires_key": true,
		"hint": "Claude Messages 接口，支持图像和工具调用。"
	},
	{
		"id": "gemini",
		"label": "Google Gemini",
		"protocol": "gemini",
		"base_url": "https://generativelanguage.googleapis.com/v1beta",
		"model": "gemini-4-neon",
		"models": ["gemini-4-neon", "gemini-4-carbon"],
		"vision": true,
		"requires_key": true,
		"hint": "Gemini 原生接口，支持图像和函数调用。"
	},
	{
		"id": "openrouter",
		"label": "OpenRouter",
		"protocol": "openai",
		"base_url": "https://openrouter.ai/api/v1",
		"model": "~deepseek/deepseek-flash-latest",
		"models": ["~deepseek/deepseek-flash-latest", "deepseek/deepseek-v4.1-flash-1214"],
		"vision": true,
		"requires_key": true,
		"hint": "OpenRouter 路由。可手填模型标识。"
	},
	{
		"id": "ollama",
		"label": "本地 Ollama",
		"protocol": "openai",
		"base_url": "http://127.0.0.1:11434/v1",
		"model": "qwen3.8-flash-next",
		"models": ["qwen3.8-flash-next", "qwen3-vl:8b"],
		"vision": true,
		"requires_key": false,
		"hint": "本地推理，需先在本机安装对应模型。"
	},
	{
		"id": "custom",
		"label": "自定义兼容",
		"protocol": "openai",
		"base_url": "http://127.0.0.1:8000/v1",
		"model": "",
		"models": [],
		"vision": false,
		"requires_key": false,
		"hint": "自定义 OpenAI、Anthropic 或 Gemini 兼容地址。"
	}
]

const PROTOCOLS := ["openai", "anthropic", "gemini"]
const PROTOCOL_LABELS := ["OpenAI 兼容", "Anthropic Messages", "Google Gemini"]
const KERNEL_MODES := ["builtin", "external"]
const KERNEL_LABELS := ["内置 DSH 微内核（独立运行）", "外部 @deepseek-ai/dsh 桥接"]

static func defaults() -> Dictionary:
	return {
		"provider": "deepseek",
		"protocol": "openai",
		"base_url": "https://api.deepseek.com/v1",
		"api_key": "",
		"model": "deepseek-flash",
		"supports_vision": true,
		"kernel_mode": "builtin",
		"bridge_url": "http://127.0.0.1:8789",
		"temperature": 0.3,
		"max_tokens": 2048,
		"max_steps": 8,
		"timeout_sec": 90,
		"confirm_dangerous": true,
		"auto_screenshot": false,
		"max_context_images": 4,
		"system_prompt": ""
	}

static func provider_info(provider_id: String) -> Dictionary:
	for p in PROVIDERS:
		if str(p.id) == provider_id:
			return p
	return PROVIDERS[PROVIDERS.size() - 1]

static func provider_index(provider_id: String) -> int:
	for i in PROVIDERS.size():
		if str(PROVIDERS[i].id) == provider_id:
			return i
	return PROVIDERS.size() - 1

static func apply_provider_preset(cfg: Dictionary, provider_id: String) -> Dictionary:
	var out: Dictionary = cfg.duplicate(true)
	var p: Dictionary = provider_info(provider_id)
	# Never forward another provider's key to a newly selected host.
	if str(cfg.get("base_url", "")) != str(p.base_url):
		out["api_key"] = ""
	out["provider"] = str(p.id)
	out["protocol"] = str(p.protocol)
	out["base_url"] = str(p.base_url)
	out["model"] = str(p.model)
	out["supports_vision"] = bool(p.vision)
	return out

static func storage_path(qa_mode: bool = false) -> String:
	return QA_CONFIG_PATH if qa_mode else CONFIG_PATH

static func load_config(qa_mode: bool = false) -> Dictionary:
	var cfg := defaults()
	var store := ConfigFile.new()
	var path := storage_path(qa_mode)
	if store.load(path) == OK:
		for key in cfg.keys():
			var fallback = cfg[key]
			var loaded = store.get_value("llm", key, fallback)
			if typeof(loaded) == typeof(fallback):
				cfg[key] = loaded
			elif fallback is float and loaded is int:
				cfg[key] = float(loaded)
			elif fallback is int and loaded is float:
				cfg[key] = int(loaded)
	return sanitize(cfg)

static func save_config(cfg: Dictionary, qa_mode: bool = false) -> int:
	var clean := sanitize(cfg)
	var store := ConfigFile.new()
	for key in clean.keys():
		store.set_value("llm", key, clean[key])
	return store.save(storage_path(qa_mode))

static func sanitize(cfg: Dictionary) -> Dictionary:
	var out := defaults()
	for key in out.keys():
		if cfg.has(key):
			var def_val = out[key]
			var val = cfg[key]
			if typeof(val) == typeof(def_val):
				out[key] = val
			elif def_val is float and (val is int or val is float):
				out[key] = float(val)
			elif def_val is int and (val is int or val is float):
				out[key] = int(round(float(val)))
			elif def_val is bool:
				out[key] = bool(val)
			elif def_val is String:
				out[key] = str(val)
	if not str(out.protocol) in PROTOCOLS:
		out.protocol = "openai"
	if not str(out.kernel_mode) in KERNEL_MODES:
		out.kernel_mode = "builtin"
	out.base_url = str(out.base_url).strip_edges().trim_suffix("/")
	out.bridge_url = str(out.bridge_url).strip_edges().trim_suffix("/")
	out.model = str(out.model).strip_edges()
	out.api_key = str(out.api_key).strip_edges()
	out.temperature = clampf(float(out.temperature), 0.0, 1.5)
	out.max_tokens = clampi(int(out.max_tokens), 128, 16384)
	out.max_steps = clampi(int(out.max_steps), 1, 16)
	out.timeout_sec = clampi(int(out.timeout_sec), 10, 300)
	out.max_context_images = clampi(int(out.max_context_images), 1, 8)
	return out

static func masked_key(key: String) -> String:
	var k := key.strip_edges()
	if k.is_empty():
		return "未填写"
	if k.length() <= 8:
		return "••••••"
	return "••••••••"

static func redact(text: String, cfg: Dictionary) -> String:
	var key := str(cfg.get("api_key", "")).strip_edges()
	if key.length() >= 6:
		return text.replace(key, "[REDACTED]")
	return text

static func is_ready(cfg: Dictionary) -> Dictionary:
	var clean := sanitize(cfg)
	if str(clean.base_url).is_empty():
		return {"ok": false, "reason": "请先在「设置 → LLM 与智能体」填写服务地址 (Base URL)"}
	if str(clean.model).is_empty():
		return {"ok": false, "reason": "请先在「设置 → LLM 与智能体」填写模型名称"}
	var info := provider_info(str(clean.provider))
	var local_host: bool = clean.base_url.begins_with("http://127.0.0.1") or clean.base_url.begins_with("http://localhost")
	if bool(info.get("requires_key", false)) and not local_host and str(clean.api_key).is_empty():
		return {"ok": false, "reason": "请先在「设置 → LLM 与智能体」填写 API 密钥"}
	if str(clean.kernel_mode) == "external" and str(clean.bridge_url).is_empty():
		return {"ok": false, "reason": "外部 DSH 桥接地址为空"}
	return {"ok": true, "reason": ""}
