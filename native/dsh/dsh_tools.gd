# SPDX-License-Identifier: GPL-3.0-or-later
extends Node
## PhysicalAirCombat domain tool & context plugin for the DeepSeek Harness (DSH)
## kernel. Registers simulator tools spanning telemetry, inspection, manuals,
## multimodal screenshot capture, settings, flight planning, cockpit/system
## commands, flight controls, camera views, AI orders, and fault injection.

const SCENE_CONTEXT = preload("res://dsh/scene_context.gd")
const COMMANDS = preload("res://console/commands.gd")
const CONTROL_GUIDE = preload("res://control_guide.gd")
const ENGINE_STATUS = preload("res://status_widget.gd")
const HOME = preload("res://home.gd")
const VIEW = preload("res://inspection.gd")
const LABELS = preload("res://designations.gd")
const EXHIBIT = preload("res://store_manual.gd")
const CAMERA = preload("res://camera.gd")

const MODE_NAMES := ["STARTUP", "MENU", "OPENING", "LOCAL", "REMOTE", "PAUSE", "REPLAY", "TOUR"]
const INTENT_NAMES := ["automatic", "join", "follow", "patrol", "observe", "evade", "return_home", "land"]
const DANGEROUS_COMMANDS := ["eject", "jettison", "jettison_tanks"]
const PART_ALIASES := {
	"nose": 1, "机头": 1, "前机身": 1,
	"fuselage": 0, "center": 0, "中机身": 0,
	"tail": 2, "aft": 2, "后机身": 2,
	"left_wing_root": 3, "左翼根": 3, "左内翼": 3,
	"right_wing_root": 4, "右翼根": 4, "右内翼": 4,
	"left_wing": 5, "左外翼": 5, "左翼": 5,
	"right_wing": 6, "右外翼": 6, "右翼": 6,
	"engine1": 7, "左发": 7, "1号发": 7,
	"engine2": 8, "右发": 8, "2号发": 8,
	"left_tail": 9, "左平尾": 9,
	"right_tail": 10, "右平尾": 10,
	"left_fin": 11, "左垂尾": 11, "垂尾": 11,
	"right_fin": 12, "右垂尾": 12,
	"nose_gear": 13, "前起落架": 13,
	"left_gear": 14, "左主起落架": 14,
	"right_gear": 15, "右主起落架": 15
}

var app: Node
var kernel: Node
var _replay_view: WeakRef
var _replay_source: WeakRef
var _replay_id := ""
var _advancing := false

func dsh_apply(k: Node, scope, options: Dictionary = {}) -> void:
	kernel = k
	app = options.get("app", null)
	k.provide(scope, "sim_tools", self)
	k.add_hook(scope, "before_request", _inject_live_context, 20)
	k.add_hook(scope, "before_tool", _check_advance, 20)
	_register_all(k, scope)

func _check_advance(ctx: Dictionary) -> Dictionary:
	if _advancing and kernel.get_tool(ctx.name).get("category") != "query":
		ctx["blocked"] = true
		ctx["reason"] = "正在逐步推进仿真，请稍后再操作"
	return ctx

func _local_flight() -> bool:
	return app != null and app.runtime != null and (app.mode == app.State.LOCAL or (app.mode == app.State.PAUSE and app.last_mode == app.State.LOCAL))

