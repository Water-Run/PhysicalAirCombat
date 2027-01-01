// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <aircombat/store_flight.hpp>

namespace aircombat {
// Normalised teaching groups shared with the cutaway. They describe the
// simulation, not a measured internal arrangement. Axial coordinates are
// fractions of the displayed length, radii fractions of the model waist.
struct StoreUnit {double start,stop,radius;};
inline constexpr std::array<StoreUnit,StoreDamage::count> store_units{{
    {.103,.250,.68},{.260,.394,.64},{.404,.534,.71},{.545,.628,.75},{.640,.940,.79}
}};

// The original independent scene supplies all sections. Interval zero is
// the shell, positive intervals are individual double-bevelled plates.
const std::vector<SkinCell>& store_skin(Weapon);
Frame store_frame(const Effector&);
Motion store_motion(const Effector&);
void integrate_store_spin(Effector&,double dt);
struct StoreImpact {
    double incident_j=0.,work_j=0.,residual_j=0.;
    double depth_m=0.;
    Vec impulse{};
    int plate=0;
    bool stopped=false;
    double shell_j=0.,carry_j=0.,burst_j=0.,air_j=0.,escaped_j=0.,heat_j=0.,travel_s=0.,open_s=0.;
    Vec origin{},emitted{},transferred{},departed{};
    RoundRelease release{};
    TransferWindow transfer{};
};
StoreImpact cross_store(Effector& round,Effector& article,const SectionMaterial&,
                        const FlightSurface& site,double radius,double air_density=0.);
struct AirframeEncounter {
    Vec axis{},tip{};
    double nose=0.,armed=2.;
    FlightSurface first{};
    AircraftSlot* target=nullptr;
    bool nearby=false;
    std::vector<SkinCell>* target_skin=nullptr;
};
AirframeEncounter airframe_encounter(World&,Effector&,Geo prior,double birth,
                                    std::vector<std::vector<SkinCell>>& posed);
// Separating geometry is expressed about the suspension datum. A
// fragment carries its own origin, half-span and original clipping limits.
struct StoreSlice {
    Vec offset{},half{};
    double mass=0.,lo=0.,hi=0.;
};
std::array<StoreSlice,2> cut_store(Weapon,double mass,double cut,double centroid_z=0.);
double module_station(Weapon);
BurstMedium burst_medium(Weapon,double density);
void split_store(World&,const Motion&,int owner,int rail,Weapon,const StoreDamage&,
                 double fraction,double remaining_s=0.);
} // namespace aircombat
