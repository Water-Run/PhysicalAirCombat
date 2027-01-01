// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <aircombat/store_body.hpp>

namespace aircombat {
// Optical and thermal proxies for the simulation's already paid exhaust.
// axis points out of the aft face in world coordinates.
struct Jet {
    Vec axis{};
    double depth=0.,width=0.,particles=0.,mist=0.,watts=0.;
};
Jet exhaust_jet(const Effector&,const Air&);
Vec inlet_mouth(const Airframe&,const Structure&,int side);
struct JetReceipt {double incident=0.,skin=0.,ingested=0.;};
// First surface visible to the jet, in receiving body coordinates.
JetReceipt expose_jet(Structure&,const std::vector<SkinCell>&,const Jet&,Vec exit,double seconds,
                      Systems* systems=nullptr,const FlightState* flight=nullptr);
void heat_nearby(World&,Effector&,Geo origin,double fraction,double seconds,std::vector<std::vector<SkinCell>>& posed);
double tracer_light(const Effector&);
// A wall and a floor compete in the same interval as the airframes.
SurfaceStrike strike_at(const Mission&,Terrain&,const FlightSurface&,Geo,double at,Vec velocity,double kg);
void open_casing(StoreReaction&,Weapon,const StoreDamage&,const SectionMaterial&);
} // namespace aircombat