func _register_all(k: Node, scope) -> void:
	k.register_tool(scope, {
		"name": "get_sim_context",
		"category": "query",
		"description": "获取当前模拟器状态：所处模式（主页 MENU / 飞行 LOCAL / 暂停 PAUSE / 联机 REMOTE）、当前机型、任务、机场、天气、时间、镜头及可用机队列表。",
		"parameters": {"type": "object", "properties": {}},
		"handler": Callable(self, "_tool_get_sim_context")
	})
	k.register_tool(scope, {
		"name":"get_frame_fields",
		"category":"query",
		"description":"批量查询同一物理帧。无参数列出可用字段。点号展开字段与从零开始的下标，# 按可见对象编号或机位读取，如 state.tas、state.engines.0、peers#1.position、objects#2.loadG。旧记录缺项、未知、不可见与 0 分开返回。只读，不截屏，不移动光标。",
		"parameters":{"type":"object","properties":{
			"fields":{"type":"array","items":{"type":"string"},"description":"字段名列表，留空查看字段目录"},
			"find":{"type":"string","description":"按路径片段搜索当前帧并返回读数，例如 fuel、loadG。与 fields 二选一。"},
			"offset":{"type":"integer","description":"仅用于 find，续查同一帧时填上页的 next_offset"},
			"limit":{"type":"integer","description":"每页 1 至 64 个匹配项，默认 24"},
			"tick":{"type":"integer","description":"回放当前或已记录的更早物理步，省略则用当前帧"}}},
		"handler":Callable(self,"_tool_frame_fields")
	})
	k.register_tool(scope, {
		"name": "get_flight_telemetry",
		"category": "query",
		"description": "读取当前飞行、暂停或回放光标所在帧的遥测。包括空速、高度、姿态、过载、发动机阶段和当下重启受阻原因、油箱余量、集油和供压。apparentG 为各油箱按右、上、后顺序的局部表观重力分量。内油、在架外油和本帧可见的离架副油箱分开报告。对照仅计算同一残件序号的变化。另有供电、液压、实际作动量与仪表。区分当前启动条件与此前停车原因。",
		"parameters": {
			"type": "object",
			"properties": {
				"include_peers": {"type": "boolean", "description": "是否包含附近友机/敌机位置与状态（默认 true）"},
				"compare_tick": {"type": "integer", "description": "仅回放。读取当前或更早的一个精确物理步，返回当前减去该步的读数差、期间脱落的部位和跳转链接。不改变播放光标。"}
			}
		},
		"handler": Callable(self, "_tool_get_flight_telemetry")
	})
	k.register_tool(scope, {
		"name": "get_damage_report",
		"category": "query",
		"description": "查询本机结构、载荷、设备、供油、泄漏、可见残件和近期事件。接触功包含横框剪切分项。闪燃放热、燃烧功率与机械耗散分开报告。旧记录缺项按未知处理。",
		"parameters": {
			"type": "object",
			"properties": {
				"only_damaged": {"type": "boolean", "description": "是否仅返回受损/起火/进水/脱落部件（默认 false，返回全机摘要+全部受损件）"},
				"event_limit": {"type": "integer", "description": "返回最近事件条数（默认 15，最多 40）"}
			}
		},
		"handler": Callable(self, "_tool_get_damage_report")
	})
	k.register_tool(scope, {
		"name": "get_aircraft_catalog",
		"category": "query",
		"description": "查询机队性能参数、可驾驶状态、发动机、内油、设计过载、设计寿命及各挂点允许的挂载。",
		"parameters": {
			"type": "object",
			"properties": {
				"aircraft": {"type": "string", "description": "可选机型 ID（如 F-20、MiG-29A、J-7G、F-15C、J-10A、F-CK-1A、F-5A、J-8I、B737-800）；留空返回全机队列表"}
			}
		},
		"handler": Callable(self, "_tool_get_aircraft_catalog")
	})
	k.register_tool(scope, {
		"name": "get_runways",
		"category": "query",
		"description": "查询可用机场与跑道信息（名称、ICAO 代码、跑道编号、航向、长度、标高、经纬度）。",
		"parameters": {
			"type": "object",
			"properties": {
				"query": {"type": "string", "description": "可选机场名称或 ICAO 筛选关键词（如 福州、长乐、ZSFZ、台北）"}
			}
		},
		"handler": Callable(self, "_tool_get_runways")
	})
	k.register_tool(scope, {
		"name": "get_settings",
		"category": "query",
		"description": "读取当前所有模拟器设置（画质、渲染比例、TAA、FOV、音量、主题、标签、单位、飞控辅助、过载耐受等）与飞行计划配置。",
		"parameters": {"type": "object", "properties": {}},
		"handler": Callable(self, "_tool_get_settings")
	})
	k.register_tool(scope, {
		"name": "search_manual",
		"category": "query",
		"description": "检索当前用户绑定的快捷键、操作说明、机场、跑道与挂载图鉴。按键相关问题优先采用此工具的实际绑定，未绑定时不要套用默认键。可用空格组合动作名与设备名。",
		"parameters": {
			"type": "object",
			"properties": {
				"query": {"type": "string", "description": "搜索关键词，如 起落架、雷达、桃园、05R、AIM-9M、PL-8、弹射、平飞"}
			},
			"required": ["query"]
		},
		"handler": Callable(self, "_tool_search_manual")
	})
	k.register_tool(scope, {
		"name": "capture_screenshot",
		"category": "multimodal",
		"async": true,
		"description": "实时截取当前模拟器 3D 画面（隐藏智能体面板后抓拍座舱、机外视角、暂停结构剖视、航图或主页预览）并以多模态图像形式返回给模型观察。",
		"parameters": {
			"type": "object",
			"properties": {
				"label": {"type": "string", "description": "截图用途标签，例如 cockpit、damage_cutaway、hangar_preview"}
			}
		},
		"handler": Callable(self, "_tool_capture_screenshot")
	})
	k.register_tool(scope, {
		"name":"export_flight_dump","category":"settings",
		"description":"导出本地飞行记录。不指定文件时使用当前或最近一架次。list 列出已完成的架次，recording 接受列表中的文件名。仅保存在本机。",
		"parameters":{"type":"object","properties":{
			"list":{"type":"boolean","description":"只列出可选记录"},
			"recording":{"type":"string","description":"列表中的 .acr 文件名"}
		}},
		"handler":Callable(self,"_tool_export_dump")
	})
	k.register_tool(scope, {
		"name": "update_settings",
		"category": "settings",
		"description": "修改并立即保存模拟器设置。支持：frame_limit(0不限帧或20-500 FPS), vsync(bool), quality(0-3), resolution(0.55-1.25), upscaler(0双线性/1 FSR 1.0/2 FSR 2.2，Forward+ 且渲染比例低于100%时启用), taa(bool), fov(43-90), volume/bgm/ui_gain(0-1), palette(0深色/1浅色/2系统/3日出日落), accent(0-7), units(0跟随/1公制/2英制), language(system/zh_CN/zh_TW/en/fr/de/ja/ko/ru/es), local_place_names(bool，显示地区本地语言名称), localized_names(bool，机型名跟随语言), naming(0-4), view(0-11), view_strip(int位掩码或bool切当前视角), all_vision/head_motion/axes/external_cabin/labels/edges/only_tracks/label_objects/own_marker/feedback/mirror/photo/live_weather(bool), label_distance(1-180), label_filter(0-2), label_view(0-2), backdrop(0-3), scene_location(0-6), assistLevel(0直接/3自动配平/4最小增稳/1增稳/5保护Ⅰ/6保护Ⅱ/2保护Ⅲ), pilotTolerance(0无限/0.5/0.85/1/1.5/2.5), crewInjury(0免伤/1实际伤情), flightConvenience(bool，起飞推油门自动松驻车制动), environmentRate(0-200), initialHealth(0.01-1), lifeHours(0-300000), wearMode(0-2), reliability(0-3)。",
		"parameters": {
			"type": "object",
			"properties": {
				"changes": {"type": "object", "description": "要修改的设置项键值对"}
			},
			"required": ["changes"]
		},
		"handler": Callable(self, "_tool_update_settings")
	})
	var overlays = preload("res://chart_overlays.gd")
	var layer_fields: Dictionary = {}
	for layer_key in overlays.SPEC:
		layer_fields[layer_key]={"type":"boolean","description":overlays.SPEC[layer_key]}
	k.register_tool(scope, {
		"name":"set_chart_layers","category":"settings",
		"description":"独立切换地名、站名、机场、网格与交通图层。不带参数时读取当前开关。",
		"parameters":{"type":"object","properties":layer_fields},
		"handler":Callable(self,"_tool_set_chart_layers")
	})
	k.register_tool(scope, {
		"name": "update_flight_plan",
		"category": "plan",
		"description": "修改主页飞行计划：机型 aircraft、任务 scenario(0-11或名称)、机场 runway(索引或名称/ICAO)、天气 weather("+"/".join(range(HOME.WEATHER.size()).map(func(i:int)->String:return str(i)+HOME.WEATHER[i]))+"或中文名)、当地时间 hour(0-23.99)、内油比例 fuel(0-1) 或 fuel_kg、挂载预设 loadout(0混合/1近程/2对地/3无外挂)、逐挂点 stations(6 项，F-15C 与 F-CK-1A 为 8 项整数挂载码，经国号最后两项为中线前后位)、中线副油箱 centerTank、独立翼箱 wingTanks、外油比例 externalFuel、僚机 wingman、对方长机或编队三号 opponent、拦截或编队 BVR 对方僚机 opposingWingman。",
		"parameters": {
			"type": "object",
			"properties": {
				"aircraft": {"type": "string"},
				"latitude":{"type":"number","description":"空中开局纬度，须在航图区域，所有起点与出发航迹均须位于航图内"},
				"longitude":{"type":"number","description":"空中开局经度，须在航图区域并满足出发路径余量"},
				"startHeading":{"type":"number","description":"地图起始航向 0 至 360 度"},
				"startHeight":{"type":"number","description":"地图起点高度 480 至 14600 米，航迹地形可能抬高起点"},
				"startMSL":{"type":"boolean","description":"高度基准为海拔，默认使用离地高度"},
				"heightPreset":{"type":"string","enum":["cruise","low","medium","high"],"description":"本机巡航海拔或三档离地高度"},
				"speedPreset":{"type":"string","enum":["cruise","low","medium","high"],"description":"本机巡航参考真空速或三档真空速"},
				"startSpeed":{"type":"number","description":"地图开局真空速 105 至 405 米每秒，受机型限制"},
				"startPreset":{"type":"string","enum":HOME.START_PROFILE.LABELS.keys(),
					"description":"空中开局任务均可用 map 选点。自由飞行用 low / medium / high，进近用 short_final / long_final，编队用 close / wide / stepped，双机用 pair_low / pair_high / pair_wide，standard 恢复默认。"},
				"scenario": {"description": "任务编号 0-11 或名称（自由飞行/冷舱启动/跑道起飞/进近着陆/编队飞行/空中拦截/对地训练/受损返航/双机对抗/超视距 BVR/编队 BVR/近距 ACM）"},
				"runway": {"description": "机场索引、ICAO 或中文名称"},
				"weather": {"description": "天气编号 0-%d 或名称（%s）"%[HOME.WEATHER.size()-1,"/".join(HOME.WEATHER)]},
				"hour": {"type": "number", "description": "当地时间小时数 0.0 - 23.99"},
				"fuel": {"type": "number", "description": "内油比例 0.0 - 1.0"},
				"fuel_kg": {"type": "number", "description": "按公斤指定内油量"},
				"loadout": {"type": "integer", "description": "挂载预设 0-3"},
				"opponentLoadout": {"type": "integer", "minimum": 0, "maximum": 3, "description": "对方独立挂载预设"},
				"centerTank": {"type":"integer", "description":"独立中线油箱编码，0 为空挂"},
				"wingTanks": {"type":"array", "items":{"type":"integer"}, "description":"独立翼下油箱左、右两项。与普通挂位共用的油箱应填在 stations"},
				"externalFuel": {"type":"number", "description":"所有已选副油箱统一初始充填比例 0 至 1"},
				"stations": {"type": "array", "items": {"type": "integer"}, "description": "逐挂点编码，先通过 get_aircraft_catalog 查询当前机型允许的挂点和选项"},
				"wingman": {"type": "string"},
				"opponent": {"type": "string"},
				"opposingWingman": {"type": "string"}
			}
		},
		"handler": Callable(self, "_tool_update_flight_plan")
	})
	k.register_tool(scope, {
		"name": "start_or_restart_sortie",
		"category": "flight",
		"description": "从主页按当前飞行计划起飞/进入飞行，或在飞行暂停中重新开始本架次或返回主页。",
		"parameters": {
			"type": "object",
			"properties": {
				"action": {"type": "string", "enum": ["start", "restart", "return_home"], "description": "start=开始飞行, restart=重新开始当前架次, return_home=返回主菜单"}
			},
			"required": ["action"]
		},
		"requires_approval": false,
		"handler": Callable(self, "_tool_start_or_restart")
	})
	k.register_tool(scope, {
		"name": "aircraft_command",
		"category": "aircraft",
		"description": "直接操作本机座舱开关、动力、航电、导航、武器与灭火系统（暂停时即时写入仿真核心并刷新状态）。支持批量 commands 列表，每项含 key 与可选 value：power/start/engine1/engine2/parking/canopy/gear/airbrake/vent/nav_lights/landing_lights/taxi_lights/panel_lights/window_heat/assist/radar/irst/arm/lock/level (0或1)；wipers(0停止/1慢/2快)；flaps(0/0.5/1)；trim/roll_trim/yaw_trim(-1..1)；mode(1导航/2搜索/3垂扫/4轴向/5头瞄/6导引/7对地)；next_weapon/next_type/default_weapon/next_track/flare/chaff/home/waypoint/silence/center (1)；extinguish(1左发/2右发)；jettison(1抛弃全部外挂)、jettison_tanks(1仅抛副油箱)；eject(1弹射，高危需确认)。",
		"parameters": {
			"type": "object",
			"properties": {
				"commands": {
					"type": "array",
					"items": {
						"type": "object",
						"properties": {
							"key": {"type": "string", "enum": COMMANDS.SWITCHES.keys()},
							"value": {"type": "number"}
						},
						"required": ["key"]
					},
					"description": "要执行的座舱/系统指令序列"
				}
			},
			"required": ["commands"]
		},
		"handler": Callable(self, "_tool_aircraft_command")
	})
	k.register_tool(scope, {
		"name": "set_flight_controls",
		"category": "aircraft",
		"description": "设定本机连续飞行控制量（油门 throttle 0-1、滚转 roll -1..1、俯仰 pitch -1..1、方向舵 yaw -1..1、轮刹 brake 0-1、平飞自动驾驶 level_autopilot bool），并可选在本地暂停状态下安全推进一小段物理仿真时间 advance_seconds(0-5秒) 以验证操纵效果。",
		"parameters": {
			"type": "object",
			"properties": {
				"throttle": {"type": "number", "description": "油门 0.0(慢车) ~ 0.84(军推) ~ 1.0(全加力)"},
				"pitch": {"type": "number", "description": "俯仰杆量 -1.0 ~ 1.0"},
				"roll": {"type": "number", "description": "横滚杆量 -1.0 ~ 1.0"},
				"yaw": {"type": "number", "description": "方向舵 -1.0 ~ 1.0"},
				"brake": {"type": "number", "description": "轮刹 0.0 ~ 1.0"},
				"level_autopilot": {"type": "boolean", "description": "是否启用/关闭平飞自动驾驶"},
				"advance_seconds": {"type": "number", "description": "可选：在本地飞行中推进 0.0~5.0 秒仿真物理以使动作生效"}
			}
		},
		"handler": Callable(self, "_tool_set_flight_controls")
	})
	k.register_tool(scope, {
		"name": "set_camera_view",
		"category": "camera",
		"description": "切换飞行视角镜头（0座舱/1尾随/2环视/3飞越/4仪表/5电影/6翼尖/7长焦/8伴飞/9俯瞰/10塔台/11机腹）、暂停页签（navmap/structure/weather/combat/simulation）、或在部件页签高亮检查指定部位，也可切换恢复继续飞行/暂停。",
		"parameters": {
			"type": "object",
			"properties": {
				"camera": {"type": "integer", "description": "镜头编号 0-11"},
				"seat": {"type": "integer", "description": "机内观察席，1 为驾驶员，2 为副驾驶，其余按机组顺序。仅切换观察眼位。"},
				"mirrors_folded": {"type": "boolean", "description": "折叠或展开现有后视镜支架"},
				"pause_tab": {"type": "string", "enum": ["navmap", "structure", "systems", "weather", "combat", "simulation"]},
				"inspect_part": {"description": "在暂停部件页签选中检查的部件索引或名称（-1=整机）"},
				"resume_flight": {"type": "boolean", "description": "设为 true 将关闭暂停并继续飞行"}
			}
		},
		"handler": Callable(self, "_tool_set_camera_view")
	})
	k.register_tool(scope, {
		"name": "assign_ai_order",
		"category": "aircraft",
		"description": "向编队中的 AI 僚机或计算机驾驶机位下达战术意图指令（仅对 AI 机位 slot>=1 生效）。",
		"parameters": {
			"type": "object",
			"properties": {
				"slot": {"type": "integer", "description": "目标 AI 机位号（>=1，可通过 get_flight_telemetry 查看 peers）"},
				"intent": {"type": "string", "enum": ["automatic", "join", "follow", "patrol", "observe", "evade", "return_home", "land"]},
				"duration": {"type": "number", "description": "指令持续秒数（默认 30，范围 1-120）"}
			},
			"required": ["slot", "intent"]
		},
		"handler": Callable(self, "_tool_assign_ai_order")
	})
	k.register_tool(scope, {
		"name": "inject_fault",
		"category": "aircraft",
		"description": "特情训练：向本机指定结构或发动机部位注入真实物理损伤或火情（高危操作，受确认策略保护）。",
		"parameters": {
			"type": "object",
			"properties": {
				"part": {"description": "部位名称（如 engine1/engine2/left_wing/right_wing/left_fin/nose_gear）或整数编号 0-29"},
				"severity": {"type": "number", "description": "严重度 0.1 ~ 2.0（默认 0.65）"},
				"fire": {"type": "boolean", "description": "是否引发火情（默认 false）"}
			},
			"required": ["part"]
		},
		"requires_approval": true,
		"handler": Callable(self, "_tool_inject_fault")
	})

	k.register_tool(scope, {
		"name":"get_simulation_rate","category":"query","description":"查询本地仿真倍率与物理步频",
		"parameters":{"type":"object","properties":{}},"handler":Callable(self,"_rate")
	})
	k.register_tool(scope, {
		"name":"set_simulation_rate","category":"aircraft","description":"设置本地架次的仿真倍率，视角不变",
		"parameters":{"type":"object","properties":{"rate":{"type":"number","enum":[.03125,.0625,.125,.25,.5,1.,2.]}},"required":["rate"]},
		"handler":Callable(self,"_rate")
	})

	const METER=preload("res://flight_gauge.gd")
	const CATALOG=preload("res://app_catalog.gd")
	var address:={"panel":{"type":"integer","minimum":0,"maximum":CATALOG.LAYOUTS.size()-1},"item":{"type":"string","enum":CATALOG.ITEMS.keys()}}
	k.register_tool(scope,{
		"name":"get_flight_panel","category":"query","description":"查询当前飞行面板、指定面板或单个仪表的选项和布局。",
		"parameters":{"type":"object","properties":address.duplicate(true)},"handler":_panel.bind(false)})
	var fields:=address.duplicate(true)
	fields.merge({"open_editor":{"type":"boolean"},"preset":{"type":"string","enum":METER.SETS.keys()},"reset":{"type":"boolean"},
		"title":{"type":"string"},"enabled":{"type":"boolean"},"views":{"type":"integer"},
		"source":{"type":"string","enum":METER.SOURCES.keys()},"style":{"type":"string","enum":METER.STYLES.keys()},
		"form":{"type":"string","enum":METER.FORMS.keys()},"condition":{"type":"string","enum":METER.WHEN.keys()},
		"unit":{"type":"string","enum":METER.UNITS.keys()},"second":{"type":"string","enum":METER.SOURCES.keys()},
		"third":{"type":"string","enum":METER.SOURCES.keys()},"scale":{"type":"number","minimum":.62,"maximum":1.65},
		"x":{"type":"number","minimum":0,"maximum":1},"y":{"type":"number","minimum":0,"maximum":1}})
	k.register_tool(scope,{
		"name":"set_flight_panel","category":"settings",
		"description":"用户明确要求打开飞行小应用编辑器时单独传 open_editor=true。切换或配置面板 0–9。用 preset 套用组合，或指定 item。自选仪表 meter_a 到 meter_d 支持数据、外形、单位和组合。坐标 0–1，缩放 0.62–1.65。",
		"parameters":{"type":"object","properties":fields},"handler":_panel.bind(true)})

	k.register_tool(scope,{
		"name":"get_trials","category":"query","description":"列出测试页各组试验编号、名称和当前初始条件，可按中文关键词过滤。",
		"parameters":{"type":"object","properties":{"query":{"type":"string"}}},"handler":_trials})
	k.register_tool(scope,{
		"name":"set_trial","category":"plan","description":"打开测试页并选择试验，编辑本次草稿，不改飞行计划。changes 可设 testHeight、testSpeed、testSink、testBank、testPitch、testFuel（百分比）、testGear、testCold、weather 等。",
		"parameters":{"type":"object","properties":{"preset":{"type":"integer"},"aircraft":{"type":"string"},
			"changes":{"type":"object"}}},"handler":_set_trial})
	k.register_tool(scope,{
		"name":"launch_trial","category":"plan","description":"按测试页已经验证的条件开始本地试验。",
		"parameters":{"type":"object","properties":{}},"handler":_launch_trial})

func _trials(args:Dictionary)->Dictionary:
	const TRIAL=preload("res://sandbox.gd")
	var query:=str(args.get("query","")).strip_edges()
	var rows:=[]
	for group in TRIAL.GROUPS:
		for id in group[1]:
			var title:String=TRIAL.PRESETS[id][0]
			if not query.is_empty() and not (group[0]+" "+title).contains(query):continue
			rows.append({"preset":id,"name":title,"group":group[0]})
	var result:={"ok":true,"trials":rows,"count":rows.size()}
	if app!=null and app.mode==app.State.MENU and app.home.section==9:
		var editor=app.home.page.get_node_or_null("Sandbox")
		if is_instance_valid(editor) and is_instance_valid(editor.panel):result.current=editor.snapshot()
	return result

