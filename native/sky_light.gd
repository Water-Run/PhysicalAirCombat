# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Relative direct-beam RGB in linear space, normalized at the zenith.
## Kasten & Young (1989) air mass with exponential molecular / aerosol
## columns. Heights and broad-band optical depths are simulation fits.
static func transmission(elevation_sine:float,height_m:float)->Vector3:
    var s:=clampf(elevation_sine,0.,1.)
    var mass:=1./(s+.50572*pow(6.07995+rad_to_deg(asin(s)),-1.6364))
    var altitude:=maxf(0.,height_m)
    var depth:=Vector3(.047,.092,.192)*exp(-altitude/8000.)+Vector3(.036,.044,.056)*exp(-altitude/1600.)
    depth*=maxf(0.,mass-1.)
    return Vector3(exp(-depth.x),exp(-depth.y),exp(-depth.z))
