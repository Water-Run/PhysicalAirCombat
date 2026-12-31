// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <aircombat/math.hpp>
#include <algorithm>
#include <array>
#include <cmath>
#include <span>
#include <stdexcept>
#include <string_view>
#include <utility>
#include <vector>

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
    std::array<Point,6> throat_m2; // by ramp angle [deg]
    double duct_m2=0.;             // duct area beside the auxiliary doors
    double lip_ratio=1.;           // entry area over throat area
    double sheltered=1.;           // share of positive incidence which reaches a lip below the wing
    bool side_ramp=false;          // mouth beside the fuselage, open to its slow layer in the lee
    int passages=1;                // separate intakes which join ahead of one engine
    double capture_m2=0.;          // area inside the lip edge, all passages of one engine
    // Centre body: half angle, tip ahead of the lip at the rear stop, travel
    // of the jack and lip radius about the axis of the cone.
    double cone_deg=0.,cone_ahead_m=0.,cone_travel_m=0.,lip_radius_m=0.;
};
constexpr std::array<Point,6> fixed_throat(double area){
    return {{{0.,area},{1.,area},{2.,area},{3.,area},{4.,area},{5.,area}}};
}

// The J-12 throat is the annulus around the centre body of the built model,
// and its lip compares with the blunt one of NACA RM A54B08.
// F-15C areas follow from choking in NASA CR-144866, figure 112.
// MiG-29A and Su-15TM areas are measured on the built ducts. The narrowing of
// the MiG-29A throat with its ramps is borrowed from the F-15C, as are the
// lips of both. The last MiG-29A points are the shutter which closes the mouth.
//
// F-20, F-CK-1A and Mirage throats are the built sections behind the lip. The
// built ducts of J-7G, J-8I and J-10A are too narrow for their engines. Those
// throats pass the rated flow at 90 % of choking, Mach .68, which is a fit.
// data/traits/inlet_sections.json keeps the measured and the used areas.
// Lips: F-20 and Mirage from the F-15C, F-CK-1A and J-10A from the shielded
// intake of NASA TM-104329, J-7G and J-8I from the thin lip 2 of NACA RM A54B08.
inline constexpr std::array fits{
    Fit{"J-12",47.1,.60,.60,9.,0,{{{0.,.2211},{1.,.2211},{2.,.2211},{3.,.2211},{4.,.2211},{5.,.2211}}}},
    Fit{"F-15C",98.43,.36,.38,5.,3,{{{8.,.570},{10.5,.545},{16.,.470},{20.,.420},{24.,.350},{27.6,.272}}}},
    Fit{"MiG-29A",75.5,.36,.38,9.,3,{{{10.5,.470},{16.,.405},{20.,.362},{24.4,.302},{40.75,.0094},{60.,.0094}}},.48,1.47,.5},
    Fit{"Su-15TM",66.,.61,.38,5.,1,{{{0.,.330},{4.65,.3115},{9.34,.293},{14.09,.2745},{18.94,.256},{25.,.256}}},.46,1.16,1.,true},
    Fit{"F-20",70.,.36,.38,5.,0,fixed_throat(.387),0.,1.,1.,true,2,.60},
    Fit{"F-CK-1A",42.5,.36,.38,9.,0,fixed_throat(.229),0.,1.,.5,true,1,.30},
    Fit{"J-7G",66.,.61,.17,4.,0,fixed_throat(.304),.38,1.,1.,false,1,.68,18.9,.436,.24,.472},
    Fit{"J-8I",66.,.61,.17,4.,0,fixed_throat(.304),.38,1.,1.,false,1,.515,25.,.136,0.,.566},
    Fit{"J-10A",112.,.36,.38,9.,1,{{{0.,.516},{1.3,.505},{2.6,.493},{3.9,.482},{5.2,.470},{6.31,.460}}},0.,1.,.5,false,1,.58},
    Fit{"Mirage-2000-5",92.,.36,.38,5.,0,fixed_throat(.434),0.,1.,1.,true,2,.63,19.5,.449,.181,.45},
};
constexpr const Fit* fit(std::string_view aircraft){
    for(const auto& f:fits)if(f.aircraft==aircraft)return &f;
    return nullptr;
}

