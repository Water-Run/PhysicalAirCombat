// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode diffuse_burley,specular_disabled;
// Closed crowns keep early depth rejection and need no back faces.
#define CLOSED_CROWNS
#include "res://shaders/woodland.gdshaderinc"
