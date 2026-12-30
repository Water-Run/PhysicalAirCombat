# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Single inventory for the panel editor and physical input binding table.
## Entries are [title, initial key, icon, design size, normalized anchor].
const ITEMS:={
    "meter_a":["自选仪表 A","","activity",Vector2(172,172),Vector2(0,.08)],
    "meter_b":["自选仪表 B","","activity",Vector2(172,172),Vector2(1,.08)],
    "meter_c":["自选仪表 C","","activity",Vector2(172,172),Vector2(1,.9)],
    "meter_d":["自选仪表 D","","activity",Vector2(172,172),Vector2(0,.9)],
    "sim_rate":["模拟倍率","","activity",Vector2(250,75),Vector2(.5,0.)],
    "axes":["操纵轴","Alt+X","game--console",Vector2(231,176),Vector2(0,1)],
    "view_strip":["飞行数据条","Ctrl+Shift+I","analytics",Vector2(0,70),Vector2(.5,1)],
    "fps":["性能监视器","Alt+Shift+F","chart--line",Vector2(354,197),Vector2(1,0)],
    "readings":["基本仪表","","compass",Vector2(284,152),Vector2(0,0)],
    "crew_status":["结构与机组","","pilot",Vector2(284,152),Vector2(0,1)],
    "motors":["发动机","","power",Vector2(284,152),Vector2(1,1)],
    "position_info":["位置与航向","","location",Vector2(284,152),Vector2(0,.5)],
    "aero_info":["气动与过载","","windy",Vector2(284,152),Vector2(1,.5)],
    "supply":["能源与液压","","layers",Vector2(284,152),Vector2(1,1)],
    "alerts":["系统状态","","warning--alt",Vector2(332,156),Vector2(0,.30)],
    "attitude":["姿态仪","","compass",Vector2(188,192),Vector2(0,1)],
    "combat_stores":["武器与保险","","layers",Vector2(300,295),Vector2(0,.19)],
    "combat_health":["过载与损伤","","activity",Vector2(300,199),Vector2(1,1)],
    "combat_tracks":["跟踪与锁定","","connection-signal",Vector2(300,295),Vector2(1,.19)],
    "avionics":["航电与挂载","","connection-signal",Vector2(284,152),Vector2(1,1)],
    "landing_info":["进近与起落架","","plane",Vector2(284,152),Vector2(0,0)],
}
const COMMANDS:={
    "flight_layout":["切换界面面板","Tab"],
    "edit_apps":["编辑飞行小程序","Ctrl+Shift+U"],
    "inspection":["切换机体显示","Slash"],
    "toggle_labels":["目标标记","Ctrl+L"],
    "hide_ui":["辅助界面","Shift+I"],
    "panel":["控制面板","Backslash"],
    "map":["航图","Ctrl+M"]
}
const LAYOUTS:=[
    ["默认",[]],["基础飞行",["readings","view_strip"]],
    ["战斗",["combat_stores","combat_tracks","attitude","combat_health"]],
    ["操纵",["axes","aero_info","view_strip"]],["机体",["crew_status","supply","alerts"]],
    ["动力",["motors","aero_info"]],["导航",["position_info","view_strip"]],
    ["性能",["fps","view_strip"]],["试验",["axes","sim_rate","readings","motors","fps","aero_info"]],
    ["纯景",[]],["起降",["landing_info","motors","view_strip"]]
]

static func register(base:Dictionary,bindings:bool)->Dictionary:
    for group in [ITEMS,COMMANDS]:
        for key in group:
            var preset:Array=group[key]
            base[key]=([] if preset[1]=="" else [preset[1]]) if bindings else preset[0]
    return base