// Spring-loaded auxiliary doors which the duct pressure pulls open. Sizes and
// travel follow the built parts, springs and masses are fits. The J-7G model
// has no doors yet: the pair ahead of the wing roots of the MiG-21 family is
// taken over with a size which is a fit.
struct Doors {
    std::string_view aircraft;
    int count;
    double width_m,length_m,travel;
    double preload_nm,spring,damping,inertia;
    // A door in a row opens one slot. A single one also lets air in at its ends.
    double open(double angle)const{
        return length_m*std::sin(angle)*(width_m+(count>1?0.:length_m*std::cos(angle)));
    }
};
inline constexpr double door_flow=.8; // discharge coefficient of a sharp-edged door, an estimate
inline constexpr std::array doors{
    Doors{"MiG-29A",5,.446,.18,.916,7.,50.,1.4,.013},
    Doors{"Su-15TM",1,.266,.232,.415,4.,115.,2.4,.025},
    Doors{"J-7G",2,.25,.25,.6,24.,115.,2.4,.025},
    Doors{"J-8I",1,.207,.282,.411,24.,115.,2.4,.025},
};
constexpr const Doors* door_set(std::string_view aircraft){
    for(const auto& d:doors)if(d.aircraft==aircraft)return &d;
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

// Where the moving parts stand.
struct Pose { double cowl_deg=0.,ramp_deg=0.,cone_out_m=0.; };
struct Condition {
    double mach=0.,alpha_deg=0.,beta_deg=0.; // a side intake lies in the lee at positive beta
    double corrected_kg_s=0.; // W sqrt(theta)/delta at the compressor face
    double cowl_deg=0.,ramp_deg=0.;
    double side_m2=0.;   // effective area of the open auxiliary doors
    double side_head=.85; // share of the door jet's velocity head kept in the duct
    double cone_out_m=0.;  // travel of the centre body ahead of its rear stop
    bool operator==(const Condition&) const=default;
};
struct Recovery {
    double total=1.;   // compressor face over free stream total pressure
    double shock=1.;   // external shock system alone
    double loss=0.;    // share lost behind the shocks
    double throat=0.;  // throat flow over choked flow
    double distortion=0.; // fan distortion factor, NASA CR-144866 scale
    double side=0.;    // share of the flow which enters through the doors
    double duct=1.;    // static pressure beside the doors over the outside one
    double inside=1.;  // share of the captured stream which crossed the shock of the cone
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
// Subsonic Mach number which passes a share of the choked flow.
inline double subsonic(double share){
    double m=.6*share;
    for(int i=0;i<8;++i){const double t=thermal(m)/1.2;m=share*t*t*t;}
    return m;
}
// Weak shock at a wedge. Past the steepest attached turn the wave stands off
// and fades into a normal shock over as much again. That fade is a fit.
inline void oblique(double turn,double& mach,double& recovery){
    if(mach<=1. || turn<=0.)return;
    const double q=mach*mach;
    const double peak=(.6*q-1.+std::sqrt(2.4*(.15*q*q+.2*q+1.)))/(1.4*q); // sin2 of the wave at the limit
    const double limit=std::atan(2.*std::sqrt((1.-peak)/peak)*(q*peak-1.)/(q*(2.4-2.*peak)+2.));
    const double t=std::tan(std::min(turn,limit)),k=1.+.2*q,l=1.+1.2*q;
    const double lambda=std::sqrt(std::max(1.e-12,(q-1.)*(q-1.)-3.*k*l*t*t));
    const double chi=std::clamp(((q-1.)*(q-1.)*(q-1.)-9.*k*(k+.6*q*q)*t*t)/(lambda*lambda*lambda),-1.,1.);
    const double wave=std::atan((q-1.+2.*lambda*std::cos((4.*std::numbers::pi+std::acos(chi))/3.))/(3.*k*t));
    auto [loss,after]=normal(mach*std::sin(wave));
    after/=std::sin(wave-std::min(turn,limit));
    if(turn>limit){
        const auto [blunt,slow]=normal(mach);
        const double fade=std::min(1.,turn/limit-1.);
        loss=std::lerp(loss,blunt,fade);after=std::lerp(after,slow,fade);
    }
    recovery*=loss;
    mach=after;
}
// Flow about a cone at zero incidence (Taylor and Maccoll). The rays between
// the shock and the surface are integrated once for each type.
struct ConeShock { double angle=0.,recovery=1.,mach=1.;bool attached=false; };
inline double behind_cone(double mach,double shock,ConeShock& out){
    // Velocities over the maximum speed. Returns the angle of the ray where
    // the flow runs along the surface.
    const double sine=mach*std::sin(shock);
    const auto [loss,after]=normal(sine);
    const double density=1.2*sine*sine/(1.+.2*sine*sine);
    const double turn=shock-std::atan(std::tan(shock)/density);
    const double m2=after/std::sin(shock-turn);
    const double speed=std::sqrt(.2*m2*m2/(1.+.2*m2*m2));
    double along=speed*std::cos(shock-turn),across=-speed*std::sin(shock-turn),at=shock;
    const auto slope=[](double t,double u,double v){
        const double c=.2*(1.-u*u-v*v);
        return (v*v*u-c*(2.*u+v/std::tan(t)))/(c-v*v);
    };
    const double h=-shock/400.;
    while(at>.01 && across<0.){
        const double k1=across,l1=slope(at,along,across);
        const double k2=across+.5*h*l1,l2=slope(at+.5*h,along+.5*h*k1,across+.5*h*l1);
        const double k3=across+.5*h*l2,l3=slope(at+.5*h,along+.5*h*k2,across+.5*h*l2);
        const double k4=across+h*l3,l4=slope(at+h,along+h*k3,across+h*l3);
        const double before=across;
        along+=h/6.*(k1+2.*k2+2.*k3+k4);across+=h/6.*(l1+2.*l2+2.*l3+l4);at+=h;
        if(across>=0.)at-=h*across/(across-before); // back to the ray along the surface
    }
    const double v2=along*along+across*across,surface=std::sqrt(5.*v2/(1.-v2));
    out={shock,loss,.5*(m2+surface),true};
    return at;
}
inline ConeShock cone_shock(double half_angle,double mach){
    ConeShock out;
    if(mach<=1.001)return out;
    const double weakest=std::asin(1./mach);
    // The surface angle grows with the shock angle up to detachment.
    double low=weakest+1.e-5,high=low;
    for(double b=weakest+.004;b<1.5;b+=.004){
        high=b;
        if(behind_cone(mach,b,out)>=half_angle)break;
        low=b;
    }
    if(high>=1.496)return {};
    for(int i=0;i<30;++i){
        const double mid=.5*(low+high);
        (behind_cone(mach,mid,out)<half_angle?low:high)=mid;
    }
    return out;
}
struct ConeTable {
    static constexpr double step=.05;
    std::array<ConeShock,41> rows{}; // Mach 1 to 3
    explicit ConeTable(double degrees){
        for(std::size_t i=0;i<rows.size();++i)rows[i]=cone_shock(degrees*radians,1.+step*double(i));
    }
    // Shock angle, total pressure and Mach number at the lip.
    ConeShock at(double mach)const{
        const double x=std::clamp((mach-1.)/step,0.,double(rows.size()-1)-1.e-9);
        const auto i=std::size_t(x);
        const auto &a=rows[i],&b=rows[i+1];
        if(!a.attached)return {};
        const double t=x-double(i);
        return {std::lerp(a.angle,b.angle,t),std::lerp(a.recovery,b.recovery,t),std::lerp(a.mach,b.mach,t),true};
    }
};
inline const ConeTable& cone_table(const Fit& fit){
    static const auto tables=[]{
        std::vector<std::pair<double,ConeTable>> out;
        for(const auto& f:fits)if(f.cone_deg>0.)out.emplace_back(f.cone_deg,ConeTable(f.cone_deg));
        return out;
    }();
    for(const auto& [angle,table]:tables)if(angle==fit.cone_deg)return table;
    throw std::logic_error("Cone angle without a table");
}
} // namespace detail

inline Recovery recover(const Fit& fit,const Condition& at){
    using namespace detail;
    Recovery out;
    double mach=std::max(0.,at.mach);
    if(mach>1. && fit.cone_deg>0.){
        // The shock of the cone meets the lip plane at some radius. The stream
        // outside of it reaches the lip undisturbed and crosses one normal shock.
        const auto [blunt,slow]=normal(mach);
        const auto cone=cone_table(fit).at(mach);
        out.inside=0.;out.shock=blunt;
        double after=slow;
        if(cone.attached){
            const double reach=(fit.cone_ahead_m+at.cone_out_m)*std::tan(cone.angle)/fit.lip_radius_m;
            out.inside=std::min(1.,reach*reach);
            const auto [loss,rest]=normal(cone.mach);
            out.shock=std::lerp(blunt,cone.recovery*loss,out.inside);
            after=std::lerp(slow,rest,out.inside);
        }
        mach=after;
    }else if(mach>1.){
        for(int i=0;i<fit.turns;++i)oblique(at.ramp_deg*radians/fit.turns,mach,out.shock);
        const auto [loss,after]=normal(mach);
        out.shock*=loss;mach=after;
    }
    // Incidence beyond the attached range. A closed cross-flow loss, and a
    // dump loss behind the bubble on the windward lip.
    const auto axis=[](double deg){return std::tan(std::clamp(deg,-80.,80.)*radians);};
    const double a=axis((at.alpha_deg>0.?fit.sheltered:1.)*at.alpha_deg-at.cowl_deg),b=axis(at.beta_deg);
    const double cone=std::atan(std::sqrt(a*a+b*b));
    const double bubble=std::tan(std::clamp(cone-fit.attached_deg*radians,0.,1.25));
    const double open=bubble*bubble,ahead=mach*mach/thermal(mach);
    double cross=1.2*.7*mach*mach*static_ratio(mach)*open/(1.+open);
    // In the lee a side intake takes in more of the slow layer on the fuselage.
    // The share .55 is a fit between Mach 1.5 (.4) and 1.7 (.75) of NACA RM E56J01, figure 9.
    if(fit.side_ramp && at.beta_deg>0.){
        const double free=std::max(0.,at.mach);
        cross+=.55*.7*free*free*static_ratio(free)*std::sin(std::min(90.,at.beta_deg)*radians);
    }
    const double cap=choked_flux*lookup(fit.throat_m2,at.ramp_deg);
    const double wanted=std::max(0.,at.corrected_kg_s)/cap;
    const auto loss=[&](double m){
        const double p=static_ratio(m),q=.7*m*m*p;
        const double tight=std::max(0.,(flux(m)-.86)/.14);
        double sum=.1*q+.24*tight*tight+cross;
        // The lip sees a slower stream than a narrower throat behind it.
        const double lead=fit.lip_ratio>1.?subsonic(flux(m)/fit.lip_ratio):m;
        const double warm=thermal(lead),entry=lead*lead/warm;
        sum+=5.76*open*(entry>ahead?ahead/entry:1.)*(fit.lip_ratio>1.?.7*lead*lead*static_ratio(lead):q);
        if(lead>mach){
            // Momentum of the captured stream with no force on a thin lip.
            const double momentum=1.4*std::sqrt(lead*lead*warm*ahead/(1.+a*a+b*b));
            const double level=static_ratio(mach)/((fit.lip_ratio>1.?static_ratio(lead):p)*(1.+1.4*lead*lead-momentum));
            const double lip=(1.-fit.lip_suction)*std::max(0.,1.-level);
            sum+=lip*(1.+1.8*q); // the separated entry also diffuses worse
        }
        return std::min(sum,.95);
    };
    const double outside=static_ratio(std::max(0.,at.mach));
    // Pressure beside the doors, from the main flow in square metres of
    // choked passage and the total pressure left to it.
    const auto beside=[&](double flow,double total){
        return total*static_ratio(subsonic(std::min(.98,flow/(fit.duct_m2*total))));
    };
    double low=0.,high=1.;
    // Regula falsi, Illinois variant.
    const auto solve=[&](auto&& excess,double fl,double fh){
        double at_=high;int side=0;
        for(int i=0;i<40 && high-low>1.e-10;++i){
            at_=(low*fh-high*fl)/(fh-fl);
            const double f=excess(at_);
            if(std::abs(f)<1.e-12)break;
            if(f>0.){high=at_;fh=f;if(side==1)fl*=.5;side=1;}
            else{low=at_;fl=f;if(side==-1)fh*=.5;side=-1;}
        }
        return at_;
    };
    if(at.side_m2>0. && fit.duct_m2>0. && wanted>1.e-9){
        // The throat and the open doors feed one duct. Up to 1 the unknown is
        // the throat Mach number, beyond it the pressure lost behind a choked
        // throat. The doors draw from still air at the outside pressure.
        double main=0.,side=0.,kept=1.,entered=1.,beside_=1.;
        const auto mixed=[&](double z){
            const double m=std::min(z,1.);
            kept=out.shock*(1.-loss(m))*std::min(1.,2.-z);
            main=cap*flux(m)*out.shock;
            beside_=kept>1.e-9?beside(main/choked_flux,kept):0.;
            const double drop=std::clamp(beside_/outside,.5283,1.);
            side=choked_flux*at.side_m2*outside*flux(std::sqrt(5.*(std::pow(drop,-2./7.)-1.)));
            entered=beside_+at.side_head*std::max(0.,outside-beside_);
            return main+side>0.?(main*kept+side*entered)/(main+side):kept;
        };
        high=2.;
        const double z=solve([&](double v){const double p=mixed(v);return (main+side)/at.corrected_kg_s-p;},-mixed(0.),1.);
        const double total=mixed(z);
        out.throat=flux(std::min(z,1.));
        out.side=side/std::max(1.e-12,main+side);
        out.duct=beside_/outside;
        out.total=std::clamp(total,.05*out.shock,1.);
        out.loss=1.-out.total/out.shock;
        // Each stream brings its own losses, and their difference adds to them.
        const double uneven=(1.-out.side)*(1.-kept/out.shock+out.side*std::abs(entered-kept));
        out.distortion=.47+uneven*(2.2+6.6*uneven);
        return out;
    }
    // Find the throat Mach number which passes the flow the engine draws at
    // the pressure left to it. No root below Mach 1 means a choked throat.
    double pass=1.;
    if(wanted>1.e-9){
        const auto excess=[&](double m){return flux(m)/wanted-1.+loss(m);};
        const double fh=excess(1.);
        if(fh<=0.){out.throat=1.;pass=1./wanted;}
        else {
            out.throat=flux(solve(excess,-1.+cross,fh));
            pass=out.throat/wanted;
        }
    }else pass=1.-loss(0.);
    // Beyond Mach 1 no more air arrives than crosses the lip area.
    if(at.mach>1. && fit.capture_m2>0. && wanted>1.e-9){
        const double arrives=choked_flux*fit.capture_m2*flux(at.mach)/(at.corrected_kg_s*out.shock);
        if(arrives<pass){pass=arrives;out.throat=wanted*pass;}
    }
    pass=std::clamp(pass,.05,1.);
    out.loss=1.-pass;
    out.total=out.shock*pass;
    out.distortion=.47+out.loss*(2.2+6.6*out.loss);
    if(fit.duct_m2>0.)out.duct=beside(cap/choked_flux*out.throat*out.shock,out.total)/outside;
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