func _set_trial(args:Dictionary)->Dictionary:
	if app==null or app.mode!=app.State.MENU:return {"ok":false,"error":"请先返回主菜单"}
	if app.home.section!=9:app.home._navigate(9)
	var editor=app.home.page.get_node_or_null("Sandbox")
	if not is_instance_valid(editor) or not is_instance_valid(editor.panel):return {"ok":false,"error":"试验页尚未加载"}
	return editor.configure(args)

func _launch_trial(_args:Dictionary)->Dictionary:
	if app==null or app.mode!=app.State.MENU or app.home.section!=9:return {"ok":false,"error":"请先选择试验"}
	var editor=app.home.page.get_node_or_null("Sandbox")
	if not is_instance_valid(editor) or not is_instance_valid(editor.panel):return {"ok":false,"error":"试验页尚未加载"}
	if editor.panel.get_node("LaunchTrial").disabled:return {"ok":false,"error":editor.summary.text}
	if app.has_method("close_agent_panel"):app.close_agent_panel()
	var trial_id:=int(editor.draft.trialPreset)
	editor._start()
	if app.mode==app.State.MENU:return {"ok":false,"error":"请检查当前试验参数"}
	return {"ok":true,"preset":trial_id}

func _panel(args:Dictionary,write:bool)->Dictionary:
	if app==null or not app.mode in [app.State.LOCAL,app.State.REMOTE,app.State.PAUSE] or not is_instance_valid(app.hud):
		return {"ok":false,"error":"请在飞行或暂停时选择面板"}
	if write and args.get("open_editor",false):
		if args.size()!=1:return {"ok":false,"error":"请单独打开编辑器"}
		app.close_agent_panel()
		if app.mode==app.State.PAUSE:app._toggle_pause()
		app._command("edit_apps")
		return {"ok":is_instance_valid(app.hud.apps.editor),"shortcut":"Ctrl+Shift+U"}
	var result:Dictionary=app.hud.apps.panel_command(args,write)
	if not write:result.editor="Ctrl+Shift+U 或 set_flight_panel(open_editor=true)"
	return result

func _rate(args:Dictionary)->Dictionary:
	if reviewing() and not args.has("rate") and is_instance_valid(app.playback):
		return {"ok":true, "source":"replay", "playing":app.playback.playing, "rate":app.playback.speed, "physicsHz":app.playback.frame.get("hz",120)}
	if not _local_flight():return {"ok":false,"error":"请在本地飞行或试验中使用"}
	if args.has("rate"):
		app.runtime_speed=float(args.rate)
		app.accumulator=0.
		app.hud.apps.rate_sample(0.,0.,app.runtime_speed)
	return {"ok":true,"rate":app.runtime_speed,"physicsHz":app.frame.get("hz",540)}

func requires_approval_for(tool_name: String, arguments: Dictionary) -> Dictionary:
	if tool_name == "inject_fault":
		return {"required": true, "reason": "将向机体注入真实物理损伤/火情 (%s)" % str(arguments.get("part", ""))}
	if tool_name == "start_or_restart_sortie":
		var act := str(arguments.get("action", ""))
		if act in ["restart", "return_home"] and app != null and app.mode in [app.State.LOCAL, app.State.PAUSE, app.State.REMOTE]:
			return {"required": true, "reason": "即将%s，当前架次进度会重置" % ("重新开始架次" if act == "restart" else "结束飞行并返回主页")}
	if tool_name == "aircraft_command":
		var cmds: Array = arguments.get("commands", [])
		for c in cmds:
			if c is Dictionary:
				var k := str(c.get("key", ""))
				if k in DANGEROUS_COMMANDS:
					return {"required": true, "reason": "包含高风险指令：%s（%s）" % [k, "弹射离机" if k == "eject" else "仅抛副油箱" if k == "jettison_tanks" else "抛弃全部外挂"]}
	return {"required": false, "reason": ""}

# --- Cordis before_request hook: live simulator state briefing ---

func reviewing()->bool:
	return app!=null and app.mode==app.State.REPLAY

func replay_context() -> Dictionary:
	if not reviewing() or not is_instance_valid(app.playback) or app.playback.frame.is_empty():
		return {}
	# A rewind or a different recording starts a separate conversation. Do
	# not put archive paths or personal sortie names in HTTP requests or logs.
	var source: Object = app.playback
	var tape = app.playback.get("tape")
	if is_instance_valid(tape):
		var reader = tape.get("reader")
		source = reader if is_instance_valid(reader) else tape
	if _replay_view == null or _replay_view.get_ref() != app.playback or \
			_replay_source == null or _replay_source.get_ref() != source:
		_replay_view = weakref(app.playback)
		_replay_source = weakref(source)
		_replay_id = Crypto.new().generate_random_bytes(12).hex_encode()
	return {"id": _replay_id, "tick": int(app.playback.frame.tick)}

func _inject_live_context(ctx: Dictionary) -> Dictionary:
	var sample:=SCENE_CONTEXT.snapshot(app)
	if app == null:
		return ctx
	var mode_str: String = MODE_NAMES[clampi(int(app.mode), 0, MODE_NAMES.size() - 1)]
	var lines := PackedStringArray()
	lines.append("[当前模拟器实时上下文]")
	lines.append("当前视图 · "+SCENE_CONTEXT.describe(app))
	var links:=PackedStringArray()
	for key in SCENE_CONTEXT.routes(app):
		links.append("[%s](pac://%s)"%[SCENE_CONTEXT.TITLES[key],key])
	lines.append("根据问题可在回答中选用相关的站内 Markdown 链接。可用链接为 "+" ".join(links))
	lines.append("查询按键先用 search_manual 核对当前绑定。工具结果中的 link 可直接跳到对应词条或部件，勿自行拼接。")
	if app.mode==app.State.REPLAY:
		lines.append("只读回放。所有读数对应光标所在物理步，不能操纵飞机或改变设置。")
		var coverage := SCENE_CONTEXT.replay_coverage(app)
		if not coverage.get("complete_through_cursor", false):
			lines.append("事件索引仍在生成，日志可能不完整。不能据此断言没有发生事件。")
		if not sample.is_empty():
			lines.append("光标在第 %d 步。可用 get_flight_telemetry 的 compare_tick 与本段录像中较早的物理步比较。只引用实际返回的链接。" % int(sample.tick))
	lines.append("- 状态: %s | 物理主频: %d Hz" % [mode_str, int(sample.get("hz",540))])
	if app.mode == app.State.MENU:
		var r: Dictionary = app.fields[clampi(int(app.selection.runway), 0, maxi(0, app.fields.size() - 1))] if not app.fields.is_empty() else {}
		lines.append("- 主页计划: 机型=%s, 任务=%s, 机场=%s(%s), 天气=%s, 时间=%.2fh, 内油=%.0f%%" % [
			str(app.selection.aircraft),
			HOME.TASK.name_for(int(app.selection.scenario)),
			str(r.get("name", "")), str(r.get("id", "")),
			str(HOME.WEATHER[clampi(int(app.selection.weather), 0, HOME.WEATHER.size() - 1)]),
			float(app.selection.hour), float(app.selection.fuel) * 100.0
		])
	elif not sample.is_empty() and int(sample.own.end) == 6:
		lines.append("原机体已解体，母体空速、高度、过载和仪表示数不再有效。请查看可见残件和已记录的受损部位。")
	elif not sample.is_empty() and sample.has("state"):
		var s: Dictionary = sample.state
		var own: Dictionary = sample.own
		var summary:=PackedStringArray([LABELS.title(str(own.id))])
		for reading in [["cas","CAS %.0f km/h",3.6],["tas","TAS %.0f km/h",3.6],["mach","M %.2f",1.],
				["altitude","气压高 %.0f m",1.],["agl","离地 %.0f m",1.],["heading","航向 %03.0f°",1.],
				["pitch","俯仰 %+.1f°",1.],["roll","滚转 %+.1f°",1.],["alpha","迎角 %+.1f°",1.],
				["nz","过载 %+.2f g",1.]]:
			if s.has(reading[0]):
				var measured:=float(s[reading[0]])*float(reading[2])
				summary.append(str(reading[1])%measured)
		lines.append("当前帧本机 · "+" | ".join(summary))
		if float(own.get("externalCapacityKg",0.))>0. and own.has_all(["externalFuelKg","externalFlowKgS","externalLeakKgS"]):
			lines.append("外油 %.1f / %.1f kg，转入内箱 %.2f kg/s，外漏 %.2f kg/s" % [
				own.externalFuelKg,own.externalCapacityKg,own.externalFlowKgS,own.externalLeakKgS])
		var equipment:=PackedStringArray()
		for reading in [["fuel","内油 %.1f kg",1.],["integrity","完整度 %.1f%%",100.],
				["broken","断裂 %d",1.],["volts","母线 %.1f V",1.],["flaps","襟翼指令 %.0f%%",100.]]:
			if s.has(reading[0]):equipment.append(str(reading[1])%(float(s[reading[0]])*float(reading[2])))
		for setting in [["powered","电源","开","关"],["gearDown","起落架指令","放下","收起"],
				["airbrake","减速板指令","开","收"],["level","平飞","开","关"],
				["radar","雷达","开","关"],["armed","总保险","接通","安全"]]:
			if s.has(setting[0]):equipment.append(setting[1]+(" "+setting[2] if s[setting[0]] else " "+setting[3]))
		if not equipment.is_empty():lines.append("系统摘要 · "+" | ".join(equipment))
		if own.has("legs"):
			lines.append("支柱实际行程（前、左、右，0 收起、1 放下）%s。操纵指令不保证机构已到位。" % JSON.stringify(own.legs))
		if s.has("pressure"):
			lines.append("两路液压相对压力 %s。检查供能和实际作动量时读取 get_flight_telemetry。" % JSON.stringify(s.pressure))
		for i in s.get("engines", []).size():
			var engine: Dictionary = s.engines[i]
			var inhibit := int(engine.get("inhibit", 0))
			if inhibit > 0 and inhibit < ENGINE_STATUS.REASON.size():
				lines.append("发动机 %d · %s · N2 %.1f%%。请区分当前启动受阻与此前停车原因。" % [
					i + 1, ENGINE_STATUS.REASON[inhibit], engine.get("n2", 0.)])
	if not sample.is_empty():
		var loose:Variant=SCENE_CONTEXT.loose_tanks(sample)
		if loose!=null and not loose.is_empty():
			lines.append("当前可见本机离架副油箱 %d 个。离架时仍在箱内的油不属于泄漏量。可用 get_damage_report 查各箱序号、液态燃油、油雾与燃烧。"%loose.size())
		if sample.get("state",{}).has("integrity") or not sample.own.get("damage",[]).is_empty() or int(sample.own.end)==6:
			var status:=VIEW.overall(sample,VIEW.group_data(sample,sample.get("members",[])))
			lines.append("本机状态 · "+VIEW.status_text(status)+" "+str(status.get("reason","")))
		else:
			lines.append("本帧缺少完整度记录，缺项不能按完好或零值推断。")
		for event in SCENE_CONTEXT.recent(app,6):
			var item:=SCENE_CONTEXT.receipt(event,sample)
			var stamp:String=item.time
			if item.has("replay_link"):
				stamp="[%s](%s)"%[stamp,item.replay_link]
			elif "replay" in SCENE_CONTEXT.routes(app):
				stamp="[%s](pac://replay/%d)"%[stamp,mini(int(item.tick)+1,int(sample.tick))]
			lines.append("%s %s %s"%[stamp,item.label,item.get("part_name","")])
		lines.append("附近爆炸与直接接触有区别。按日志和局部损伤回答，不能仅由整机百分比推断无伤。若要细查请读取 get_damage_report。")
	ctx["read_only"]=reviewing()
	ctx["live_context"] = "\n".join(lines)
	return ctx

# --- Tool implementations ---

