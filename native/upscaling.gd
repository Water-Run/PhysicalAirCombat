# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Scale only the flight viewport's 3D buffer. Cockpit displays and the
## HUD have their own resolution. Leave supersampling and native TAA alone.
const MODES:=["双线性","FSR 1.0","FSR 2.2"]

static func mode(choice:int,scale:float,renderer:String)->Viewport.Scaling3DMode:
    if renderer=="forward_plus" and scale<1.:
        if choice==2:return Viewport.SCALING_3D_MODE_FSR2
        if choice==1:return Viewport.SCALING_3D_MODE_FSR
    return Viewport.SCALING_3D_MODE_BILINEAR

static func apply(view:Viewport,preferences:Dictionary,quality:int)->void:
    var scale:=clampf(float(preferences.get("resolution",1.)),.55,1.25)
    var method:=mode(int(preferences.get("upscaler",0)),scale,RenderingServer.get_current_rendering_method())
    var taa:=quality>0 and bool(preferences.get("taa",true)) and method!=Viewport.SCALING_3D_MODE_FSR2
    # Leave FSR before supersampling. Do not reset
    # temporal history when an unrelated setting (e.g. volume) changes.
    if scale>=1. and view.scaling_3d_mode!=method:view.scaling_3d_mode=method
    if not is_equal_approx(view.scaling_3d_scale,scale):view.scaling_3d_scale=scale
    if view.use_taa!=taa:view.use_taa=taa
    if view.scaling_3d_mode!=method:view.scaling_3d_mode=method
