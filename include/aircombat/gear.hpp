// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <aircombat/dynamics.hpp>

namespace aircombat {
// Angles in body coordinates. These are a fitted linkage path, not
// engineering drawings. Travel includes unlocking and door lead/lag.
struct GearPose {
    double pitch,roll,swivel,shortening,door,leaves,exposed;
    Vec pivot;
    Vec point(Vec p,double compression=0.)const{
        Vec a=p-pivot;
        a.y+=shortening+compression;
        const double y=a.y*std::cos(roll)+a.x*std::sin(roll);
        return pivot+Vec{a.x*std::cos(roll)-a.y*std::sin(roll),
                         y*std::cos(pitch)-a.z*std::sin(pitch),
                         a.z*std::cos(pitch)+y*std::sin(pitch)};
    }
    std::array<double,7> angles()const{return {pitch,roll,swivel,shortening,door,leaves,exposed};}
};

inline double gear_duration(const Airframe& spec,bool extending) {
    if(spec.id=="MiG-29A")return extending?7.5:9.5;
    return spec.gear_seconds;
}
inline GearPose gear_pose(const Airframe& spec,int i,double travel){
    const bool nose=!i,mig=spec.id=="MiG-29A";
    const double side=nose?0.:i==1?-1.:1.;
    const auto ramp=[](double t){ t=saturate(t);return t*t*(3.-2.*t); };
    const double folded=1.-ramp((travel-.105)/.796);
    const double doors=ramp(travel/.154);
    const double leaves=doors*ramp((1.-travel)/.143);
    const double swivel=mig&&!nose?side*1.57079632679*ramp((folded-.065)/.85):0.;
    const double shortened=mig&&nose?.36*ramp((folded-.055)/.82):0.;
    const double pitch=nose?(mig?-1.55:1.53):mig?1.54:.28;
    const double offset=nose?(mig?0.:.088):side*(mig?.177:.144);
    const Vec pivot{nose?-offset:side*(spec.main_y_m-(mig?.32:.45))-offset,
                    mig?(nose?.23:.046):(nose?-.395:-.23),
                    nose?spec.nose_x_m-.11:spec.main_x_m+.21};
    return {pitch*folded,nose||mig?0.:-side*folded*1.4,swivel,shortened,
            (nose?1.:-side)*1.33*doors,1.41*leaves,std::cos(folded*std::numbers::pi*.5),pivot};
}
} // namespace aircombat
