// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/lateral_law.hpp>

namespace aircombat {
namespace {
// Fits: lag of the demand, pace at which the loop closes a rate error and a
// bank error, washout of the yaw damper. Batteries carry the change of
// generators without a change of the law.
constexpr double shaping_s=.22,rate_pace=2.,bank_pace=1.2,washout_s=3.,break_s=1.;
}

void LateralControl::watch(const LateralLaw& law,const Air& air,double dt){
    blend_=std::clamp(blend_+(air.airborne?dt/law.to_flight_s:-dt/law.to_ground_s),0.,1.);
    if(blend_<=0.)given_up_=false; // a new flight
    upset_=air.airborne && blend_>=1. && law.lost(air.bank_deg,air.pitch_deg,air.alpha_deg,air.cas_mps,air.mach);
    given_up_|=upset_;
    unfed_s_=air.generators?0.:unfed_s_+dt;
    direct_=given_up_ || unfed_s_>break_s;
}

double LateralControl::roll(const LateralLaw& law,const Air& air,double stick,double dt){
    if(direct_ || blend_<=0.){asked_=bias_=0.;return stick;}
    const bool speeding=air.cas_mps>law.vmo_mps || air.mach>law.mmo;
    asked_+=(law.demand(stick,air.bank_deg,air.stalling,speeding)-asked_)*-std::expm1(-dt/shaping_s);
    const double gain=rate_pace/std::max(.05,air.power),error=asked_-air.bank_rate;
    const double raw=asked_*air.holding+gain*error+bias_;
    // Wheels on the ground hold the bank. Surfaces at the stop add nothing.
    if(air.airborne && !(std::abs(raw)>=1. && raw*error>0.))
        bias_=std::clamp(bias_+gain*bank_pace*error*dt,-1.,1.);
    return std::lerp(stick,std::clamp(raw,-1.,1.),blend_);
}

double LateralControl::yaw(const LateralLaw& law,const Air& air,double damping,double coordination,double dt){
    turning_+=(air.r-turning_)*-std::expm1(-dt/washout_s);
    if(!direct_)return coordination-damping*air.r;
    const double stroke=std::lerp(law.damper,law.damper_flaps,std::clamp(air.flaps/.05,0.,1.));
    return std::clamp(-damping*(air.r-turning_),-stroke,stroke)+(law.coordinated && air.flaps>.05?coordination:0.);
}
} // namespace aircombat
