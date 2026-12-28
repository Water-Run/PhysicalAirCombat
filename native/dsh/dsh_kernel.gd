# SPDX-License-Identifier: GPL-3.0-or-later
extends Node
## Cordis-inspired plugin microkernel for DeepSeek Harness (DSH) inside Godot.
## Every subsystem (config, session log, LLM adapter, tool registry, approval gate,
## ReAct loop, simulator bridge) mounts inside a reversible scope with typed events
## and middleware hooks, mirroring @deepseek-ai/cordis + @deepseek-ai/dsh.

signal kernel_event(event_name: String, payload: Dictionary)

const CONFIG = preload("res://dsh/dsh_config.gd")
const KERNEL_NAME := "dsh-godot-cordis"
const KERNEL_VERSION := "0.2.1-pac"

class PluginScope extends RefCounted:
	var id: String
	var plugin: Object
	var services: Array[String] = []
	var listeners: Array[Dictionary] = []
	var hooks: Array[Dictionary] = []
	var tools: Array[String] = []
	var disposers: Array[Callable] = []
	var active: bool = true

	func _init(plugin_id: String, plugin_obj: Object) -> void:
		id = plugin_id
		plugin = plugin_obj

var _scopes: Dictionary = {}        # plugin_id -> PluginScope
var _services: Dictionary = {}      # service_name -> {instance, owner}
var _listeners: Dictionary = {}     # event_name -> Array[{scope_id, fn}]
var _hooks: Dictionary = {}         # phase -> Array[{scope_id, priority, fn}]
var _tools: Dictionary = {}         # tool_name -> {schema, handler, requires_approval, category, owner}
var _config: Dictionary = {}

func get_config() -> Dictionary:
	return _config.duplicate(true)

func patch_config(patch: Dictionary) -> void:
	_config.merge(patch, true)
	emit_event("config/patched", {"config": CONFIG.public_config(_config)})

func mount(plugin_id: String, plugin_obj: Object, options: Dictionary = {}) -> PluginScope:
	if _scopes.has(plugin_id):
		dispose(plugin_id)
	var scope := PluginScope.new(plugin_id, plugin_obj)
	_scopes[plugin_id] = scope
	if plugin_obj is Node and plugin_obj.get_parent() == null:
		add_child(plugin_obj)
		scope.disposers.append(func():
			if is_instance_valid(plugin_obj):
				if plugin_obj.get_parent() != null:
					plugin_obj.get_parent().remove_child(plugin_obj)
				plugin_obj.queue_free())
	if plugin_obj.has_method("dsh_apply"):
		plugin_obj.call("dsh_apply", self, scope, options)
	emit_event("kernel/mounted", {"plugin": plugin_id, "plugins": plugin_ids()})
	return scope

func dispose(plugin_id: String) -> bool:
	if not _scopes.has(plugin_id):
		return false
	var scope: PluginScope = _scopes[plugin_id]
	scope.active = false
	for i in range(scope.disposers.size() - 1, -1, -1):
		var fn: Callable = scope.disposers[i]
		if fn.is_valid():
			fn.call()
	for svc in scope.services:
		if _services.has(svc) and str(_services[svc].owner) == plugin_id:
			_services.erase(svc)
	for entry in scope.listeners:
		var ev: String = str(entry.event)
		if _listeners.has(ev):
			var kept: Array = []
			for item in _listeners[ev]:
				if str(item.scope_id) != plugin_id:
					kept.append(item)
			_listeners[ev] = kept
	for entry in scope.hooks:
		var phase: String = str(entry.phase)
		if _hooks.has(phase):
			var kept_h: Array = []
			for item in _hooks[phase]:
				if str(item.scope_id) != plugin_id:
					kept_h.append(item)
			_hooks[phase] = kept_h
	for tool_name in scope.tools:
		if _tools.has(tool_name) and str(_tools[tool_name].owner) == plugin_id:
			_tools.erase(tool_name)
	_scopes.erase(plugin_id)
	emit_event("kernel/disposed", {"plugin": plugin_id, "plugins": plugin_ids()})
	return true

func dispose_all() -> void:
	var ids := _scopes.keys()
	ids.reverse()
	for id in ids:
		dispose(str(id))

func provide(scope: PluginScope, service_name: String, instance: Variant) -> void:
	_services[service_name] = {"instance": instance, "owner": scope.id}
	if not scope.services.has(service_name):
		scope.services.append(service_name)

func inject(service_name: String) -> Variant:
	if not _services.has(service_name):
		return null
	return _services[service_name].instance

func on_event(scope: PluginScope, event_name: String, fn: Callable) -> void:
	if not _listeners.has(event_name):
		_listeners[event_name] = []
	_listeners[event_name].append({"scope_id": scope.id, "fn": fn})
	scope.listeners.append({"event": event_name})

func emit_event(event_name: String, payload: Dictionary = {}) -> void:
	if _listeners.has(event_name):
		var copy: Array = _listeners[event_name].duplicate()
		for item in copy:
			var fn: Callable = item.fn
			if fn.is_valid():
				fn.call(payload)
	kernel_event.emit(event_name, payload)

func add_hook(scope: PluginScope, phase: String, fn: Callable, priority: int = 100) -> void:
	if not _hooks.has(phase):
		_hooks[phase] = []
	_hooks[phase].append({"scope_id": scope.id, "priority": priority, "fn": fn})
	_hooks[phase].sort_custom(func(a, b): return int(a.priority) < int(b.priority))
	scope.hooks.append({"phase": phase})

func run_hooks(phase: String, context: Dictionary) -> Dictionary:
	if not _hooks.has(phase):
		return context
	var current := context
	var copy: Array = _hooks[phase].duplicate()
	for item in copy:
		var fn: Callable = item.fn
		if fn.is_valid():
			var out = fn.call(current)
			if out is Dictionary:
				current = out
	return current

func register_tool(scope: PluginScope, tool_def: Dictionary) -> void:
	var tool_name := str(tool_def.get("name", "")).strip_edges()
	if tool_name.is_empty():
		return
	var entry := {
		"name": tool_name,
		"description": str(tool_def.get("description", "")),
		"parameters": tool_def.get("parameters", {"type": "object", "properties": {}}),
		"handler": tool_def.get("handler", Callable()),
		"async": bool(tool_def.get("async", false)),
		"requires_approval": bool(tool_def.get("requires_approval", false)),
		"category": str(tool_def.get("category", "general")),
		"owner": scope.id
	}
	_tools[tool_name] = entry
	if not scope.tools.has(tool_name):
		scope.tools.append(tool_name)

func has_tool(tool_name: String) -> bool:
	return _tools.has(tool_name)

func get_tool(tool_name: String) -> Dictionary:
	return _tools.get(tool_name, {})

func tool_names() -> Array[String]:
	var out: Array[String] = []
	for k in _tools.keys():
		out.append(str(k))
	out.sort()
	return out

func tool_schemas() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for name_ in tool_names():
		var t: Dictionary = _tools[name_]
		out.append({
			"name": t.name,
			"description": t.description,
			"parameters": t.parameters
		})
	return out

func plugin_ids() -> Array[String]:
	var out: Array[String] = []
	for k in _scopes.keys():
		out.append(str(k))
	out.sort()
	return out

func summary() -> Dictionary:
	return {
		"kernel": KERNEL_NAME,
		"version": KERNEL_VERSION,
		"plugins": plugin_ids(),
		"services": _services.keys(),
		"tool_count": _tools.size()
	}

func _exit_tree() -> void:
	dispose_all()
