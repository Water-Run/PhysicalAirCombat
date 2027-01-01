// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <aircombat/math.hpp>
#include <algorithm>
#include <cmath>
#include <numbers>
#include <stdexcept>

namespace aircombat {
// A wheel group carries one physical leg. For a level runway the share of
// stiffness, fluid flow and stored work per wheel must sum to one leg.
struct StrutResponse {
    double load_n=0.,piston_m=0.,tyre_m=0.,buffer_m=0.;
    double elastic_j=0.,dissipation_w=0.,buffer_n=0.;
};

// Inflation pressure over the footprint. A plane cuts a torus of wheel radius
// R and section radius w/2 to the depth d in an ellipse of 2 pi d sqrt(R w/2).
inline double tyre_rate(double radius_m,double width_m,double pressure_pa){
    return 2.*std::numbers::pi*pressure_pa*std::sqrt(.5*radius_m*width_m);
}

// Tyre and air-oil strut in series. The runway pushes on the tyre alone, and
// the metered oil resists the speed of the piston, not that of the aircraft.
// The mass between the two is neglected. Solved implicitly, so the state does
// not depend on the length of a step.
//
// Gas curve after Currey, as quoted in chapter 5 of the Virginia Tech report
// on landing-gear integration (archive.aoe.vt.edu/mason/Mason_f/M96SC05.pdf):
// a tenth of the swept volume stays in reserve, isothermal up to the static
// position, polytropic beyond it with the gas and the oil mixed.
class Oleo {
    static constexpr double polytrope=1.1;
    double rest_n{},tyre_{},tyre_full{},set{},column{},travel{},buffer_rate{};
    double friction{},orifice{},rebound{};
    double gas(double s)const{
        const double u=std::min(s,travel),ratio=(column-set)/(column-u);
        return rest_n*(u<=set?ratio:std::pow(ratio,polytrope))+buffer_rate*std::max(0.,s-travel);
    }
    double stored(double s)const{
        const double u=std::min(s,travel),low=std::min(u,set),room=column-set;
        return rest_n*room*(std::log(column/(column-low))+
            (u>set?(std::pow(room/(column-u),polytrope-1.)-1.)/(polytrope-1.):0.));
    }
    double tyre(double d)const{return tyre_*(std::max(0.,d)+5.*std::max(0.,d-tyre_full));}
    // Seals and bearings drag with a share of the load. The ramp over the last
    // centimetres per second lets a parked strut creep to its height.
    double oil(double w)const{
        return friction*w/(std::abs(w)+.04)+(w>0.?orifice:rebound)*w*std::abs(w);
    }
public:
    static constexpr double reserve=1.1; // gas column at full extension over the stroke
    Oleo()=default;
    // compression_m is the travel of tyre and piston together under share_kg.
    Oleo(double share_kg,double compression_m,double tyre_n_m,double stroke_m){
        rest_n=share_kg*gravity;
        if(!(rest_n>0. && tyre_n_m>0. && compression_m>0. && stroke_m>0.))
            throw std::invalid_argument("Unphysical strut geometry or tyre stiffness");
        const double sag=std::min(rest_n/tyre_n_m,.65*compression_m);
        set=compression_m-sag;
        if(!(stroke_m>1.05*set))throw std::invalid_argument("No suspension reserve at rest");
        tyre_=rest_n/sag;
        tyre_full=3.2*sag; // the rim comes down after about the section height
        travel=stroke_m;column=reserve*travel;
        // The end stop is as stiff as the tyre in series with it.
        buffer_rate=tyre_;
        // Oil alone would stop the mass over 0.8 of the stroke at any speed.
        // Fitted, as is the friction. No source for the factor of four on
        // rebound: after 3.1 m/s the airframe comes back up at 1.2 to 1.7 m/s
        // and the main wheels are unloaded for up to 0.3 s.
        orifice=share_kg/(1.6*travel);
        rebound=4.*orifice;
        friction=.08*rest_n;
    }
    // Travel under a steady multiple of the reference load.
    double settled(double ratio)const{
        const double n=ratio*rest_n;
        const double sag=n<=tyre_*tyre_full?n/tyre_:(n/tyre_+5.*tyre_full)/6.;
        const double room=(column-set)*std::pow(ratio,ratio<=1.?-1.:-1./polytrope);
        const double s=std::max(0.,column-room);
        return sag+(s<=travel?s:travel+(n-gas(travel))/buffer_rate);
    }
    double bottom()const{return travel;}
    explicit operator bool()const{return travel>0.;}
    // Piston position after `h` seconds with the wheel pushed in by x. An
    // infinite step gives the position at rest.
    double follow(double x,double piston,double h)const{
        if(h<=0.)return piston;
        const double per=std::isfinite(h)?1./h:0.;
        const auto excess=[&](double s){return tyre(x-s)-gas(s)-oil((s-piston)*per);};
        double low=0.,high=std::max({x,piston,0.});
        if(excess(low)<=0.)return low;
        // Secant steps inside a bracket, halving when they stall.
        double a=excess(low),b=excess(high);
        for(int k=0;k<60 && high-low>1.e-7;++k){
            const double s=k%3==2?.5*(low+high):std::clamp(low+(high-low)*a/(a-b),low+.01*(high-low),high-.01*(high-low));
            const double e=excess(s);
            if(e>0.){low=s;a=e;}else{high=s;b=e;}
        }
        return low+(high-low)*a/(a-b);
    }
    struct Stroke {double position_m=0.,speed_mps=0.;};
    // The piston after `h` seconds in which the wheel goes from x0 to x1 at a
    // steady speed. Two implicit stages, SDIRK2 (Alexander, SIAM J. Numer. Anal.
    // 14, 1977): second order, and stable against the stiff seals like one.
    Stroke advance(double x0,double x1,double piston,double h)const{
        constexpr double part=1.-.5*std::numbers::sqrt2;
        if(h<=0.)return {piston,0.};
        const double first=follow(std::lerp(x0,x1,part),piston,part*h);
        const double base=std::max(0.,piston+(1.-part)/part*(first-piston));
        const double last=follow(x1,base,part*h);
        return {last,(last-base)/(part*h)};
    }
    // Forces and stored work with the piston at s and moving at w.
    StrutResponse at(double x,double s,double w)const{
        StrutResponse r;
        if(x<=0. || travel<=0.)return r;
        const double d=std::max(0.,x-s);
        r.load_n=tyre(d);
        r.tyre_m=d;
        r.buffer_m=std::max(0.,x-d-travel);
        r.piston_m=x-d-r.buffer_m;
        r.buffer_n=buffer_rate*r.buffer_m;
        const double over=std::max(0.,d-tyre_full);
        r.elastic_j=.5*tyre_*(d*d+5.*over*over)+.5*buffer_rate*r.buffer_m*r.buffer_m+stored(s);
        r.dissipation_w=oil(w)*w;
        return r;
    }
    StrutResponse rest(double x)const{return at(x,follow(x,0.,INFINITY),0.);}
};
} // namespace aircombat