func _tool_get_sim_context(_args: Dictionary) -> Dictionary:
	var sample:=SCENE_CONTEXT.snapshot(app)
	if app == null:
		return {"ok": false, "error": "模拟器主节点未就绪"}
	if reviewing():
		if sample.is_empty():
			return {"ok": false, "error": "回放帧还未加载"}
		return {"ok": true, "mode": "REPLAY", "scene": SCENE_CONTEXT.describe(app), "read_only": true,
			"aircraft": str(sample.own.id), "recorded_tick": int(sample.tick), "physics_hz": int(sample.hz),
			"event_index": SCENE_CONTEXT.replay_coverage(app)}
	var mode_str: String = MODE_NAMES[clampi(int(app.mode), 0, MODE_NAMES.size() - 1)]
	var r: Dictionary = app.fields[clampi(int(app.selection.runway), 0, maxi(0, app.fields.size() - 1))] if not app.fields.is_empty() else {}
	var playable: Array = app.home.aircraft_options.duplicate() if is_instance_valid(app.home) else []
	var cam_view: int = int(app.flight.camera.view) if is_instance_valid(app.flight) and is_instance_valid(app.flight.camera) else int(app.preferences.get("view", 0))
	return {
		"ok": true,
		"mode": mode_str,
		"scene": SCENE_CONTEXT.describe(app),
		"read_only": app.mode==app.State.REPLAY,
		"in_flight_or_pause": app.mode in [app.State.LOCAL, app.State.PAUSE, app.State.REMOTE],
		"is_online": app.mode == app.State.REMOTE or (app.mode == app.State.PAUSE and app.last_mode == app.State.REMOTE),
		"version": str(ProjectSettings.get_setting("application/config/version", "dev")),
		"playable_aircraft": playable,
		"all_models": app.models.duplicate(),
		"camera_view": cam_view,
		"camera_name": CAMERA.NAMES[clampi(cam_view, 0, CAMERA.NAMES.size() - 1)],
		"flight_plan": {
			"aircraft": str(app.selection.aircraft),
			"scenario_index": int(app.selection.scenario),
			"scenario_name": HOME.TASK.name_for(int(app.selection.scenario)),
			"runway_index": int(app.selection.runway),
			"runway_name": str(r.get("name", "")),
			"runway_icao": str(r.get("id", "")),
			"weather_index": int(app.selection.weather),
			"weather_name": str(HOME.WEATHER[clampi(int(app.selection.weather), 0, HOME.WEATHER.size() - 1)]),
			"hour": float(app.selection.hour),
			"fuel_ratio": float(app.selection.fuel),
			"stations":app.selection.get("stations",[]),
			"centerTank":int(app.selection.get("centerTank",0)),
			"wingTanks":app.selection.get("wingTanks",[0,0]),
			"externalFuel":float(app.selection.get("externalFuel",1.)),
			"loadout": int(app.selection.loadout),
			"opponentLoadout": int(app.selection.get("opponentLoadout",0)),
			"physics_hz": int(sample.get("hz",540))
		}
	}

func _tool_frame_fields(args:Dictionary)->Dictionary:
	return preload("res://dsh/frame_fields.gd").read(app,args)

func _tool_get_flight_telemetry(args: Dictionary) -> Dictionary:
	var sample:=SCENE_CONTEXT.snapshot(app)
	if app == null or sample.is_empty() or not sample.has("state"):
		return {"ok": false, "error": "当前不在飞行或暂停状态，无法读取飞行遥测。可先查询主页计划或进入飞行。"}
	var s: Dictionary = sample.state
	var own: Dictionary = sample.own
	var comparison := {}
	if args.has("compare_tick"):
		var previous := SCENE_CONTEXT.reference_frame(app, int(args.compare_tick))
		if not previous.ok:
			return previous
		comparison = SCENE_CONTEXT.compare(previous.frame, sample)
	var source := "replay" if reviewing() else "live"
	if int(own.end) == 6:
		var retired := {"ok": true, "source": source, "tick": int(sample.tick), "hz": int(sample.hz),
			"aircraft": str(own.id), "end_state": 6, "flight_readings_available": false,
			"note": "原机体已解体，不再提供母体空速、高度或过载。残件读数仅代表本帧可见的独立部分。",
			"visible_remains": _visible_remains(sample),
			"cumulative_surface_work": SCENE_CONTEXT.surface_work(s)}
		if not comparison.is_empty():
			retired["comparison"] = comparison
		return retired
	var engines_out: Array = []
	var eng_list: Array = s.get("engines", [])
	for i in eng_list.size():
		var e: Dictionary = eng_list[i]
		var stage := int(e.get("stage", -1))
		var inhibit := int(e.get("inhibit", -1))
		engines_out.append({
			"index": i + 1,
			"run_switch": e.get("run"),
			"stage": e.get("stage"),
			"stage_name": ENGINE_STATUS.STAGES[stage] if stage >= 0 and stage < ENGINE_STATUS.STAGES.size() else null,
			"inhibit": e.get("inhibit"),
			"start_inhibited_by": ENGINE_STATUS.REASON[inhibit] if inhibit >= 0 and inhibit < ENGINE_STATUS.REASON.size() else null,
			"actual_lever": e.get("lever"),
			"n1_pct": e.get("n1"),
			"n2_pct": e.get("n2"),
			"egt_c": e.get("egt"),
			"thrust_kn": snappedf(float(e.thrust) * 0.001, 0.01) if e.has("thrust") else null,
			"fuel_flow_kgh": e.get("flow"),
			"health_pct": snappedf(float(e.health) * 100.0, 0.1) if e.has("health") else null,
			"fire": e.get("fire")
		})
	var result := {
		"ok": true,
		"source": source,
		"flight_readings_available": true,
		"tick": int(sample.get("tick", 0)),
		"hz": int(sample.get("hz", 540)),
		"time_s": s.get("time"),
		"aircraft": str(own.get("id", "")),
		"end_state": own.get("end"),
		"flight": {
			"cas_kmh": roundi(float(s.cas) * 3.6) if s.has("cas") else null,
			"tas_kmh": roundi(float(s.tas) * 3.6) if s.has("tas") else null,
			"mach": s.get("mach"),
			"altitude_m": roundi(float(s.altitude)) if s.has("altitude") else null,
			"agl_m": roundi(float(s.agl)) if s.has("agl") else null,
			"climb_mps": s.get("climb"),
			"heading_deg": s.get("heading"),
			"pitch_deg": s.get("pitch"),
			"roll_deg": s.get("roll"),
			"alpha_deg": s.get("alpha"),
			"beta_deg": s.get("beta"),
			"nz_g": s.get("nz"),
			"peak_g": s.get("peakG"),
			"min_g": s.get("minG"),
			"wow_on_ground": s.get("wow"),
			"mass_kg": s.get("mass"),
			"fuel_kg": s.get("fuel"),
			"fuel_released_kg": s.get("fuelReleasedKg"),
			"external_fuel_kg":own.get("externalFuelKg"),
			"external_capacity_kg":own.get("externalCapacityKg"),
			"external_transfer_kg_s":own.get("externalFlowKgS"),
			"external_leak_kg_s":own.get("externalLeakKgS"),
			"mass_center_m":own.get("massCenter"),
			"stores_cd":own.get("storesCd"),
			"mounted_tanks":SCENE_CONTEXT.mounted_tanks(own),
			"visible_detached_tanks":SCENE_CONTEXT.loose_tanks(sample),
			"cumulative_surface_work":SCENE_CONTEXT.surface_work(s),
			"dynamic_pressure_pa": s.get("qbar"),
			"root_moment_nm": s.get("sectionLoads"),
			"tanks": s.get("tanks")
		},
		"environment": {
			"static_pressure_pa": s.get("staticPa"), "static_air_c": s.get("airC"), "humidity_fraction": s.get("humidity"),
			"wind_north_east_up_mps": s.get("wind"), "local": s.get("atmosphere"), "surge_heat_j": s.get("surgeHeatJ"),
			"environment_time_s": s.get("environmentTime")
		},
		"indicated": {
			"values": s.get("indicated"), "air_data_valid": s.get("airData"),
			"attitude_valid": s.get("gyroReady"), "radar_altimeter_valid": s.get("radarValid")
		},
		"systems": {
			"powered": s.get("powered"),
			"battery": s.get("battery"),
			"volts": s.get("volts"),
			"bus_current_a": s.get("current"),
			"generator": s.get("generator"),
			"generator_branch_a": s.get("generated"),
			"supply_substeps":s.get("supplySamples"),
			"electrical_balance": s.get("electrical"),
			"hydraulic_balance": s.get("hydraulics"),
			"feed": s.get("feed"),
			"hydraulic_reserve_l": s.get("reserveL"),
			"pump_lps": s.get("pumpLps"),
			"outlet_lps": s.get("outletLps"),
			"cabin_pressure_pa": own.get("cabinPa"),
			"oxygen_masks": own.get("oxygenMasks"),
			"hydraulics": s.get("pressure"),
			"gear_down": s.get("gearDown"),
			"gear_down_command": s.get("gearDown"),
			"gear_extension": own.get("gear"),
			"gear_lock": s.get("gearLock"),
			"leg_extension": own.get("legs"),
			"surface_positions": _surface_positions(own.get("surfaces", [])),
			"flaps": s.get("flaps"),
			"airbrake": s.get("airbrake"),
			"parking_brake": s.get("parking"),
			"canopy": own.get("canopy"),
			"throttle": s.get("throttle"),
			"level_autopilot": s.get("level"),
			"assist": s.get("assist"),
			"control_path": s.get("controlPath"),
			"integrity_pct": snappedf(float(s.integrity) * 100.0, 0.1) if s.has("integrity") else null,
			"broken_links": s.get("broken"),
			"warnings": {
				"master_warning": s.get("warning"),
				"master_caution": s.get("caution"),
				"stall": s.get("stalls"),
				"overload": s.get("overload"),
				"low_fuel": s.get("lowFuel"),
				"water_contact": s.get("water"),
				"flooded_litres": s.get("floodedLitres")
			}
		},
		"engines": engines_out if s.has("engines") else null,
		"avionics": {
			"mode": s.get("mode"),
			"radar": s.get("radar"),
			"irst": s.get("irst"),
			"armed": s.get("armed"),
			"locked": s.get("locked"),
			"selected_weapon": LABELS.store_title(int(s.weapon)) if s.has("weapon") else null,
			"gun_rounds": s.get("rounds"),
			"flares": s.get("flares"),
			"chaff": s.get("chaff"),
			"waypoint_bearing_deg": s.get("bearing"),
			"waypoint_range_km": snappedf(float(s.range) * 0.001, 0.1) if s.has("range") else null,
			"tracks": s.get("tracks")
		},
		"crew": s.get("crew")
	}
	if not comparison.is_empty():
		result["comparison"] = comparison
	if bool(args.get("include_peers", true)):
		var peers_out: Array = []
		for p in sample.get("peers", []):
			if p is Dictionary:
				peers_out.append({
					"slot": int(p.get("slot", -1)),
					"aircraft": str(p.get("id", "")),
					"team": p.get("team"),
					"end": p.get("end"),
					"integrity_pct": snappedf(float(p.integrity) * 100.0, 0.1) if p.has("integrity") else null,
					"position": p.get("position", [])
				})
		result["peers"] = peers_out
	return result

static func _surface_positions(values: Array) -> Dictionary:
	var keys := ["steering", "roll", "pitch", "yaw", "flaps", "airbrake"]
	var positions := {}
	for i in mini(values.size(), keys.size()):
		positions[keys[i]] = values[i]
	return positions

static func _visible_remains(sample: Dictionary) -> Dictionary:
	if not sample.get("debris") is Array:
		return {"count":null,"largest":[],"visible_detached_tanks":null}
	var parts := []
	for item in sample.get("debris", []):
		if int(item.get("owner", -1)) != int(sample.slot):
			continue
		var row:={"serial": item.get("serial"), "part": item.get("part"), "mass_kg": item.get("mass"),
			"rest": item.get("rest"), "velocity": item.get("velocity"),"carrier_serial":item.get("carrier"),
			"remaining_ties":item.get("ties"),"joint_load_n":item.get("jointN"),"fire_level":item.get("fire")}
		if int(item.get("part",-1))>=0:
			row["part_name"]=VIEW.label(int(item.part),str(sample.own.id))
		row.merge(SCENE_CONTEXT.combustion(item))
		parts.append(row)
	parts.sort_custom(func(a, b): return a.mass_kg!=null and (b.mass_kg==null or a.mass_kg>b.mass_kg))
	return {"count": parts.size(), "largest": parts.slice(0, 6),
		"visible_detached_tanks":SCENE_CONTEXT.loose_tanks(sample)}

