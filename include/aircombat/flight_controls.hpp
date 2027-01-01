// SPDX-License-Identifier: GPL-3.0-or-later
// What sits between the grip in the pilot's hand and the valve of the
// surface actuator, type by type: linkage ratio, artificial feel, dampers,
// control augmentation, fly-by-wire computer, and the ways a pilot can
// overrule them. Sources and fits are listed in docs/flight-controls.md.
#pragma once
#include <algorithm>
#include <cmath>
#include <string_view>
#include <aircombat/dynamics.hpp>
#include <aircombat/lateral_law.hpp>

namespace aircombat {

enum class ControlPath { mechanical, augmented, wire };
// Spring alone, a linkage arm driven by airspeed, a linkage that keeps stick
// travel per g constant, or a feel force proportional to dynamic pressure.
enum class FeelUnit { spring, arm, constant_travel, pressure };
// Pull harder against the feel, push through a stop or a stick pusher.
enum class Overrule { none, effort, pusher, stop };

struct ControlKit {
    ControlPath path=ControlPath::mechanical;
    FeelUnit feel=FeelUnit::pressure;
    Overrule overrule=Overrule::effort;
    bool wheel=false;        // control wheel instead of a stick
    bool switchable=false;   // the pilot can switch dampers or CAS off
    bool damped=false;       // pitch and yaw rate dampers
    double per_g=17.8;       // N of pull per g at high speed
    double push_share=.5;    // leading-edge-up travel against leading-edge-down
    double least_arm=1.;     // smallest stick-to-surface ratio
    double authority=0.;     // share of surface travel open to the CAS
    double pusher_deg=0.,pusher_n=0.;
    double most_g=0.,least_g=0.,flap_g=0.,overruled_g=0.;
    double prefilter_s=.22;  // lag of the load demand, a fit
    double frame_hz=0.;      // computing cycle, zero for an analogue computer
    bool known=false;        // false: the arrangement itself is an estimate
    bool cables=false;       // the pedals still move the rudder without power
    LateralLaw lateral{};    // rate demand of an airliner
};

// 14 CFR 25.143(d): 50 lbf with one hand and 75 lbf with both for a short
// time. 25.397(c): a stick or wheel system carries at least 100 lbf.
// Lag of arm and grip behind the demand, a fit.
inline constexpr double hand_lag_s=.09;
// A first-order lag after an input that moved evenly from one value to the
// next in h seconds. A link that took the last value for the whole step
// answered half a step early, and a chain of them by the sum.
inline double follow(double state,double from,double to,double h,double tau){
    const double reached=-std::expm1(-h/tau);
    return state+(from-state)*reached+(to-from)*(1.-reached*tau/h);
}
inline constexpr double one_hand_n=222.4,two_hands_n=333.6,hardest_n=444.8;
// Dynamic pressure at 850 km/h indicated, where the MiG-21 linkage reaches
// its small arm. 450 km/h indicated is the end of the large arm.
inline constexpr double arm_slow_mps=125.,arm_fast_mps=236.1,feel_qbar_pa=34140.;

inline ControlKit control_kit(const Airframe& a){
    using enum ControlPath;
    using enum FeelUnit;
    const auto id=a.id;
    const double limit_g=a.limit_g;
    ControlKit k;
    // A hard one-handed pull reaches about the limit load, within the
    // 21 to 56 lbf over (n-1) usually quoted for a centre stick.
    k.per_g=200./(limit_g-1.);
    if(a.role!=Role::fighter){
        // Both hands on the wheel reach a little more than the limit load of
        // the lightest aircraft. A full one needs more pull for the same g.
        k.wheel=true;k.push_share=.8;
        k.per_g=300./std::max(.5,limit_g-1.)*(1.+.7*a.fuel_capacity_kg/a.dry_mass);
    }
    const double usual=k.per_g;
    if(id=="F-15C"){
        k={.path=augmented,.feel=constant_travel,.switchable=true,.per_g=17.8,
           .least_arm=1./6.,.authority=.345,.known=true};
    }else if(id=="F-20"){
        k={.path=augmented,.feel=constant_travel,.switchable=true,.per_g=17.8,
           .least_arm=1./6.,.authority=.345,.known=true};
    }else if(id=="F-5E" || id=="F-5A"){
        k={.feel=spring,.switchable=true,.damped=true,.per_g=usual,.push_share=5./17.,.known=true};
    }else if(id=="MiG-29A"){
        k={.feel=arm,.overrule=Overrule::pusher,.switchable=true,.damped=true,
           .per_g=usual,.least_arm=.5,.pusher_deg=26.,.pusher_n=166.7,.known=true};
    }else if(id=="J-7G"){
        k={.feel=arm,.per_g=usual,.push_share=7.5/15.7,.least_arm=.5,.known=true};
    }else if(id=="J-8I" || id=="J-12" || id=="Su-15TM"){
        k={.feel=arm,.per_g=usual,.least_arm=.5};
    }else if(id=="Mirage-2000-5"){
        k={.path=wire,.overrule=Overrule::stop,.most_g=8.5,.least_g=-3.2,.overruled_g=10.6,.known=true};
    }else if(id=="F-CK-1A" || id=="J-10A"){
        k={.path=wire,.overrule=Overrule::none,.most_g=limit_g,.least_g=-3.,.frame_hz=80.,.known=true};
    }else if(id=="A320-214" || id=="A340-313" || id=="A380-841"){
        k={.path=wire,.overrule=Overrule::none,.most_g=2.5,.least_g=-1.,.flap_g=2.,.frame_hz=40.,.known=id!="A380-841"};
        constexpr double knot=.514444,radian=.017453292519943295;
        auto& law=k.lateral;
        law.rate=15.*radian;
        if(id=="A320-214"){
            k.cables=true;
            law.fast=40.;law.vmo_mps=350.*knot;law.mmo=.82;
            law.upset={.alpha_up=40.,.alpha_down=-90.,.slow_mps=70.*knot,.fast_mps=440.*knot,.mach=.91};
            law.damper=law.damper_flaps=5./25.;
            law.gear_direct=true;
        }else if(id=="A340-313"){
            k.cables=true;
            law.vmo_mps=330.*knot;law.mmo=.86;
            law.upset={.slow_mps=60.*knot,.fast_mps=440.*knot,.mach=.96};
            law.damper=4./31.6;law.damper_flaps=15./31.6;
            law.coordinated=true;
        }else{
            // No manual of the A380 was found. The law of the A340 with the
            // speed limits usually quoted.
            law.vmo_mps=340.*knot;law.mmo=.89;
            law.upset={.slow_mps=60.*knot,.fast_mps=440.*knot,.mach=.96};
            law.damper=4./31.6;law.damper_flaps=15./31.6;
            law.coordinated=true;
        }
    }
    return k;
}

struct ControlColumn {
    double position=0.;  // stick travel after the feel force, -1 to 1
    double output=0.;    // share of surface travel passed on by the linkage
    double arm=1.;       // stick-to-surface ratio now
    double force_n=0.;   // pull on the grip, negative for a push
    bool yielded=false;  // the hand gives way before the demand is reached
};

// `gain` is the load in g that the whole surface travel gives at
// feel_qbar_pa. `wish` is how far the pilot means to move the grip.
inline ControlColumn move_column(const ControlKit& kit,double gain,double wish,double cas_mps,
                                 double qbar_pa,double alpha_deg,double pitch_rate,bool harder){
    ControlColumn c;
    const double load=std::max(.5,gain*qbar_pa/feel_qbar_pa);
    double stiffness=kit.per_g*gain;
    switch(kit.feel){
    case FeelUnit::spring: break;
    case FeelUnit::arm:
        c.arm=std::lerp(1.,kit.least_arm,std::clamp((cas_mps-arm_slow_mps)/(arm_fast_mps-arm_slow_mps),0.,1.));
        stiffness*=kit.least_arm*kit.least_arm/c.arm;
        break;
    case FeelUnit::constant_travel:
        c.arm=std::clamp(9./load,kit.least_arm,1.);
        stiffness=kit.per_g*9.;
        break;
    case FeelUnit::pressure: stiffness=kit.per_g*load; break;
    }
    // A feel unit keeps a centring force at any speed.
    stiffness=std::max(stiffness,40.);
    const double strength=harder?hardest_n:kit.wheel?two_hands_n:one_hand_n;
    const double push=kit.pusher_n>0.?
        kit.pusher_n*std::clamp(alpha_deg+14.*pitch_rate-kit.pusher_deg+2.,0.,3.)/3.:0.;
    // The pusher adds to the spring. A hand that only holds its old pull is
    // moved by it, a hand that means to overrule it pulls against both.
    const double most=(strength-push)/stiffness,least=-(strength+push)/stiffness;
    const double aim=harder?wish:wish-push/stiffness;
    c.position=std::clamp(std::clamp(aim,least,most),-1.,1.);
    c.yielded=std::abs(c.position-wish)>.02;
    c.force_n=c.position*stiffness+push;
    c.output=c.position*c.arm*(c.position<0.?kit.push_share:1.);
    return c;
}

} // namespace aircombat
