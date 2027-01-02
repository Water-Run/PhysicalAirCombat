// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/spoilers.hpp>
#include <algorithm>
#include <cmath>

namespace aircombat {
namespace {
#include "aircraft/spoilers.inc"
constexpr double half_right=.70710678118654752; // sine of 45 degrees
// Largest dynamic pressure at which the drives hold 45 degrees. The panels of
// the 747 blow back from there (NASA CR-114494, page 9.3-5). No figure was
// found for a fighter, the value is that of the MiG-29 speed brake.
constexpr double hold_large=13700.,hold_fighter=47270.;
}

const SpoilerSet& spoilers(std::string_view id){
    static constexpr SpoilerSet none{};
    for(const auto& fit:spoiler_sets)if(fit.id==id)return fit.data;
    return none;
}

double tail_differential(const Airframe& spec){
    if(const double angle=spoilers(spec.id).tail_roll;angle>0.)return angle;
    return elevator_stop*(spec.id=="Su-15TM"?.158:spec.twin_fin && spec.role!=Role::transport?.207:0.);
}

double SpoilerSet::demand(int i,double drop,double lever,bool ground,double sweep,bool direct)const{
    const auto& p=panel[i];
    const double share=saturate((std::abs(drop)-onset)/(full-onset));
    const double brake=saturate(lever)*(ground?std::max(p.ground,p.brake):p.brake);
    const double roll=direct && !p.direct?0.:share*p.roll,limit=std::max(p.most(),1.e-9);
    double angle=0.;
    if(roll_first){
        // The pair gives up part of the brake so that the difference between
        // the wings stays the one that was asked for.
        const double base=std::min(brake,limit-roll);
        angle=drop>0.?base+roll:base;
    }else angle=drop>0.?std::min(limit,brake+roll):std::max(0.,brake-roll);
    if(fade_to>fade_from)angle*=1.-saturate((sweep-fade_from)/(fade_to-fade_from));
    return angle;
}

// Two-dimensional tests of a spoiler at 0.75 chord that rises square to the
// skin: loss of lift 0.31, 0.49, 0.635 and 0.78 for heights of 1.55, 2.85,
// 4.05 and 5.5 % of the chord (NACA MR L5C29, figures 6 and 12, flap up,
// Reynolds number 6 million). The curve meets them within 2.5 %. Above that
// height it is extended towards a section that has lost the upper side.
// A flat panel hinged at its front edge is no wall. It stops the flow in
// proportion to the sine of its angle up to 45 degrees, where it reaches .64
// of the wall. This and the reach past the ends are fitted to the 747 with
// flaps up, CR-114494 2.0-21.
double SpoilerWake::lift(double height,double angle){
    return height>0.?1.234*(1.-std::exp(-height/.055))*.64*std::min(1.,std::sin(angle)/half_right):0.;
}
// The flap loses the flow over its upper side. A compromise, above the same
// tests with the slotted flap down and below the 747 with flaps 30, which
// loses 3 % more than this at 0 degrees and half as much again at 10.
double SpoilerWake::flap(double height){return std::min(.8,1.4*std::sqrt(std::max(0.,height)));}
// Drag of 0.020, 0.037, 0.052 and 0.075 for the heights above, figure 18.
double SpoilerWake::pressure(double angle){return 1.3*std::min(1.,std::sin(angle)/half_right);}

SpoilerBank::SpoilerBank(const Airframe& a):set_(spoilers(a.id)){
    const auto& plan=a.plan;
    const double hold=a.limit_g<4.?hold_large:hold_fighter;
    for(int i=0;i<set_.count;++i){
        const auto& s=set_.panel[i];
        auto& p=panel_[i];
        p.span=s.outer-s.inner;
        p.outboard=.5*(s.inner+s.outer)>=plan.seam();
        constexpr int cuts=16;
        double first=0.;
        for(int k=0;k<cuts;++k){
            const double c=(s.rear-s.front)*plan.at(s.inner+(k+.5)/cuts*p.span).chord();
            p.area+=c*p.span/cuts;
            first+=c*c*p.span/cuts;
        }
        p.chord=first/p.area;
        const double run=plan.at(s.outer).point(0,s.front).z-plan.at(s.inner).point(0,s.front).z;
        p.normal2=p.span*p.span/(p.span*p.span+run*run);
        // The same surface density as the other moving surfaces, a fit.
        p.inertia=std::max(.02,a.dry_mass/a.area_m2*.104*p.area*p.chord*p.chord/3.);
        p.torque=SpoilerWake::spring*half_right*p.normal2*p.area*p.chord*hold;
        for(int k=0;k<lift_strips;++k){
            const double from=strip_edge(plan,k),to=strip_edge(plan,k+1);
            const double shared=std::max(0.,std::min(to,s.outer)-std::max(from,s.inner));
            p.cover[k]=shared/(to-from);
            p.part[k]=shared/p.span;
            if(s.roll>0.)roll_cover_[k]=std::min(1.,roll_cover_[k]+p.cover[k]);
        }
        for(int end=0;end<2;++end){
            const double edge=end?s.outer:s.inner,reach=SpoilerWake::spill*plan.at(edge).chord();
            const int next=i+(end?1:-1);
            p.joined[end]=next>=0 && next<set_.count &&
                (end?set_.panel[next].inner-edge:edge-set_.panel[next].outer)<reach;
            for(int k=0;k<lift_strips;++k){
                const double from=strip_edge(plan,k),to=strip_edge(plan,k+1);
                p.spill[end][k]=std::max(0.,std::min(to,end?edge+reach:edge)-std::max(from,end?edge:edge-reach))/(to-from);
            }
        }
    }
}

std::array<SpoilerLoss,lift_strips> SpoilerBank::losses(std::span<const double> angles)const{
    std::array<SpoilerLoss,lift_strips> out{};
    for(int i=0;i<set_.count;++i){
        if(angles[i]<=1.e-6)continue;
        const auto& s=set_.panel[i];
        const auto& p=panel_[i];
        // The section normal to the hinge line meets the normal part of the
        // flow and has the shorter chord.
        const double height=(s.rear-s.front)*std::sin(angles[i])/std::sqrt(p.normal2);
        const double cut=p.normal2*SpoilerWake::lift(height,angles[i]),lost=SpoilerWake::flap(height);
        // Next to a panel that is up as far there is no free end.
        std::array<double,2> open{1.,1.};
        for(int end=0;end<2;++end)if(p.joined[end])
            open[end]=1.-std::min(1.,std::sin(angles[i+(end?1:-1)])/std::sin(angles[i]));
        for(int k=0;k<lift_strips;++k){
            const double cover=p.cover[k]+open[0]*p.spill[0][k]+open[1]*p.spill[1][k];
            out[k].cut+=cover*cut;
            out[k].flap+=cover*lost;
        }
    }
    return out;
}
} // namespace aircombat
