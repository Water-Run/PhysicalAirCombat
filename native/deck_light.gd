# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Daylight that comes through a closed layer of cloud, by its optical thickness.
## Water droplets scatter and hardly absorb. What is lost goes back up. Of light from
## all sides the layer passes 1/(1+.13 tau) in the two-stream approximation, where
## .13 is sqrt(3)/2 times 1-.85, the asymmetry of droplets (cf. Lacis & Hansen 1974).
## Nothing here is fitted. tau is that of the drawn cloud, from the extinction in
## cloud_march.gdshader, the mean over the height of the profile in
## cloud_field.gdshaderinc, and the thickness and cover of the weather map.
## received_light.gdshaderinc has the same for the places on the ground.
const LOSS:=.13
## Extinction per metre and unit of humidity of full cloud, times the mean profile.
const EXTINCTION:=.0063*.79
## The colours of a grey sky and the light left of the sun below it were drawn for the
## overcast preset, humidity 1.31. The closed parts are 1070 m thick there, by the
## median (tests/deck_light.gd).
const DRAWN:=1.+LOSS*EXTINCTION*1.31*1070.

static func per_metre(humidity:float)->float:
    return LOSS*EXTINCTION*humidity

## Cell of the weather map and the part of its layer above the eye. Light below the
## layer over that below the overcast of the preset.
static func passed(cell:Color,cover:float,overhead:float,humidity:float)->float:
    var thickness:=maxf(80.,cell.g*15300.-cell.r*5100.)
    return DRAWN/(1.+per_metre(humidity)*cover*overhead*thickness)