func _tool_get_damage_report(args: Dictionary) -> Dictionary:
	var sample:=SCENE_CONTEXT.snapshot(app)
	if app == null or sample.is_empty() or not sample.has("own"):
		return {"ok": false, "error": "当前未处于飞行或暂停状态，无法生成受损报告。"}
	var only_damaged := bool(args.get("only_damaged", false))
	var event_limit := clampi(int(args.get("event_limit", 15)), 0, 40)
	var events_out: Array = []
	for event in SCENE_CONTEXT.recent(app,event_limit):
		events_out.append(SCENE_CONTEXT.receipt(event,sample))
	if int(sample.own.end) == 6:
		return {"ok": true, "aircraft": str(sample.own.id), "recorded_tick": int(sample.tick),
			"source": "replay" if reviewing() else "live", "event_index": SCENE_CONTEXT.replay_coverage(app),
			"full_inspection": false, "destroyed": true, "overall_integrity_pct": null,
			"note": "母体已解体，不能将旧连接和完整度读数套给残件。",
			"parts": [], "visible_remains": _visible_remains(sample),
			"cumulative_surface_work": SCENE_CONTEXT.surface_work(sample.get("state",{})), "recent_events": events_out}
	var rows: Array = sample.get("members",[])
	if rows.is_empty() and _local_flight() and not sample.has("recorded_fields"):
		var resp: Variant = JSON.parse_string(app.runtime.exchange(JSON.stringify({"op": "inspection", "slot": int(sample.get("slot", 0))})))
		if resp is Dictionary and resp.get("ok", false) and resp.get("tick") == sample.tick:
			rows = resp.get("members", [])
	var has_details:=not rows.is_empty()
	var grouped:Dictionary={}
	for part in rows:grouped[int(part.id)]=part.duplicate()
	for part in sample.own.get("damage",[]):
		var key:=int(part.id)
		if not grouped.has(key):grouped[key]={}
		grouped[key].merge(part,true)
	rows=grouped.values()
	var model_id := str(sample.own.get("id", ""))
	var parts_out: Array = []
	var damaged_count := 0
	var detached_count := 0
	var fire_count := 0
	for r in rows:
		if not r is Dictionary:
			continue
		var pid := int(r.get("id", -1))
		var h := float(r.get("health", 1.0))
		var det := bool(r.get("detached", false))
		var fire := float(r.get("fire", 0.0))
		var water := float(r.get("water", 0.0))
		var impaired := det or h < 0.999 or fire > 0.001 or water > 0.001 or VIEW.code(r)>0 or \
			float(r.get("mistKg",0.))>0. or float(r.get("burnW",0.))>0. or float(r.get("frameShearJ",0.))>0.
		if impaired:
			damaged_count += 1
		if det:
			detached_count += 1
		if fire > 0.001:
			fire_count += 1
		if only_damaged and not impaired:
			continue
		parts_out.append({
			"id": pid,
			"name": VIEW.label(pid, model_id),
			"link": SCENE_CONTEXT.part_link(app, pid),
			"health_pct": snappedf(h * 100.0, 0.1) if r.has("health") else null,
			"detached": r.get("detached"),
			"fire": snappedf(fire, 0.01) if r.has("fire") else null,
			"lost_skin_pct": snappedf(float(r.lostSkin) * 100.0, 0.001) if r.has("lostSkin") else null,
			"opening_cm2": snappedf(float(r.openedM2)*10000.,.01) if r.has("openedM2") else null,
			"plastic_loss_pct": snappedf(float(r.plastic)*100.,.001) if r.has("plastic") else null,
			"fatigue_pct": snappedf(float(r.fatigue) * 100.0, 0.01) if r.has("fatigue") else null,
			"peak_g": snappedf(float(r.peakG), 0.1) if r.has("peakG") else null,
			"water_pct": snappedf(water * 100.0, 0.1) if r.has("water") else null,
			"mount_fraction": r.get("mount"),
			"included_frame_shear_j":r.get("frameShearJ"),
			"combustion":SCENE_CONTEXT.combustion(r),
			"bending_ratio": r.get("rootRatio"),
			"applied_load_n": r.get("load"),
			"air_force_n": r.get("airForce"),
			"air_moment_nm": r.get("airMoment"),
			"equipment": r.get("equipment", {})
		})
	return {
		"ok": true,
		"aircraft": model_id,
		"recorded_tick":sample.tick,
		"source":"replay" if app.mode==app.State.REPLAY else "live",
		"event_index":SCENE_CONTEXT.replay_coverage(app),
		"full_inspection":has_details,
		"overall_integrity_pct": snappedf(float(sample.state.integrity) * 100.0, 0.1) if sample.state.has("integrity") else null,
		"broken_links": sample.state.get("broken"),
		"damaged_parts": damaged_count,
		"detached_parts": detached_count,
		"burning_parts": fire_count,
		"visible_remains":_visible_remains(sample),
		"mounted_tanks":SCENE_CONTEXT.mounted_tanks(sample.own),
		"cumulative_surface_work":SCENE_CONTEXT.surface_work(sample.get("state",{})),
		"parts": parts_out,
		"recent_events": events_out
	}

func _load_options(codes:Array,data:Dictionary)->Array:
	var rows: Array=[]
	for code in codes:
		var n:=int(code)
		var row:={"code":n,"name":str(LABELS.STORES[n]) if n>=0 and n<LABELS.STORES.size() else str(n)}
		if n>=0 and n<data.get("capacity",[]).size() and n<data.get("dryWeights",[]).size():
			row["dry_kg"]=data.dryWeights[n]
			row["capacity_kg"]=data.capacity[n]
		rows.append(row)
	return rows

func _tool_get_aircraft_catalog(args: Dictionary) -> Dictionary:
	if app == null or not is_instance_valid(app.home):
		return {"ok": false, "error": "机队目录尚未加载"}
	var target := str(args.get("aircraft", "")).strip_edges()
	var playable: Array = app.home.aircraft_options
	var charts: Dictionary = app.home.charts
	if not target.is_empty():
		var matched := ""
		for id in app.models:
			if str(id).to_lower() == target.to_lower():
				matched = str(id)
				break
		if matched.is_empty():
			return {"ok": false, "error": "未找到机型: " + target, "available": app.models}
		var info: Dictionary = charts.get(matched, {})
		var loadout_info := {}
		if app.runtime != null:
			var cfg: Dictionary = app.selection.duplicate(true)
			cfg["aircraft"] = matched
			for name_ in ["stations","centerTank","wingTanks","externalFuel"]:cfg.erase(name_)
			var resp: Variant = JSON.parse_string(app.runtime.exchange(JSON.stringify({"op": "loadout", "config": cfg})))
			if resp is Dictionary and bool(resp.get("ok", false)):
				var allowed_named: Array = []
				for opts in resp.get("options", []):
					allowed_named.append(_load_options(opts,resp))
				loadout_info = {"default_stations":resp.get("stations",[]),"station_options":allowed_named,
					"center_options":_load_options(resp.get("centerOptions",[0]),resp),
					"wing_options":_load_options(resp.get("wingOptions",[0]),resp)}
		return {
			"ok": true,
			"id": matched,
			"link": SCENE_CONTEXT.manual_link(app, "air/" + matched),
			"playable": matched in playable,
			"name": str(info.get("name", matched)),
			"length_m": float(info.get("length_m", 0.)),
			"span_m": float(info.get("span_m", 0.)),
			"area_m2": float(info.get("area_m2", 0.)),
			"engine_count": int(info.get("engine_count", 1)),
			"engine": str(info.get("engine", "")),
			"fuel_capacity_kg": float(info.get("fuel_capacity_kg", 0.)),
			"limit_g": float(info.get("limit_g", 0.)),
			"service": info.get("service", {}),
			"loadout": loadout_info
		}
	var list: Array = []
	for id in app.models:
		var info: Dictionary = charts.get(id, {})
		list.append({
			"id": str(id),
			"link": SCENE_CONTEXT.manual_link(app, "air/" + str(id)),
			"name": str(info.get("name", id)),
			"playable": id in playable,
			"engines": int(info.get("engine_count", 1)),
			"fuel_kg": float(info.get("fuel_capacity_kg", 0.)),
			"limit_g": float(info.get("limit_g", 0.))
		})
	return {"ok": true, "aircraft": list}

func _tool_get_runways(args: Dictionary) -> Dictionary:
	if app == null or app.fields.is_empty():
		return {"ok": false, "error": "机场数据未加载"}
	var q := str(args.get("query", "")).strip_edges().to_lower()
	var out: Array = []
	for i in app.fields.size():
		var f: Dictionary = app.fields[i]
		var hay := (str(f.get("name", "")) + " " + str(f.get("id", "")) + " " + str(f.get("end", ""))).to_lower()
		if not q.is_empty() and not hay.contains(q):
			continue
		out.append({
			"index": i,
			"link": SCENE_CONTEXT.manual_link(app, "map/" + str(i)),
			"name": str(f.get("name", "")),
			"icao": str(f.get("id", "")),
			"runway": str(f.get("end", "")),
			"heading": float(f.get("heading", 0.)),
			"length_m": int(f.get("length", 0)),
			"alt_m": float(f.get("alt", 0.))
		})
	return {"ok": true, "count": out.size(), "runways": out}

func _tool_get_settings(_args: Dictionary) -> Dictionary:
	if app == null:
		return {"ok": false, "error": "模拟器未就绪"}
	if reviewing():
		return {"ok": true, "source": "replay", "read_only": true, "note": "回放只反映已记录的现场，当前菜单的计划和设置不会代替录像数据。"}
	return {
		"ok": true,
		"preferences": app.preferences.duplicate(true),
		"selection": app.selection.duplicate(true)
	}

func _tool_search_manual(args: Dictionary) -> Dictionary:
	var q := str(args.get("query", "")).strip_edges().to_lower()
	var articles: Array = []
	if is_instance_valid(app) and is_instance_valid(app.home):
		for article_id in app.home.wiki.articles:
			var article: Dictionary = app.home.wiki.articles[article_id]
			var match_text:String=(article.title+" "+article.term+" "+article.group+" "+article.lead).to_lower()
			if not q.is_empty() and not match_text.contains(q):continue
			var item:Dictionary={"title":article.title,"group":article.group,"term":article.term,"summary":article.lead,
				"principle":article.principle,"observation":article.observe,"limits":article.limits}
			item["link"] = SCENE_CONTEXT.manual_link(app, "wiki/" + str(article_id))
			if article.title.to_lower()==q:articles.push_front(item)
			else:articles.append(item)
	# Use the same profile and gesture notes as the in-game control guide.
	# Only matching rows are returned, never the user's entire device map.
	var driver = app.get("driver") if is_instance_valid(app) else null
	var profile = driver.get("hotas") if driver != null else null
	var buttons: Dictionary = profile.buttons if profile != null else CONTROL_GUIDE.ROUTER.STICK_PRESET
	var terms := PackedStringArray()
	for term in q.split(" ", false):
		if term not in ["按键", "快捷键", "键位", "binding", "bindings", "keys"]:
			terms.append(term)
	var shortcuts: Array = []
	for row in CONTROL_GUIDE.profile_rows(buttons):
		if not CONTROL_GUIDE.matches_terms(row, terms):
			continue
		var shortcut := {"group": row[0], "action": row[1], "keys": row[2]}
		if not str(row[3]).is_empty():
			shortcut["usage"] = row[3]
		if not str(row[4]).is_empty():
			shortcut["action_id"] = str(row[4]).get_slice(" ", 0)
		shortcuts.append(shortcut)
	var stores: Array = []
	for code in EXHIBIT.TYPES:
		var name_: String = LABELS.STORES[int(code)]
		var note: Array = EXHIBIT.NOTES.get(int(code), [])
		var joined := (name_ + " " + " ".join(PackedStringArray(note.map(func(x): return str(x))))).to_lower()
		if q.is_empty() or joined.contains(q):
			stores.append({"code": int(code), "name": name_, "notes": note, "link": SCENE_CONTEXT.manual_link(app, "load/" + str(code))})
	var airfields: Array = []
	if is_instance_valid(app):
		for i in app.fields.size():
			var f: Dictionary = app.fields[i]
			if not q.is_empty() and not HOME.AIRFIELD_GUIDE.keywords(f).to_lower().contains(q):
				continue
			var a := HOME.AIRFIELD_GUIDE.article(f)
			airfields.append({"name": f.name, "id": f.id, "runway": f.end, "opposite": f.opposite,
				"link": SCENE_CONTEXT.manual_link(app, "map/" + str(i)),
				"sim_length_m": f.length, "sim_width_m": f.width, "sim_alt_m": f.alt,
				"location": a.place, "intro": a.story, "scene": a.note})
	var references: Array = []
	if is_instance_valid(app) and not q.is_empty():
		for row in HOME.AIRFIELD_GUIDE.references.values():
			if not HOME.AIRFIELD_GUIDE.reference_terms(row).to_lower().contains(q):continue
			references.append({"name":HOME.AIRFIELD_GUIDE.reference_name(row),"status":row.status,"selectable":false,
				"summary":row.reason,"link":SCENE_CONTEXT.manual_link(app, "site/" + str(row.key))})
	return {
		"ok": true,
		"query": q,
		"articles":articles.slice(0,5),
		"binding_source": "active" if profile != null else "default",
		"shortcut_count": shortcuts.size(),
		"shortcuts": shortcuts.slice(0, 20),
		"weapons": stores.slice(0, 10),
		"airfields": airfields.slice(0, 6),
		"airport_references": references.slice(0, 6)
	}

