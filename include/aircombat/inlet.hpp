// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <aircombat/math.hpp>
#include <algorithm>
#include <array>
#include <cmath>
#include <span>
#include <string_view>

// Total pressure recovery, flow matching and distortion of an air intake.
// One-dimensional: external shocks, then the lip, the throat and a subsonic
// duct. data/inlet_trials.csv holds the published points used to check it.
namespace aircombat::intake {

// W sqrt(T)/(p A) at Mach 1 and sea-level standard, kg/s per square metre.
inline constexpr double choked_flux=241.3;
struct Point { double at,value; };
template<std::size_t N>
constexpr double lookup(const std::array<Point,N>& table,double at){
    if(at<=table.front().at)return table.front().value;
    for(std::size_t i=1;i<N;++i)if(at<=table[i].at){
        const auto& a=table[i-1];const auto& b=table[i];
        return a.value+(b.value-a.value)*(at-a.at)/(b.at-a.at);
    }
    return table.back().value;
}

struct Fit {
    std::string_view aircraft;
    double design_kg_s; // corrected flow which counts as 100 %
    // Static nozzle pressure force over static military thrust, p0 A9 / F.
    double nozzle_share;
    // Share of the sharp-lip loss which lip suction recovers.
    double lip_suction;
    // Incidence at the lip before the internal flow separates.
    double attached_deg;
    // Equal external turns which add up to the third ramp angle.
    int turns;
    std::array<Point,6> throat_m2; // by third ramp angle [deg]
};

// The J-12 throat is the annulus around the centre body of the built model,
// and its lip compares with the blunt one of NACA RM A54B08.
// F-15C areas follow from choking in NASA CR-144866, figure 112.
inline constexpr std::array fits{
    Fit{"J-12",47.1,.60,.60,9.,0,{{{0.,.2211},{1.,.2211},{2.,.2211},{3.,.2211},{4.,.2211},{5.,.2211}}}},
    Fit{"F-15C",98.43,.36,.38,5.,3,{{{8.,.570},{10.5,.545},{16.,.470},{20.,.420},{24.,.350},{27.6,.272}}}},
};
constexpr const Fit* fit(std::string_view aircraft){
    for(const auto& f:fits)if(f.aircraft==aircraft)return &f;
    return nullptr;
}

// Third ramp of the F-15 against Mach number, automatic control.
inline constexpr std::array<Point,8> eagle_ramp_deg{{
    {1.25,10.5},{1.57,13.7},{1.75,16.7},{1.8,17.4},{2.,19.},{2.2,22.5},{2.5,26.},{2.6,26.}}};
// First ramp and cowl of the F-15, degrees down from the reference line.
inline double eagle_cowl_deg(double mach,double alpha_deg){
    const double slow=std::clamp(3.5+1.67*alpha_deg,-1.,7.);
    const double fast=lookup(std::array<Point,3>{{{1.5,-1.4},{1.8,-2.6},{2.5,-4.}}},mach);
    return std::lerp(slow,fast,std::clamp((mach-1.25)/.25,0.,1.));
}

struct Condition {
    double mach=0.,alpha_deg=0.,beta_deg=0.;
    double corrected_kg_s=0.; // W sqrt(theta)/delta at the compressor face
    double cowl_deg=0.,ramp_deg=0.;
    bool operator==(const Condition&) const=default;
};
struct Recovery {
    double total=1.;   // compressor face over free stream total pressure
    double shock=1.;   // external shock system alone
    double loss=0.;    // share lost behind the shocks
    double throat=0.;  // throat flow over choked flow
    double distortion=0.; // fan distortion factor, NASA CR-144866 scale
};

namespace detail {
inline double thermal(double m){return 1.+.2*m*m;}
inline double static_ratio(double m){const double t=1./thermal(m);return t*t*t*std::sqrt(t);}
inline double flux(double m){const double t=1.2/thermal(m);return m*t*t*t;}
inline std::pair<double,double> normal(double m){
    if(m<=1.)return {1.,m};
    const double q=m*m,a=6.*q/(q+5.),b=6./(7.*q-1.);
    return {a*a*a*std::sqrt(a)*b*b*std::sqrt(b),std::sqrt((q+5.)/(7.*q-1.))};
}
// Weak attached shock at a wedge. False when the shock detaches.
inline bool oblique(double turn,double& mach,double& recovery){
    const double q=mach*mach,t=std::tan(turn),k=1.+.2*q,l=1.+1.2*q;
    const double root=(q-1.)*(q-1.)-3.*k*l*t*t;
    if(mach<=1. || root<=0.)return false;
    const double lambda=std::sqrt(root);
    const double chi=((q-1.)*(q-1.)*(q-1.)-9.*k*(k+.6*q*q)*t*t)/(lambda*lambda*lambda);
    if(std::abs(chi)>1.)return false;
    const double wave=std::atan((q-1.+2.*lambda*std::cos((4.*std::numbers::pi+std::acos(chi))/3.))/(3.*k*t));
    const auto [loss,after]=normal(mach*std::sin(wave));
    recovery*=loss;
    mach=after/std::sin(wave-turn);
    return true;
}
} // namespace detail

inline Recovery recover(const Fit& fit,const Condition& at){
    using namespace detail;
    Recovery out;
    double mach=std::max(0.,at.mach);
    if(mach>1.){
        for(int i=0;i<fit.turns && at.ramp_deg>0.;++i)
            if(!oblique(at.ramp_deg*radians/fit.turns,mach,out.shock))break;
        const auto [loss,after]=normal(mach);
        out.shock*=loss;mach=after;
    }
    // Incidence beyond the attached range. A closed cross-flow loss, and a
    // dump loss behind the bubble on the windward lip.
    const auto axis=[](double deg){return std::tan(std::clamp(deg,-80.,80.)*radians);};
    const double a=axis(at.alpha_deg-at.cowl_deg),b=axis(at.beta_deg);
    const double cone=std::atan(std::sqrt(a*a+b*b));
    const double bubble=std::tan(std::clamp(cone-fit.attached_deg*radians,0.,1.25));
    const double open=bubble*bubble,ahead=mach*mach/thermal(mach);
    const double cross=1.2*.7*mach*mach*static_ratio(mach)*open/(1.+open);
    const double cap=choked_flux*lookup(fit.throat_m2,at.ramp_deg);
    const double wanted=std::max(0.,at.corrected_kg_s)/cap;
    const auto loss=[&](double m){
        const double t=thermal(m),p=static_ratio(m),q=.7*m*m*p;
        const double tight=std::max(0.,(flux(m)-.86)/.14);
        double sum=.1*q+.24*tight*tight+cross;
        const double entry=m*m/t;
        sum+=5.76*open*(entry>ahead?ahead/entry:1.)*q;
        if(m>mach){
            // Momentum of the captured stream with no force on a thin lip.
            const double momentum=1.4*std::sqrt(m*m*t*ahead/(1.+a*a+b*b));
            const double level=static_ratio(mach)/(p*(1.+1.4*m*m-momentum));
            const double lip=(1.-fit.lip_suction)*std::max(0.,1.-level);
            sum+=lip*(1.+1.8*q); // the separated entry also diffuses worse
        }
        return std::min(sum,.95);
    };
    // Find the throat Mach number which passes the flow the engine draws at
    // the pressure left to it. No root below Mach 1 means a choked throat.
    double low=0.,high=1.,pass=1.;
    if(wanted>1.e-9){
        const auto excess=[&](double m){return flux(m)/wanted-1.+loss(m);};
        double fl=-1.+cross,fh=excess(1.);
        if(fh<=0.){out.throat=1.;pass=1./wanted;}
        else {
            double m=1.;int side=0;
            for(int i=0;i<40 && high-low>1.e-10;++i){
                m=(low*fh-high*fl)/(fh-fl);
                const double f=excess(m);
                if(std::abs(f)<1.e-12)break;
                if(f>0.){high=m;fh=f;if(side==1)fl*=.5;side=1;}
                else{low=m;fl=f;if(side==-1)fh*=.5;side=-1;}
            }
            out.throat=flux(m);pass=out.throat/wanted;
        }
    }else pass=1.-loss(0.);
    pass=std::clamp(pass,.05,1.);
    out.loss=1.-pass;
    out.total=out.shock*pass;
    out.distortion=.47+out.loss*(2.2+6.6*out.loss);
    return out;
}

// Share of design flow against corrected speed: F100 altitude calibration,
// NASA TP-1228 figure 5, with 9750 rpm as 100 %. That reference puts the
// full-power points of NASA CR-144866 on the curve. Borrowed for the WP-6.
inline constexpr std::array<Point,10> flow_line{{
    {0.,0.},{.564,.48},{.615,.515},{.718,.61},{.82,.715},{.872,.785},{.923,.855},{.974,.94},{1.026,1.02},{1.087,1.057}}};
inline double corrected_speed(double speed,double mach,double static_k){
    return std::max(0.,speed)/std::sqrt(std::max(100.,static_k)*detail::thermal(mach)/288.15);
}
// Net thrust per unit of face pressure at another corrected speed. Gross
// thrust rose with the power 2.8 (NASA TP-1228 figure 6). Ram drag, which
// follows the flow alone, steepens the net value in flight.
inline double speed_response(double corrected,double reference,double mach){
    const double last=flow_line.back().at;
    return std::pow(std::min(corrected,last)/std::min(reference,last),2.8+.8*mach);
}

// Distortion factor which uses up the stall margin of the F100, by percent of
// design flow: NASA CR-144866, figure 121. Borrowed for the other engines.
inline constexpr std::array<Point,11> surge_line{{
    {60.,17.},{70.,14.8},{75.,12.8},{80.,8.},{85.,4.4},{90.,2.3},{95.,1.55},{100.,1.15},{105.,.85},{110.,.7},{120.,.6}}};

} // namespace aircombat::intake
