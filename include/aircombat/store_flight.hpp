// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <aircombat/flight.hpp>

namespace aircombat {

// Synthetic exercise curves, deliberately separate from published masses.
// Rates are fractions of the initial motor inventory per simulated second.
// A lower rate for the last portion gives a boost and a sustaining phase.
struct MotorFit {
    double fraction,initial_rate,tail_share,tail_rate,smoke,drag_m2;
    double duration() const;
    double transition()const{return initial_rate>0.?(1.-tail_share)/initial_rate:0.;}
    double peak_rate()const;
    double consumption(double t)const;
};
MotorFit motor_fit(Weapon);
inline constexpr double store_exhaust_mps=2065.; // Common no-target exercise scale.
void advance_motor(Effector&,const Air&,double dt);
// Advance a free-fall marker with the exact constant-gravity displacement.
// Call after any change of velocity from the motor or the surrounding air.
inline Geo free_fall(Geo pos,Vec& velocity,double dt){
    const auto travel=velocity*dt-Vec{0.,.5*gravity*dt*dt,0.};
    velocity.y-=dt*gravity;
    return travel.added_to(pos);
}

// Per interval in one moving air parcel. Work on the projectile by the
// moving air is signed. Dissipation in that parcel is non-negative.
struct GunTravel {
    Vec delta{},exit{};
    double drag_j=0.,wind_j=0.;
};
GunTravel gun_travel(const GunType&,Vec velocity,const Air&,double dt);
void travel_round(Effector&,const Mission&,Terrain&,double time,double dt);

struct SightAngles {double azimuth,elevation,offset;};
// Contact and sight are expressed in the observer's body coordinates.
SightAngles sight_angles(Vec local,double yaw,double pitch);
inline constexpr double receiver_edge=.35;
inline constexpr double receiver_scale2=1.-receiver_edge*receiver_edge;

// Samples represent broad-band brightness in the simulated scene. No
// seeker electronics, radar cross sections or measured lock ranges.
StoreSignal observe_store(const World&,const Effector&,const AircraftSlot& carrier,
                          const AircraftSlot& subject);
void sample_receiver(const World&,Effector&,const AircraftSlot& carrier,double ambient_c,double dt);
struct BurstFit {
    double inventory_kg=0.,ring=0.;
    Spread distribution=Spread::uniform;
    double energy_j()const;
};
BurstFit burst_fit(Weapon);
inline double store_air_density(const FlightState& f){
    return f.static_pressure_pa/(287.0529*std::max(150.,273.15+f.static_air_c));
}
inline double store_clearance(double nose){return nose+.32;}
// Outer facing in the loaded material pose, shared with the exhibit.
std::vector<SkinCell> receiver_skin(const Structure&,const FlightState&,double gear);
struct StoreContact {
    FlightSurface surface;
    bool proximity=false;
};
StoreContact store_contact(const std::vector<SkinCell>&,Vec from,Vec to,Vec old_tip,Vec tip,
                           double armed_fraction,bool allow_proximity);
struct RoundLoad {
    RoundKind kind=RoundKind::standard;
    double spent_j=0.;
    ShellStock stock(const GunType&,const SectionMaterial&)const;
};
struct RoundRelease {
    double reserve_j=0.,recoil_j=0.;
    BurstMedium medium{};
    double radial_j()const{return reserve_j-medium.thermal_j;}
};
RoundRelease round_release(const GunType&,RoundKind,Vec axis,double carried_j,double reduced_kg,double density);
struct StoreReaction {
    Passage contact;
    BurstWork burst;
    double kinetic_j=0.,source_j=0.,reach=0.;
    Vec origin{};
    StoreDamage casing{};
    double case_j=0.;
    RoundRelease round{};
};
StoreReaction receive_store(Structure&,const FlightState&,double gear,const std::vector<SkinCell>&,
                            const StoreContact&,Weapon,int gun,Vec direction,Vec relative,
                            double reduced_kg,bool active,const StoreDamage& wear={},RoundLoad load={});
} // namespace aircombat
