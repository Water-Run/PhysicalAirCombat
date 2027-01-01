// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/ailerons.hpp>
#include <aircombat/spoilers.hpp>
#include <algorithm>
#include <cmath>
#include <numbers>

namespace aircombat {
namespace {
#include "aircraft/ailerons.inc"
constexpr double shared_travel=.391; // types without a figure of their own
}

const AileronSet* ailerons(std::string_view id){
    for(const auto& fit:aileron_sets)if(fit.id==id)return &fit.data;
    return nullptr;
}

AileronBank::AileronBank(const Airframe& a){
    const auto& plan=a.plan;
    if(const auto* fit=ailerons(a.id))set_=*fit;
    else if(!plan.fixed_tip)set_.count=1;
    const double area=a.area_m2,tip=plan.ribs[plan.count-1].span;
    const double slope=(plan.lift(4.)-plan.lift(-4.))/(8.*radians);
    for(int i=0;i<set_.count;++i){
        auto& s=set_.segment[i];
        auto& p=segment_[i];
        const bool outline=s.outer<=0.;
        if(outline){
            s.inner=plan.aileron_from();
            s.outer=plan.aileron_end_m>0.?plan.aileron_end_m:tip;
            s.hinge=plan.hinge;
        }
        if(s.up<=0.)s.up=s.down=shared_travel;
        p.outboard=outline || .5*(s.inner+s.outer)>=plan.seam();
        // Thin-airfoil flap effectiveness, reduced for the extra induced
        // incidence of the first antisymmetric span mode on a finite wing.
        const double theta=std::acos(std::clamp(1.-2.*s.hinge,-1.,1.));
        const double flap_gain=1.-(theta-std::sin(theta))/std::numbers::pi;
        p.effect=flap_gain/(1.+slope/(std::numbers::pi*(a.span_m*a.span_m/area)));
        for(int k=0;k<lift_strips;++k){
            const double x=strip_edge(plan,k),y=strip_edge(plan,k+1);
            p.cover[k]=outline?plan.aileron_share(x,y):saturate((std::min(y,s.outer)-std::max(x,s.inner))/(y-x));
            const double chord=(1.-s.hinge)*plan.at(.5*(x+y)).chord();
            p.volume+=(y-x)*p.cover[k]*chord*chord;
        }
        p.torque=set_.hold>0.?set_.hold*.84*p.volume*std::sin(std::max(s.up,s.down)):
            area*.028*plan.mean_chord*.177*(a.limit_g<4.?2510.:5120.);
    }
}

int AileronBank::at(double span)const{
    for(int i=0;i<set_.count;++i)if(span>=set_.segment[i].inner && span<set_.segment[i].outer)return i;
    return -1;
}

double AileronBank::travel(double stick)const{
    if(!set_.points)return stick;
    const double x=std::abs(stick);
    double from=0.,have=0.;
    for(int i=0;i<set_.points;++i){
        const auto [at,share]=set_.gearing[i];
        if(x<=at)return std::copysign(std::lerp(have,share,(x-from)/(at-from)),stick);
        from=at;have=share;
    }
    return std::copysign(have,stick);
}
} // namespace aircombat
