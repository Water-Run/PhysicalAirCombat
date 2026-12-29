// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <aircombat/dynamics.hpp>
#include <string_view>

namespace aircombat {
#include "../../src/aircraft/gear.inc"
// Angles in body coordinates. These are a fitted linkage path, not
// engineering drawings. Travel includes unlocking and door lead/lag.
struct GearPose {
    double pitch,roll,swivel,shortening,door,leaves,exposed;
    Vec pivot;
    Vec upright_link{};
    double bogie_pitch{};
    Vec point(Vec p,double compression=0.)const{
        Vec a=p-pivot-upright_link;
        a.y+=shortening+compression;
        const double y=a.y*std::cos(roll)+a.x*std::sin(roll);
        return pivot+upright_link+Vec{a.x*std::cos(roll)-a.y*std::sin(roll),
                         y*std::cos(pitch)-a.z*std::sin(pitch),
                         a.z*std::cos(pitch)+y*std::sin(pitch)};
    }
    std::array<double,7> angles()const{return {pitch,roll,swivel,shortening,door,leaves,exposed};}
    // Wheel centres rotate as a rigid beam about the journal, not as
    // three points attached to the same moving strut.
    Vec axle(const GearLegData& leg,int row)const{
        const double half=.5*(leg.axles-1)*leg.axle_spacing;
        const double z=row*leg.axle_spacing-half;
        const double sine=std::sin(bogie_pitch),cosine=std::cos(bogie_pitch);
        return leg.axle+Vec{0.,leg.journal_height*(1.-cosine)-z*sine,
                            half-leg.journal_height*sine+z*cosine};
    }
};

inline double gear_duration(const Airframe& spec,bool extending) {
    if(spec.id=="MiG-29A")return extending?7.5:9.5;
    return spec.gear_seconds;
}
inline double gear_wheel_radius(const Airframe& spec,int i){
    if(const auto* leg=gear_leg(spec.id,i))return leg->radius;
    return i==0?.228:.33;
}
inline bool strut_instrumented(const Airframe& spec){
    // Gear generation requires a full set of pressure-bearing legs.
    // A tricycle with one wheel per leg can have the same channels as a truck.
    const auto* first=gear_leg(spec.id,0);
    return first && first->stroke>0.;
}
inline int tyre_count(const Airframe& spec,int index){
    const auto* leg=gear_leg(spec.id,index);
    return leg && leg->support.active()?leg->transverse_count*leg->axles:1;
}
inline int brake_channel(const Airframe& spec,int index){
    const auto* leg=gear_leg(spec.id,index);
    return leg && leg->support.active()?leg->support.brake:index==1?0:index==2?1:-1;
}
inline double tyre_offset(const GearLegData& leg,int tyre){
    if(leg.transverse_count==4)return (tyre<2?-1.:1.)*
        (.5*leg.centre_spacing+((tyre==0 || tyre==3)?leg.spacing:0.));
    return (tyre-.5*(leg.transverse_count-1))*leg.spacing;
}
inline GearPose gear_pose(const Airframe& spec,int i,double travel,double compression=0.){
    if(const auto* leg=gear_leg(spec.id,i)){
        const auto ramp=[](double t){ t=saturate(t);return t*t*(3.-2.*t); };
        const double folded=1.-ramp((travel-.105)/.796);
        const double doors=ramp(travel/.104);
        // An offset clevis delays only the inside panel. The wheel
        // remains locked until both lips have passed one another.
        const double lead=leg->leaf_start;
        const double leaves=ramp((travel-lead)/(.104-lead))*ramp((1.-travel)/.143);
        // A compound link can swing clear of the duct before it draws the
        // tyre inward. Every axis is a function of the same measured stroke.
        const double reach=std::sin(folded*std::numbers::pi);
        // A lightly loaded two-axle truck hangs rear-low. Close its
        // trimmer stroke with the measured leg compression and remove
        // trailing pitch before the truck enters the wheel well.
        const double free_stroke=.5*(leg->axles-1)*leg->axle_spacing*std::abs(std::sin(leg->trail_pitch));
        const double trail=free_stroke>0.?leg->trail_pitch*ramp((travel-.8)/.105)*
            (1.-ramp(compression/free_stroke)):0.;
        const double tuck=leg->roll_start>0.?ramp((folded-leg->roll_start)/(1.-leg->roll_start)):folded;
        return {leg->pitch*folded+leg->pitch_sine*reach,leg->roll*tuck+leg->roll_sine*reach,
                leg->swivel*ramp((folded-.08)/.74),leg->shorten*ramp((folded-.055)/.82),
                leg->door*doors,leg->leaves*leaves,std::cos(folded*std::numbers::pi*.5),leg->pivot,leg->upright_link,
                trail+leg->bogie_pitch*ramp((folded-leg->pitch_start)/(leg->pitch_end-leg->pitch_start))};
    }
    // An auxiliary leg with no geometry stays stowed.
    if(i>2)return {};
    const bool nose=!i;
    const bool f20=spec.id=="F-20",f5a=spec.id=="F-5A";
    const double side=nose?0.:i==1?-1.:1.;
    const auto ramp=[](double t){ t=saturate(t);return t*t*(3.-2.*t); };
    const double folded=1.-ramp((travel-.105)/.796);
    const double doors=ramp(travel/.104);
    const double leaves=doors*ramp((1.-travel)/.143);
    const double pitch=nose?1.84:.06;
    const double offset=(f20||f5a)?0.:nose?.228*.56*.69:side*.33*.68*.64;
    const Vec pivot{nose?-offset:side*(spec.main_y_m+(f20?-.08:f5a?-.06:.015)),
                    nose?-.395:(f20?-.28:f5a?-.22:-.23),
                    nose?spec.nose_x_m-.11:spec.main_x_m+.066};
    const double roll=nose?0.:-side*folded*(f20?1.56:1.58);
    return {pitch*folded,roll,0.,0.,
            (nose?-1.:side)*1.46*doors,1.51*leaves,std::cos(folded*std::numbers::pi*.5),pivot};
}
} // namespace aircombat