# Checked before capture, immediately before reading the viewport, and before
# writing the image. A settings page can become visible during frame_post_draw.
func capture_allowed(local_console := false) -> bool:
	if not is_instance_valid(app):
		return false
	if local_console:
		if not is_instance_valid(app.command_console) or not app.command_console.visible:
			return false
		if not is_instance_valid(app.command_page) or not app.command_page.opened or app.command_page.current_agent:
			return false
	elif not kernel.get_config().get("supports_vision", false):
		return false
	for field in ["llm_modal", "command_console", "binding_sheet", "guide"]:
		if local_console and field=="command_console": continue
		var overlay = app.get(field)
		if is_instance_valid(overlay) and overlay.visible:
			return false
	if app.mode == app.State.MENU:
		if not is_instance_valid(app.home) or app.home.section == 1:
			return false
		return app.home.section != 3 or not app.home.agent_open
	return app.mode in [app.State.LOCAL, app.State.PAUSE, app.State.REPLAY]

func _capture_stamp() -> Dictionary:
	var sample := SCENE_CONTEXT.snapshot(app)
	var stamp := {"source": "menu", "scene": SCENE_CONTEXT.describe(app)}
	if not sample.is_empty():
		stamp["source"] = "replay" if reviewing() else "live"
		stamp["tick"] = int(sample.tick)
		stamp["hz"] = int(sample.get("hz", 120))
		stamp["aircraft"] = str(sample.own.id)
		stamp["slot"] = int(sample.slot)
		if reviewing():
			stamp["cursor"] = int(app.playback.cursor)
	return stamp

func capture_console(args: Dictionary) -> Dictionary:
	var local_console:bool=is_instance_valid(app) and is_instance_valid(app.get("command_console")) and app.command_console.visible
	return await _capture_image(args,local_console)

func _tool_capture_screenshot(args: Dictionary) -> Dictionary:
	return await _capture_image(args, false)

func _capture_image(args: Dictionary, local_console: bool) -> Dictionary:
	if app == null or not app.has_method("capture_agent_screenshot"):
		return {"ok": false, "error": "当前环境不支持画面截屏"}
	if not capture_allowed(local_console):
		return {"ok": false, "error": "请先离开连接设置、联机大厅或遮挡画面的浮层。" if local_console else "未截屏。请开启视觉并离开连接设置、联机大厅或其他遮挡画面的浮层。"}
	var stamp := _capture_stamp()
	var provider: Dictionary = kernel.get_config()
	var label := str(args.get("label", "viewport")).strip_edges()
	if label.is_empty():
		label = "viewport"
	var img: Image
	if local_console:
		img = await app.capture_agent_screenshot(true)
	else:
		img = await app.capture_agent_screenshot()
	if img == null or img.is_empty():
		return {"ok": false, "error": "截屏失败（可能处于无头渲染模式）"}
	if not capture_allowed(local_console) or provider != kernel.get_config() or stamp != _capture_stamp():
		return {"ok": false, "error": "截屏期间场景、物理步或服务配置已变化，画面已丢弃。"}
	var sess = kernel.inject("session")
	if sess == null:
		return {"ok": false, "error": "DSH 会话存储未挂载"}
	var att: Dictionary = sess.store_image(img, label)
	if att.is_empty():
		return {"ok": false, "error": "图像编码失败"}
	att["observation"] = stamp
	if reviewing():
		att["replay"] = replay_context()
	return {
		"ok": true,
		"output": {
			"captured": true,
			"observation": stamp,
			"label": label,
			"width": int(att.width),
			"height": int(att.height),
			"attachmentId": str(att.attachmentId)
		},
		"attachments": [att]
	}

func _tool_export_dump(args:Dictionary)->Dictionary:
	if app==null:return {"ok":false,"error":"模拟器未就绪"}
	if app.mode==app.State.REMOTE:return {"ok":false,"error":"请在离开房间后导出本机记录。"}
	var dump=preload("res://debug_dump.gd")
	if args.get("list",false):return {"ok":true,"recordings":dump.recordings()}
	var result:Dictionary=dump.snapshot(app.tape,str(args.get("recording","")))
	if result.get("ok",false):result.path=str(result.path).get_file()
	return result

func _tool_update_settings(args: Dictionary) -> Dictionary:
	if app == null:
		return {"ok": false, "error": "模拟器未就绪"}
	var changes: Dictionary = args.get("changes", {})
	if changes.is_empty():
		return {"ok": false, "error": "changes 不能为空"}
	var applied: Dictionary = {}
	var rejected: Dictionary = {}
	for k in changes.keys():
		var key := str(k)
		var val = changes[k]
		if not app.preferences.has(key):
			rejected[key] = "未知设置项"
			continue
		var expected_type := typeof(app.preferences[key])
		var parsed = val
		if key == "view_strip" and val is bool:
			var cur_view: int = int(app.flight.camera.view) if is_instance_valid(app.flight) and is_instance_valid(app.flight.camera) else int(app.preferences.view)
			var mask := int(app.preferences.view_strip)
			parsed = (mask | (1 << cur_view)) if val else (mask & ~(1 << cur_view))
		elif expected_type == TYPE_BOOL:
			if val is bool:
				parsed = val
			elif val is String and val.to_lower() in ["true", "false", "on", "off", "1", "0"]:
				parsed = val.to_lower() in ["true", "on", "1"]
			elif (val is int or val is float) and val in [0, 1]:
				parsed = val == 1
			else:
				rejected[key] = "需要布尔值"
				continue
		elif expected_type == TYPE_INT:
			if (val is int or val is float) and is_finite(val) and float(val) == floorf(float(val)):
				parsed = int(val)
			else:
				rejected[key] = "需要整数"
				continue
		elif expected_type == TYPE_FLOAT:
			if (val is int or val is float) and is_finite(val):
				parsed = float(val)
			else:
				rejected[key] = "需要数值"
				continue
		# Domain clamps matching main.gd / home.gd
		match key:
			"language":
				if not (parsed is String and parsed in HOME.LABELS.LOCALES):
					rejected[key]="未知的界面语言"
					continue
			"frame_limit":
				if parsed!=0 and (parsed<20 or parsed>500):
					rejected[key]="用 0 关闭帧率限制，或设为 20 至 500 的整数"
					continue
			"quality": parsed = clampi(int(parsed), 0, 3)
			"resolution": parsed = clampf(float(parsed), 0.55, 1.25)
			"upscaler": parsed = clampi(int(parsed), 0, 2)
			"fov": parsed = clampf(float(parsed), 43.0, 90.0)
			"volume", "bgm", "ui_gain": parsed = clampf(float(parsed), 0.0, 1.0)
			"palette": parsed = clampi(int(parsed), 0, 3)
			"accent": parsed = clampi(int(parsed), 0, preload("res://carbon.gd").ACCENTS.size() - 1)
			"units", "military_icons": parsed = clampi(int(parsed), 0, 2)
			"naming": parsed = clampi(int(parsed), 0, LABELS.OPTIONS.size() - 1)
			"view": parsed = clampi(int(parsed), 0, CAMERA.NAMES.size() - 1)
			"label_distance": parsed = clampi(int(parsed), 1, 180)
			"label_filter", "label_view", "wearMode": parsed = clampi(int(parsed), 0, 2)
			"assistLevel": parsed = clampi(int(parsed), 0, 6)
			"crewInjury": parsed = clampi(int(parsed), 0, 1)
			"reliability", "backdrop": parsed = clampi(int(parsed), 0, 3)
			"environmentRate": parsed = clampf(float(parsed), 0.0, 200.0)
			"initialHealth": parsed = clampf(float(parsed), 0.01, 1.0)
			"lifeHours": parsed = clampf(float(parsed), 0.0, 300000.0)
			"pilotTolerance":
				var fval := float(parsed)
				if fval > 0.0 and fval < 0.5:
					fval = 0.5
				parsed = clampf(fval, 0.0, 2.5)
		app.preferences[key] = parsed
		if HOME.SIM_DEFAULTS.has(key):
			app.selection[key] = parsed
			if key == "assistLevel":
				app.selection["assist"] = int(parsed) > 0
		applied[key] = parsed
	var next_sortie_only: Array[String] = []
	for k in applied.keys():
		if HOME.SIM_DEFAULTS.has(k) and k != "assistLevel" and app.mode != app.State.MENU:
			next_sortie_only.append(str(k))
	if not applied.is_empty():
		app._save_settings()
		if is_instance_valid(app.home) and app.mode == app.State.MENU:
			app.home.redraw_page()
		if is_instance_valid(app.hud):
			app.hud.apps.legacy()
			if is_instance_valid(app.hud.pause_sheet):
				app.hud.pause_sheet.build()
		if is_instance_valid(app.agent_panel) and app.agent_panel.visible and (applied.has("palette") or applied.has("accent")):
			if app.mode == app.State.MENU and is_instance_valid(app.home):
				app.agent_panel.light = app.home._light_scheme()
			app.agent_panel._rebuild()
	var res := {"ok": not applied.is_empty(), "applied": applied, "rejected": rejected}
	if not next_sortie_only.is_empty():
		res["next_sortie_only"] = next_sortie_only
	return res

func _tool_set_chart_layers(args: Dictionary) -> Dictionary:
	return preload("res://chart_overlays.gd").configure(args)

