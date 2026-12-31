# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## The catalogue offers the player only released cockpits. Checks of the
## other finished cockpits open them here, for this process only.
const REGISTRY=preload("res://components/registry.gd")

static func unlock()->void:
    REGISTRY.ready()
    for row:Dictionary in REGISTRY.table.values():
        if row.kind==REGISTRY.AIRCRAFT and ResourceLoader.exists("res://generated/%s.pit.scn"%row.id):row.seat="pilot"
