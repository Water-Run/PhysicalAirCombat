// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode cull_disabled,diffuse_burley,specular_schlick_ggx;

#define LANDMARK_OVERLAP
instance uniform vec2 lod_mix;
#include "res://shaders/landmark_surface.gdshaderinc"
