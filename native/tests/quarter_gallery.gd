# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/bridge_gallery.gd"
## Keep the actual flight view and its mirror case across grouped lots.
func run()->void:
    var args:=OS.get_cmdline_user_args()
    tag=args[1] if args.size()>1 else "housing"
    if not tag.is_valid_filename() or tag in [".",".."]:quit(3);return
    base+=tag+"/"
    DirAccess.make_dir_recursive_absolute(base)
    scene.size=Vector2i(1072,626)
    camera.near=.091
    await shot("west",[26.11092,119.2805,27.],162.,35.,375.,59.,52,20.71)
    await shot("day",[26.11092,119.2805,27.],162.,35.,375.,59.,11,13.5)
    await shot("wufeng",[26.1152422,119.2801724,37.],31.,39.,436.,58.,12,14.)
    await shot("park",[26.016814,119.213901,24.],178.,41.,612.,56.,26,14.25)
    await shot("county",[25.851204,118.933583,73.],141.,38.,517.,54.,32,14.25)
    await shot("xiamen",[24.495603,118.158095,29.],65.,34.,567.,50.,42,14.25)
    await shot("gaoqi",[24.534599,118.114998,10.],52.,16.,876.,55.,24,14.25)
    await shot("kaohsiung",[22.851117,120.276251,30.],79.,40.,574.,56.,42,14.25)
    quit(1 if had_error else 0)
