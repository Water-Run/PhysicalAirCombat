# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Direct light of the sun and the moon in clear air, in linear RGB and as part of
## that at the zenith. Molecules thin out over 8 km and aerosol over 1.6 km, so a low
## beam runs much longer through the aerosol: 79 times the depth at the zenith at the
## horizon, and 35 times for molecules. Both masses have the form of Kasten & Young
## (1989), fitted to the integral along the ray. Optical depths are broad-band fits.
## tools/low_sun.py has the integrals behind all numbers here.
const MOLECULES:=Vector3(.047,.092,.192)
const AEROSOL:=Vector3(.036,.044,.056)
## Half the width of the solar disc, as a sine.
const DISC:=.00465

static func air_mass(elevation_sine:float)->Vector2:
    var s:=clampf(elevation_sine,0.,1.)
    var degrees:=rad_to_deg(asin(s))
    return Vector2(1./(s+1.2819*pow(7.95+degrees,-1.84)),1./(s+.10896*pow(3.4+degrees,-1.76)))

## Air mass of a beam less that at the zenith, for both layers.
static func extra_mass(elevation_sine:float)->Vector2:
    return (air_mass(elevation_sine)-Vector2.ONE).max(Vector2.ZERO)

static func transmission(elevation_sine:float,height_m:float)->Vector3:
    var mass:=extra_mass(elevation_sine)
    var altitude:=maxf(0.,height_m)
    var depth:=MOLECULES*mass.x*exp(-altitude/8000.)+AEROSOL*mass.y*exp(-altitude/1600.)
    return Vector3(exp(-depth.x),exp(-depth.y),exp(-depth.z))

## Share of the solar disc above the horizon.
static func disc(elevation_sine:float)->float:
    var u:=clampf(elevation_sine/DISC,-1.,1.)
    return .5+(u*sqrt(1.-u*u)+asin(u))/PI

## The sky is drawn for an eye that adapts. At sunset it is half as bright as at noon,
## in truth a sixth. The sun has to gain as much, or the ratio of both is lost. This
## is the drawn sky as a multiple of the real one, over the same at noon and height.
static func low_exposure(elevation_sine:float)->float:
    return 2.65*pow(1.+maxf(0.,elevation_sine)/.09,-2.1)
static func exposure(elevation_sine:float,height_m:float)->float:
    return 1.+low_exposure(elevation_sine)*exp(-maxf(0.,height_m)/2300.)
