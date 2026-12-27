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
    Vec point(Vec p,double compression=0.)const{
        Vec a=p-pivot-upright_link;
        a.y+=shortening+compression;
        const double y=a.y*std::cos(roll)+a.x*std::sin(roll);
        return pivot+upright_link+Vec{a.x*std::cos(roll)-a.y*std::sin(roll),
                         y*std::cos(pitch)-a.z*std::sin(pitch),
                         a.z*std::cos(pitch)+y*std::sin(pitch)};
    }
    std::array<double,7> angles()const{return {pitch,roll,swivel,shortening,door,leaves,exposed};}
};

inline double gear_duration(const Airframe& spec,bool extending) {
    if(spec.id=="MiG-29A")return extending?7.5:9.5;
    return spec.gear_seconds;
}
inline double gear_wheel_radius(const Airframe& spec,int i){
    if(const auto* leg=gear_leg(spec.id,i))return leg->radius;
    const bool mig=spec.id=="MiG-29A";
    return i==0?(mig?.276:.228):(mig?.406:.33);
}
inline GearPose gear_pose(const Airframe& spec,int i,double travel){
    if(const auto* leg=gear_leg(spec.id,i)){
        const auto ramp=[](double t){ t=saturate(t);return t*t*(3.-2.*t); };
        const double folded=1.-ramp((travel-.105)/.796);
        const double doors=ramp(travel/.104);
        const double leaves=doors*ramp((1.-travel)/.143);
        return {leg->pitch*folded,leg->roll*folded+leg->roll_sine*std::sin(folded*std::numbers::pi),
                leg->swivel*ramp((folded-.08)/.74),leg->shorten*ramp((folded-.055)/.82),
                leg->door*doors,leg->leaves*leaves,std::cos(folded*std::numbers::pi*.5),leg->pivot,leg->upright_link};
    }
    // Auxiliary legs exist only in the table; without data they stay stowed.
    if(i>2)return {};
    const bool nose=!i,mig=spec.id=="MiG-29A";
    const bool f20=spec.id=="F-20",f5a=spec.id=="F-5A";
    const double side=nose?0.:i==1?-1.:1.;
    const auto ramp=[](double t){ t=saturate(t);return t*t*(3.-2.*t); };
    const double folded=1.-ramp((travel-.105)/.796);
    const double doors=ramp(travel/.104);
    const double leaves=doors*ramp((1.-travel)/.143);
    const double swivel=mig&&!nose?side*1.57079632679*ramp((folded-.08)/.74):0.;
    const double shortened=mig&&nose?.36*ramp((folded-.055)/.82):0.;
    const double pitch=nose?(mig?-1.55:1.84):mig?1.45:.06;
    const double offset=(mig||f20||f5a)?0.:nose?.228*.56*.69:side*.33*.68*.64;
    const Vec pivot{nose?-offset:side*(spec.main_y_m+(mig?-.045:f20?-.08:f5a?-.06:.015)),
                    mig?(nose?.23:-.048):nose?-.395:(f20?-.28:f5a?-.22:-.23),
                    nose?spec.nose_x_m-.11:spec.main_x_m+(mig?.21:.066)};
    // Main trunnions sweep around the outside of the intake before the
    // rotating wheel enters the bay. Doors clear the tyre before it moves.
    const double roll=nose?0.:mig?side*(.305*std::sin(folded*std::numbers::pi)-.049*folded):-side*folded*(f20?1.56:1.58);
    return {pitch*folded,roll,swivel,shortened,
            (nose?-1.:side)*1.46*doors,1.51*leaves,std::cos(folded*std::numbers::pi*.5),pivot};
}
} // namespace aircombat