func _tool_update_flight_plan(args: Dictionary) -> Dictionary:
	if app == null:
		return {"ok": false, "error": "模拟器未就绪"}
	if args.is_empty():
		return {"ok": false, "error": "请指定至少一项飞行计划更改"}
	if args.has("fuel") and args.has("fuel_kg"):
		return {"ok": false, "error": "内油比例和内油千克数只能指定一项"}
	var next_plan:Dictionary=app.selection.duplicate(true)
	var changed: Array[String] = []
	# Fuel, stores or opponents alone leave live weather and the clock running.
	var reason := "plan"
	if args.has("aircraft"):
		var target := str(args.aircraft).strip_edges()
		var playable: Array = app.home.aircraft_options if is_instance_valid(app.home) else []
		var matched := ""
		for p in playable:
			if str(p).to_lower() == target.to_lower():
				matched = str(p)
				break
		if matched.is_empty():
			return {"ok": false, "error": "机型不可驾驶或不存在: %s（可驾驶: %s）" % [target, ", ".join(PackedStringArray(playable.map(func(x): return str(x))))]}
		if next_plan.aircraft!=matched:
			for field in ["stations","centerTank","wingTanks","externalFuel"]:next_plan.erase(field)
		next_plan.aircraft = matched
		reason = "aircraft"
		changed.append("aircraft=" + matched)
	if args.has("scenario"):
		var idx := HOME.TASK.resolve_name(str(args.scenario))
		if idx < 0: idx = _resolve_named_index(args.scenario, HOME.MISSION)
		if idx < 0:
			return {"ok": false, "error": "无效任务: " + str(args.scenario)}
		if int(next_plan.scenario)!=idx:next_plan.erase("startPreset")
		next_plan.scenario = idx
		reason = "scenario"
		changed.append("scenario=" + HOME.TASK.name_for(idx))
	if args.has("latitude") or args.has("longitude") or args.has("startHeading") or args.has("startHeight") or args.has("startSpeed") or args.has("speedPreset") or args.has("heightPreset") or args.has("startMSL"):
		if not HOME.START_PROFILE.map_allowed(int(next_plan.scenario)) or args.has("latitude")!=args.has("longitude") or str(args.get("startPreset","map"))!="map":
			return {"ok":false,"error":"经纬度需要成对设置，且只用于空中开局任务的地图选点"}
		var point:Dictionary={}
		if not args.has("latitude"):
			point=next_plan.get("startPoint",{}).duplicate(true)
			if point.is_empty():return {"ok":false,"error":"请先指定经纬度或选择地图起点"}
		else:
			point={"latitude":float(args.latitude),"longitude":float(args.longitude),"height":1660.,
				"heading":float(app.fields[int(next_plan.runway)].heading),"speed":176.}
		for pair in [["startHeight","height"],["startSpeed","speed"],["startHeading","heading"]]:
			if args.has(pair[0]):
				point[pair[1]]=float(args[pair[0]])
				point.erase(pair[1]+"Preset")
		if args.has("startMSL"):
			point.erase("heightPreset")
			if bool(args.startMSL):point.seaLevel=true
			else:point.erase("seaLevel")
		for key in ["heightPreset","speedPreset"]:
			if args.has(key):
				if args[key] not in ["cruise","low","medium","high"]:return {"ok":false,"error":"无效高度或速度预设"}
				point[key]=args[key]
		point=HOME.START_PROFILE.resolve_point(point,next_plan.aircraft)
		var limits:=preload("res://geo.gd")
		if not (point.latitude>=limits.chart_south and point.latitude<limits.chart_north and point.longitude>=limits.chart_west and point.longitude<limits.east and
				point.height>=480. and point.height<=14600. and point.heading>=0. and point.heading<=360. and
				point.speed>=105. and point.speed<=405.):
			return {"ok":false,"error":"起点超出地图或速度、高度、航向范围"}
		next_plan.startPoint=point
		next_plan.startPreset="map"
		reason="startPreset"
		changed.append("map=%.5f,%.5f"%[point.latitude,point.longitude])
	if args.has("startPreset"):
		var preset:=str(args.startPreset)
		if preset=="map" and not next_plan.has("startPoint"):
			return {"ok":false,"error":"地图选点需要设置纬度和经度"}
		if not HOME.START_PROFILE.valid(int(next_plan.scenario),preset):
			return {"ok":false,"error":"起始状态与当前任务不兼容","choices":HOME.START_PROFILE.choices(int(next_plan.scenario))}
		next_plan.startPreset=preset
		if reason in ["plan","aircraft"]:reason="startPreset"
		changed.append("startPreset="+preset)
	if args.has("runway"):
		var ridx := _resolve_runway(args.runway)
		if ridx < 0:
			return {"ok": false, "error": "未找到机场: " + str(args.runway)}
		next_plan.runway = ridx
		reason = "runway"
		changed.append("runway=" + str(app.fields[ridx].name))
	if args.has("weather"):
		var widx := _resolve_named_index(args.weather, HOME.WEATHER)
		if widx < 0:
			return {"ok": false, "error": "无效天气: " + str(args.weather)}
		next_plan.weather = widx
		reason = "weather"
		changed.append("weather=" + HOME.WEATHER[widx])
	if args.has("hour"):
		next_plan.hour = clampf(float(args.hour), 0.0, 23.99)
		if reason in ["plan","aircraft"]:
			reason = "hour"
		changed.append("hour=%.2f" % float(next_plan.hour))
	if args.has("fuel_kg"):
		if not is_instance_valid(app.home) or not app.home.charts.has(next_plan.aircraft):
			return {"ok": false, "error": "当前机型没有可核实的燃油容量"}
		var cap := maxf(1.0, float(app.home.charts[next_plan.aircraft].fuel_capacity_kg))
		if float(args.fuel_kg) < 0. or float(args.fuel_kg) > cap:
			return {"ok": false, "error": "此机型内油应为 0 至 %.1f kg" % cap}
		next_plan.fuel = float(args.fuel_kg) / cap
		changed.append("fuel=%.1f%%" % (float(next_plan.fuel) * 100.0))
	elif args.has("fuel"):
		next_plan.fuel = float(args.fuel)
		changed.append("fuel=%.1f%%" % (float(next_plan.fuel) * 100.0))
	var navigation_only:=is_instance_valid(app.home) and bool(app.home.charts.get(next_plan.aircraft,{}).get("navigation_only",false))
	if navigation_only:
		if int(args.get("loadout",3))!=3:
			return {"ok":false,"error":"该机当前使用无外挂导航构型"}
		next_plan.loadout=3
	if args.has("opponentLoadout"):
		next_plan.opponentLoadout = clampi(int(args.opponentLoadout),0,3)
		changed.append("opponentLoadout=" + HOME.STORES[int(next_plan.opponentLoadout)])
	if args.has("loadout"):
		next_plan.loadout = clampi(int(args.loadout), 0, 3)
		for field in ["stations","centerTank","wingTanks"]:next_plan.erase(field)
		changed.append("loadout=" + HOME.STORES[int(next_plan.loadout)])
	var fit_fields:=["stations","centerTank","wingTanks","externalFuel"]
	if fit_fields.any(func(field):return args.has(field)):
		if not is_instance_valid(app.get("runtime")):
			return {"ok": false, "error": "无法校验该机型的挂点配置"}
		var trial:Dictionary=next_plan.duplicate(true)
		for field in fit_fields:
			if not args.has(field):continue
			if field in ["stations","wingTanks"]:trial[field]=args[field].map(func(v):return int(v))
			elif field=="centerTank":trial[field]=int(args[field])
			else:trial[field]=args[field]
		var check:Variant=JSON.parse_string(app.runtime.exchange(JSON.stringify({"op":"loadout","config":trial})))
		if not check is Dictionary or not bool(check.get("ok",false)):
			return {"ok":false,"error":"挂点配置不兼容该机型 "+str(check.get("error","") if check is Dictionary else "")}
		for field in fit_fields:
			if not args.has(field):continue
			if not check.has(field):return {"ok":false,"error":"求解器未提供挂载字段 "+field}
			if field in ["stations","wingTanks"]:next_plan[field]=check[field].map(func(v):return int(v))
			elif field=="centerTank":next_plan[field]=int(check[field])
			else:next_plan[field]=float(check[field])
			changed.append(field+"="+str(next_plan[field]))

	# Validate the entire plan before publishing any field.
	for key in ["wingman","opponent","opposingWingman"]:
		if not args.has(key):
			continue
		if not str(args[key]) in app.models:
			return {"ok":false,"error":"机型不可用 "+str(args[key])}
		next_plan[key] = str(args[key])
		changed.append(key + "=" + str(args[key]))
	if int(next_plan.scenario) in HOME.TASK.EXERCISES and is_instance_valid(app.home):
		for role in HOME.TASK.roles(next_plan.scenario):
			var model: String = next_plan.get(role, next_plan.get("wingman",next_plan.aircraft))
			if app.home.charts.get(model, {}).get("role", "") == "liner":
				if args.has(role):
					return {"ok": false, "error": "空中对抗场景不接受客机 " + model}
				next_plan[role] = next_plan.aircraft
	if next_plan.get("startPreset","")=="map":
		next_plan.startPoint=HOME.START_PROFILE.resolve_point(next_plan.startPoint,next_plan.aircraft)
		var check_config:Dictionary=app._normalize(next_plan)
		HOME.START_PROFILE.apply(next_plan,check_config)
		var planned:Dictionary=JSON.parse_string(app.runtime.exchange(JSON.stringify({"op":"departure","config":check_config})))
		var conflict:=HOME.START_PROFILE.clearance_message(planned,next_plan.startPoint)
		if not conflict.is_empty():return {"ok":false,"error":conflict,"minimumMSL":planned.get("minimumMSL")}
	for field in fit_fields:
		if not next_plan.has(field):app.selection.erase(field)
	if not next_plan.has("startPreset"):app.selection.erase("startPreset")
	if next_plan.get("startPreset","")!="map":
		next_plan.erase("startPoint")
		app.selection.erase("startPoint")
	app.selection.merge(next_plan,true)
	# Set before the plan is published. A new airport looks up its weather
	# and would otherwise write the present over the requested hour.
	if args.has("hour") and "auto_hour" in app:app.auto_hour=false
	if is_instance_valid(app.home) and app.mode == app.State.MENU:
		if args.has("aircraft"):app.home.model=next_plan.aircraft
		app._plan_changed(reason)
	return {
		"ok": true,
		"changed": changed,
		"note": "已在下一次飞行生效" if app.mode != app.State.MENU else "飞行计划与主页预览已更新",
		"selection": next_plan.duplicate(true)
	}

func _tool_start_or_restart(args: Dictionary) -> Dictionary:
	if app == null:
		return {"ok": false, "error": "模拟器未就绪"}
	var act := str(args.get("action", "start"))
	if act == "start":
		if app.mode != app.State.MENU:
			return {"ok": false, "error": "当前已在飞行中，如需重开请用 action=restart"}
		if app.has_method("close_agent_panel"):
			app.close_agent_panel()
		app.call_deferred("_start", false)
		return {"ok": true, "message": "正在按当前飞行计划进入飞行: " + str(app.selection.aircraft)}
	if act == "restart":
		if not _local_flight():
			return {"ok": false, "error": "仅本地飞行或暂停中支持重新开始"}
		if app.has_method("close_agent_panel"):
			app.close_agent_panel()
		app.call_deferred("_start", true)
		return {"ok": true, "message": "正在重新开始本架次"}
	if act == "return_home":
		if app.has_method("close_agent_panel"):
			app.close_agent_panel()
		app.call_deferred("_menu")
		return {"ok": true, "message": "正在返回主菜单"}
	return {"ok": false, "error": "未知 action: " + act}

func _tool_aircraft_command(args: Dictionary) -> Dictionary:
	if app == null:
		return {"ok": false, "error": "模拟器未就绪"}
	var cmds: Array = args.get("commands", [])
	if cmds.is_empty():
		return {"ok": false, "error": "commands 列表为空"}
	var buttons: Array = []
	var sample := SCENE_CONTEXT.snapshot(app)
	var engines: Array = sample.get("state", {}).get("engines", [])
	for item in cmds:
		var k := str(item.key)
		var val := float(item.get("value", 1.0))
		var wanted := maxi(COMMANDS.OPERATIONS.engine_index(k)+1, int(val) if k=="extinguish" else 0)
		if not engines.is_empty() and wanted > engines.size():
			return {"ok": false, "error": "当前机型只有 %d 台发动机" % engines.size()}
		buttons.append([k, val])

	# In MENU hangar/preview stand, apply supported stand commands to preview aircraft.
	if app.mode == app.State.MENU:
		if not is_instance_valid(app.get("runtime")):
			return {"ok": false, "error": "当前未处于飞行状态"}
		if buttons.size() > 24:
			return {"ok": false, "error": "预览台每次最多接收 24 条指令"}
		for b in buttons:
			if str(b[0]) not in ["gear", "airbrake", "flaps", "trim", "roll_trim", "yaw_trim", "nav_lights", "landing_lights", "taxi_lights", "panel_lights", "lamp_test", "silence", "canopy"]:
				return {"ok": false, "error": "预览台不支持 %s，本批指令未执行" % b[0]}
		var r: Variant = JSON.parse_string(app.runtime.exchange(JSON.stringify({"op": "stand", "buttons": buttons, "steps": 6})))
		if r is Dictionary and bool(r.get("ok", false)):
			return {"ok": true, "mode": "MENU_STAND", "executed": buttons}
		return {"ok": false, "error": "预览台执行失败"}

	# Remote flight: queue through driver so server stays authoritative.
	if app.mode == app.State.REMOTE or (app.mode == app.State.PAUSE and app.last_mode == app.State.REMOTE):
		var room = app.get("room")
		if not is_instance_valid(room) or not room.live or not room.controlled:
			return {"ok": false, "error": "当前没有联机驾驶权"}
		if app.driver.requests.size() + buttons.size() > 24:
			return {"ok": false, "error": "联机指令队列容量不足，本批未加入"}
		for b in buttons:
			app.driver.order(str(b[0]), float(b[1]))
		return {"ok": true, "mode": "REMOTE_QUEUED", "queued": buttons, "note": "已排队，恢复联机操纵后按房间实际快照核对"}

	# Local flight or Local Pause: apply directly to C++ World via op:input and refresh state!
	if not _local_flight():
		return {"ok": false, "error": "本机座舱未就绪"}
	if not _has_pilot():
		return {"ok": false, "error": "当前是无玩家座舱的试验机，无法写入座舱操作"}
	var slot := int(app.frame.get("slot", 0))
	var regular_buttons: Array = []
	var want_eject := false
	for b in buttons:
		if str(b[0]) == "eject" and float(b[1]) > 0.5:
			want_eject = true
		else:
			regular_buttons.append(b)
	if not regular_buttons.is_empty() and not want_eject:
		var req := {"op": "input", "slot": slot, "buttons": regular_buttons}
		var resp := _write_instant(req)
		if not resp.ok:
			return resp
	if want_eject:
		# C++ trigger_escape enforces 3 distinct-tick pulls of the escape handle.
		# After explicit DSH user approval, step 3 real ticks so the handle sequence engages.
		var outcome := await _advance_steps(3, {}, regular_buttons, true)
		if not outcome.ok:
			return outcome
	else:
		_refresh_local_snapshot(slot)
	for b in regular_buttons:
		if str(b[0]) == "start" and float(b[1]) > 0.5:
			app.driver.throttle = 0.0
	var after := _compact_state_after()
	if want_eject and app.frame.has("own") and app.frame.own.has("escape"):
		after["escape"] = app.frame.own.escape
	return {
		"ok": true,
		"executed": buttons,
		"state_after": after
	}

func _has_pilot() -> bool:
	if app.frame.is_empty() or not app.frame.has("own"):
		return false
	var available: Array = app.home.aircraft_options if is_instance_valid(app.home) else []
	return str(app.frame.own.id) in available and int(app.frame.own.end) != 6

func _tool_set_flight_controls(args: Dictionary) -> Dictionary:
	if not _local_flight():
		return {"ok": false, "error": "仅可在本地飞行或暂停时设定飞行控制量"}
	var axes := {}
	for key in ["throttle", "pitch", "roll", "yaw", "brake"]:
		if args.has(key):
			axes[key] = clampf(float(args[key]), 0.0 if key in ["brake", "throttle"] else -1.0, 1.0)
	var buttons := []
	if args.has("level_autopilot"):
		buttons.append(["level", 1.0 if args.level_autopilot else 0.0])
	if not _has_pilot() and (not axes.is_empty() or not buttons.is_empty()):
		return {"ok": false, "error": "当前没有可操纵的玩家座舱，可以只推进试验时间"}
	var sim_hz := clampi(int(app.frame.hz), 30, 720)
	var steps := roundi(clampf(float(args.get("advance_seconds", 0.0)), 0.0, 5.0) * sim_hz)
	if steps > 0:
		var outcome := await _advance_steps(steps, axes, buttons)
		if not outcome.ok:
			return outcome
	else:
		if axes.is_empty() and buttons.is_empty():
			return {"ok": false, "error": "请提供操纵量或至少半个物理步的推进时间"}
		var slot := int(app.frame.slot)
		var req := {"op": "input", "slot": slot, "buttons": buttons}
		if not axes.is_empty():
			req["axes"] = axes
		var resp := _write_instant(req)
		if not resp.ok:
			return resp
		if axes.has("throttle"):
			app.driver.throttle = axes.throttle
		_refresh_local_snapshot(slot)
	return {"ok": true, "applied_axes": axes, "buttons": buttons, "advanced_steps": steps,
		"advanced_seconds": float(steps) / sim_hz, "state_after": _compact_state_after()}

func _advance_steps(steps: int, axes: Dictionary, buttons: Array, eject := false) -> Dictionary:
	if _advancing:
		return {"ok": false, "error": "正在推进上一条指令"}
	_advancing = true
	var recording: bool = app.tape.running
	var origin: int = app.mode
	var start := int(app.frame.tick)
	var slot := int(app.frame.slot)
	var hz := int(app.frame.hz)
	var crossed := []
	var count := 0
	var error := ""
	var loop = kernel.inject("loop")
	var budget := Time.get_ticks_usec() + 10000
	# The pause sheet and the full-screen console already suspend the main
	# integrator. Yield there to keep cancellation and the UI responsive.
	var suspended: bool = origin == app.State.PAUSE or (is_instance_valid(app.command_console) and app.command_console.visible)
	while count < steps:
		if loop != null and loop.is_cancelling():
			error = "已停止推进，已完成的物理步保留"
			break
		if app.mode != origin or not _local_flight() or app.tape.running != recording or app.frame.get("tick") != start + count:
			error = "仿真或记录状态已改变，停止推进"
			break
		var batch := 1 if recording or eject else mini(steps - count, 16 if suspended else steps)
		var request := {"op": "frame", "slot": slot, "steps": batch, "archive": recording, "packedDebris": true}
		if count == 0:
			if not axes.is_empty():
				request["axes"] = axes
			if not buttons.is_empty():
				request["buttons"] = buttons
		if eject:
			request["buttons"] = request.get("buttons", []) + [["eject", 1.0]]
		var raw: String = app.runtime.exchange(JSON.stringify(request, "", false, true))
		var frame: Variant = JSON.parse_string(raw)
		if not frame is Dictionary or not frame.get("ok", false):
			error = "仿真推进失败 " + str(frame.get("error", "") if frame is Dictionary else "")
			break
		app.frame = frame
		app.packet = raw
		if count == 0 and axes.has("throttle"):
			app.driver.throttle = axes.throttle
		if frame.has("siteCount"):
			frame["burnSites"] = app.runtime.burn_sites()
		if not frame.get("wreckage", []).is_empty():
			frame["shards"] = app.runtime.fragments(slot)
		app.meter.sample(frame)
		if recording:
			app.tape.capture(frame, raw, app.runtime, request)
		crossed.append_array(frame.get("events", []))
		count += batch
		if int(frame.tick) != start + count:
			count = maxi(0, int(frame.tick) - start)
			error = "仿真步数与请求不一致，停止推进"
			break
		if suspended and not eject and count < steps and Time.get_ticks_usec() >= budget:
			await get_tree().process_frame
			budget = Time.get_ticks_usec() + 10000
	_advancing = false
	if count > 0 and app.mode == origin and app.frame.get("tick") == start + count:
		app.frame.events = crossed
		_sync_visuals()
	return {"ok": error.is_empty(), "error": error, "advanced_steps": count, "advanced_seconds": float(count) / hz}

func _tool_set_camera_view(args: Dictionary) -> Dictionary:
	if app == null:
		return {"ok": false, "error": "模拟器未就绪"}
	var paused: bool = app.mode == app.State.PAUSE and is_instance_valid(app.hud) and is_instance_valid(app.hud.pause_sheet)
	if (args.has("pause_tab") or args.has("inspect_part") or args.get("resume_flight", false)) and not paused:
		return {"ok": false, "error": "当前没有可用的暂停面板"}
	if (args.has("camera") or args.has("seat") or args.has("mirrors_folded")) and not is_instance_valid(app.flight):
		return {"ok": false, "error": "飞行镜头未就绪"}
	if args.has("seat"):
		var seat := int(args.seat)-1
		if int(args.get("camera",0))!=0 or not is_instance_valid(app.flight.ownship) or app.flight.ownship.flight_deck==null or not app.flight.observer.seats(app.flight.observer.last_packet).any(func(row):return row.index==seat):
			return {"ok":false,"error":"指定席位不可用"}
	if args.has("mirrors_folded") and (not is_instance_valid(app.flight.mirrors) or app.flight.mirrors.panels.is_empty()):
		return {"ok":false,"error":"本机没有可折叠后视镜"}
	if args.has("inspect_part"):
		var part := _resolve_part(args.inspect_part)
		if part == -1 and str(args.inspect_part) not in ["-1", "-1.0"]:
			return {"ok": false, "error": "无法识别机体部件"}
		if part != -1 and SCENE_CONTEXT.part_link(app, part).is_empty():
			return {"ok": false, "error": "当前机型没有此部件"}
	var done: Array[String] = []
	if args.has("camera") and is_instance_valid(app.flight):
		var cam_idx := clampi(int(args.camera), 0, CAMERA.NAMES.size() - 1)
		app._command("camera", float(cam_idx))
		done.append("camera=%d(%s)" % [cam_idx, CAMERA.NAMES[cam_idx]])
	if args.has("seat"):
		done.append(app.flight.observer.select_seat(app.flight,int(args.seat)-1))
	if args.has("mirrors_folded"):
		app.flight.mirrors.set_folded(bool(args.mirrors_folded))
		done.append("后视镜折叠" if args.mirrors_folded else "后视镜展开")
	if is_instance_valid(app.hud) and is_instance_valid(app.hud.pause_sheet):
		var ps = app.hud.pause_sheet
		if args.has("pause_tab"):
			var tab_map := {"navmap": 0, "structure": 1, "systems": 2, "weather": 3, "combat": 4, "simulation": 5}
			var tname := str(args.pause_tab)
			if tab_map.has(tname):
				ps._change(int(tab_map[tname]))
				done.append("pause_tab=" + tname)
		if args.has("inspect_part"):
			var pid := _resolve_part(args.inspect_part)
			ps._jump_to(pid)
			done.append("inspect_part=%d" % pid)
	if bool(args.get("resume_flight", false)) and app.mode == app.State.PAUSE:
		if app.has_method("close_agent_panel"):
			app.close_agent_panel()
		app.call_deferred("_toggle_pause")
		done.append("resuming_flight")
	return {"ok": true, "actions": done} if not done.is_empty() else {"ok": false, "error": "未指定镜头或检查操作"}

func _tool_assign_ai_order(args: Dictionary) -> Dictionary:
	if not _local_flight():
		return {"ok": false, "error": "仅可在本地飞行或暂停中向 AI 机位下达意图指令"}
	var slot := int(args.get("slot", -1))
	if slot < 1:
		return {"ok": false, "error": "slot 必须为 AI 机位（>=1），不可覆盖玩家主驾驶座 0"}
	var intent_name := str(args.get("intent", "automatic")).to_lower()
	var idx := INTENT_NAMES.find(intent_name)
	if idx < 0:
		return {"ok": false, "error": "未知意图: " + intent_name}
	var dur := clampf(float(args.get("duration", 30.0)), 1.0, 120.0)
	var response := _write_instant({"op": "assign", "slot": slot, "intent": idx, "duration": dur})
	if not response.ok:
		return response
	return {"ok": true, "slot": slot, "intent": intent_name, "duration_s": dur}

func _tool_inject_fault(args: Dictionary) -> Dictionary:
	if not _local_flight():
		return {"ok": false, "error": "仅可在本地飞行或暂停中注入特情故障"}
	var pid := _resolve_part(args.get("part", 7))
	if pid < 0 or pid >= 30:
		return {"ok": false, "error": "无效部位: " + str(args.get("part", ""))}
	var sev := clampf(float(args.get("severity", 0.65)), 0.05, 2.0)
	var fire := bool(args.get("fire", false))
	var slot := int(app.frame.get("slot", 0))
	var response := _write_instant({"op": "fault", "slot": slot, "part": pid, "severity": sev, "fire": fire})
	if not response.ok:
		return response
	_refresh_local_snapshot(slot)
	return {
		"ok": true,
		"part": pid,
		"part_name": VIEW.label(pid, str(app.frame.own.get("id", ""))),
		"severity": sev,
		"fire": fire,
		"state_after": _compact_state_after()
	}

# --- Helpers ---

func _write_instant(request: Dictionary) -> Dictionary:
	var reply: Variant = JSON.parse_string(app.runtime.exchange(JSON.stringify(request, "", false, true)))
	if not reply is Dictionary or not reply.get("ok", false):
		return {"ok": false, "error": "指令被物理核心拒绝 " + str(reply.get("error", "") if reply is Dictionary else "")}
	if app.tape.running:
		app.tape.accepted_input(request, int(reply.tick))
	return {"ok": true}

func _refresh_local_snapshot(slot: int) -> void:
	var raw: String = app.runtime.exchange(JSON.stringify({"op": "observe", "slot": slot}))
	var resp: Variant = JSON.parse_string(raw)
	if resp is Dictionary and bool(resp.get("ok", false)):
		app.packet = raw
		app.frame = resp
		_sync_visuals()

func _sync_visuals() -> void:
	if is_instance_valid(app.flight):
		app.flight.present(app.frame, 0.0, app.packet, false)
	if is_instance_valid(app.hud):
		if is_instance_valid(app.hud.pause_sheet):
			app.hud.pause_sheet.invalidate_readings()
		app.hud.sync(app.frame, 0.0)

func _compact_state_after() -> Dictionary:
	if app.frame.is_empty() or not app.frame.has("state"):
		return {}
	if int(app.frame.own.end) == 6:
		return {"tick": int(app.frame.tick), "hz": int(app.frame.hz), "flight_readings_available": false}
	var s: Dictionary = app.frame.state
	return {
		"tick": int(app.frame.tick),
		"hz": int(app.frame.hz),
		"gear_extension": app.frame.own.get("gear"),
		"surface_positions": _surface_positions(app.frame.own.get("surfaces", [])),
		"control_path": s.get("controlPath"),
		"cas_kmh": roundi(float(s.cas) * 3.6) if s.get("cas")!=null else null,
		"altitude_m": roundi(float(s.altitude)) if s.get("altitude")!=null else null,
		"heading_deg": roundi(float(s.heading)) if s.get("heading")!=null else null,
		"throttle": s.get("throttle"),
		"powered": s.get("powered"),
		"gear_down": s.get("gearDown"),
		"flaps": s.get("flaps"),
		"airbrake": s.get("airbrake"),
		"level_autopilot": s.get("level"),
		"radar": s.get("radar"),
		"armed": s.get("armed"),
		"mode": s.get("mode"),
		"integrity_pct": snappedf(float(s.integrity) * 100.0, 0.1) if s.get("integrity")!=null else null
	}

static func _resolve_named_index(val: Variant, table: Array) -> int:
	if val is int or val is float:
		if float(val) != floorf(float(val)): return -1
		var i := int(val)
		return i if i >= 0 and i < table.size() else -1
	var s := str(val).strip_edges().to_lower()
	if s.is_empty(): return -1
	if s.is_valid_int():
		var i := s.to_int()
		return i if i >= 0 and i < table.size() else -1
	for i in table.size():
		if str(table[i]).to_lower().contains(s) or s.contains(str(table[i]).to_lower()):
			return i
	return -1

func _resolve_runway(val: Variant) -> int:
	if val is int or val is float:
		if float(val) != floorf(float(val)): return -1
		var i := int(val)
		return i if i >= 0 and i < app.fields.size() else -1
	var s := str(val).strip_edges().to_lower()
	if s.is_empty(): return -1
	if s.is_valid_int():
		var i := s.to_int()
		return i if i >= 0 and i < app.fields.size() else -1
	for i in app.fields.size():
		var f: Dictionary = app.fields[i]
		if str(f.get("id", "")).to_lower() == s or str(f.get("name", "")).to_lower().contains(s):
			return i
	return -1

static func _resolve_part(val: Variant) -> int:
	if val is int or val is float:
		if float(val) != floorf(float(val)): return -1
		return int(val)
	var s := str(val).strip_edges().to_lower()
	if s.is_valid_int():
		return s.to_int()
	if PART_ALIASES.has(s):
		return int(PART_ALIASES[s])
	return -1
