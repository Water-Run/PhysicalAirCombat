// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <aircombat/cycle.hpp>
#include <algorithm>
#include <cmath>
#include <numbers>
#include <string_view>

// Shaft speeds of a jet engine from the power balance on each shaft.
//
// The published cycle point (airflow, pressure ratio, turbine entry
// temperature, bypass ratio) gives the work of the core compressor and of its
// turbine. Extra fuel raises the turbine temperature above the value that
// holds the speed, and the surplus work turns the rotor faster. Thin air
// carries less heat, so the same engine takes longer at height. Without a
// flame the airstream drives the blades until their work and the accessory
// drag cancel. Nothing here is a time or a speed schedule.
namespace aircombat::rotor {

// Generated from data/rotors.csv and data/powerplants.csv.
struct Fit {
    std::string_view id;
    double air_kg_s;       // zero when no published value was found
    double pressure_ratio;
    double turbine_k;      // turbine entry temperature at the dry rating
    double dry_kg;
    int spools;
    double bypass,dry_n,wet_n;
    int year;
    double idle_n1,idle_n2;
    bool augmented;
    bool probe_between; // gas temperature read between the turbines, not behind them
    cycle::Plant plant()const{
        cycle::Plant p{pressure_ratio,turbine_k,bypass,spools,year,augmented};
        cycle::match(p);
        return p;
    }
};
const Fit* fit(std::string_view id);

inline constexpr double cold=1005.,hot=1150.;   // specific heats, J/(kg K)
inline constexpr double standard_k=288.15,standard_pa=101325.;
inline constexpr double fuel_heat=43.1e6*.985;  // kerosene, burner efficiency
inline constexpr double design_axial=190.;      // m/s at the front stage

// Everything derived once from the published cycle point.
struct Design {
    Fit fit{};
    double air{},core{};       // kg/s through the inlet and through the core
    double fuel_air{};
    double work{},lp_work{};   // J per kg of core air, core and low shafts
    double drop{},lp_drop{};   // share of the turbine temperature taken
    double inertia{},lp_inertia{}; // I w^2 at 100 %, joules
    double delivery{},cooling{}; // compressor exit temperature, bled share
    double lift{};             // compressor temperature rise over its inlet
    double passage{};          // unlit pressure loss of the core
    explicit Design(const Fit& f):fit(f){
        constexpr double k=.4/1.4,compressor=.85;
        const auto rise=[&](double from,double pr){return from*(std::pow(pr,k)-1.)/compressor;};
        const bool single=f.spools==1,fan=f.bypass>4.;
        // Pressure ratio ahead of the core shaft: fan and booster of an
        // airliner engine, or an even split between two shafts.
        const double front=single?1.:fan?3.:std::sqrt(f.pressure_ratio);
        const double root=single?1.:fan?1.65:std::min(3.2,front);
        const double middle=standard_k+rise(standard_k,front);
        delivery=middle+rise(middle,f.pressure_ratio/front);
        lift=delivery/standard_k-1.;
        fuel_air=(hot*f.turbine_k-cold*delivery)/(fuel_heat-hot*f.turbine_k);
        // Where the airflow is unpublished, the thrust of each kilogram that
        // passes through the cycle fixes the air that carried the rating.
        core=f.air_kg_s>0.?f.air_kg_s/(1.+f.bypass):f.dry_n/cycle::solve(f.plant(),0.,standard_k).thrust;
        air=core*(1.+f.bypass);
        work=cold*(delivery-middle);
        lp_work=cold*(middle-standard_k)+f.bypass*cold*rise(standard_k,root);
        const double gas=hot*(1.+fuel_air)*f.turbine_k;
        drop=work/gas;lp_drop=lp_work/gas;
        // Blades above about 1250 K are cooled with compressor air, which
        // mixes into the gas ahead of the probe. The share is fitted.
        cooling=std::clamp((f.turbine_k-1250.)/2200.,0.,.25);
        // Similar rotors turn at similar tip speeds, so their energy follows
        // their mass. The shares are fitted: 28 % of the engine turns, less
        // the afterburner, with the core shaft taking half of a pair.
        const double turning=.28*f.dry_kg*(f.augmented?.8:1.);
        const double share=single?1.:.5/(1.+.1*f.bypass);
        constexpr double tip=400.,gyration=.6;
        inertia=turning*share*tip*tip*gyration*gyration;
        lp_inertia=turning*(1.-share)*tip*tip*gyration*gyration;
        // Unlit air is not compressed. It has to pass rear stages sized for
        // dense air, which holds back the flow of a high-pressure engine.
        passage=.42*std::pow(f.pressure_ratio,1.43);
    }
};
const Design* design(std::string_view id);

struct Air {
    double static_pa=standard_pa,static_k=standard_k,tas_mps=0.,mach=0.;
    double recovery=1.; // inlet total pressure relative to the rated inlet
    double total_k()const{return static_k*(1.+.2*mach*mach);}
    double total_pa()const{return static_pa*std::pow(1.+.2*mach*mach,3.5)*recovery;}
    double density()const{return static_pa/(287.05*static_k);}
};
struct State {
    double n1{},n2{};  // percent
    double egt_k=standard_k;
    double fuelling=1.; // fuel over the flow that holds this core speed
};
struct Drive {
    bool lit=false,starter=false;
    double lever=0.;   // idle 0 to full dry 1
    double seized=0.;  // brake torque as a share of design torque
};

using cycle::holding;
// Overfuelling the compressor accepts before it surges, fitted.
inline constexpr double surge_margin=.12;
// The stage work falls in a straight line with axial velocity and vanishes at
// 1.45 times the design ratio, beyond which the air drives the blades.
inline constexpr double free_ratio=1.45,slope=1./(free_ratio-1.);

struct Unlit { double axial{},power{}; }; // m/s, watts taken by the compressor
inline Unlit unlit(const Design& d,const Air& a,double n){
    const double ram=.5*a.tas_mps*a.tas_mps*std::clamp(a.recovery,0.,1.);
    const double lift=d.work*n*n*(1.+slope);
    const double half=.5*d.passage,b=d.work*slope*n/design_axial;
    const double v=(std::sqrt(b*b+4.*half*(ram+lift))-b)/(2.*half);
    const double flow=d.core*a.density()/1.225*v/design_axial;
    return {v,flow*(d.work*n*n*(1.+slope)-d.work*slope*n*v/design_axial)};
}

// One lump of hot metal around the exhaust probe. The unlit airflow is
// a finite heat sink: even infinitely effective blades cannot heat it
// past the metal. The outer casing also convects and radiates at rest.
struct Cooling {
    double capacity_j_k{},gas_w_k{},case_w_k{};
    double step(double metal_k,double air_k,double dt)const{
        if(dt<=0. || capacity_j_k<=0.)return metal_k;
        return metal_k+(air_k-metal_k)*(-std::expm1(-dt*(gas_w_k+case_w_k)/capacity_j_k));
    }
};
inline Cooling exchange(double mass_kg,double design_flow,double flow_kg_s,double metal_k,const Air& a){
    // Effective hot-side mass and areas are estimates. The flow area is
    // derived from the same rated mass flux as the compressor model.
    const double area=std::max(.0001,design_flow/(1.225*design_axial));
    const double diameter=std::sqrt(4.*area/std::numbers::pi);
    const double surface=std::numbers::pi*diameter*diameter;
    const double air_k=a.total_k();
    constexpr double sigma=5.670374419e-8,emissivity=.68;
    const double radiation=sigma*emissivity*(metal_k+air_k)*(metal_k*metal_k+air_k*air_k);
    const double natural=1.37*std::sqrt(std::sqrt(std::abs(metal_k-air_k)/diameter));
    const double outside=surface*1.38*(natural+radiation);
    double inside=0.;
    if(flow_kg_s>1.e-9){
        const double channel=.074*diameter;
        const double reynolds=flow_kg_s*channel/(area*1.82e-5);
        const double nu=std::max(3.66,.023*std::pow(reynolds,.8)*.887);
        const double ua=.0263*nu/channel*surface*7.4;
        const double transport=flow_kg_s*cold;
        inside=transport*(-std::expm1(-ua/transport));
    }
    return {std::max(.1,mass_kg)*.046*525.,inside,outside};
}
// Bearings, pumps and generator, as torque relative to the design torque.
inline constexpr double accessory_torque=.0006;

// Air starter stall torque in the same units. It peaks near 230 kW on a J79
// and overruns at half speed. Fitted: a starter has to hold a dead engine
// just above its light-up speed.
inline constexpr double starter_torque=.068,starter_cutout=.5;

// Combustor loading relative to its design point. The flame holds while the
// air is dense, warm and slow enough: m / (p^1.8 exp(T/300)).
inline double loading(const Design& d,const Air& a,double n){
    const auto core=unlit(d,a,n);
    const double flow=a.density()/1.225*core.axial/design_axial;
    const double warm=a.total_k()+std::max(0.,core.power)/std::max(1.e-6,flow*d.core)/cold;
    // A high-pressure engine carries a smaller combustor for its airflow.
    const double small=std::pow(d.fit.pressure_ratio/11.,.9);
    return small*flow/(std::pow(a.total_pa()/standard_pa,1.8)*std::exp((warm-standard_k)/300.));
}
inline constexpr double loading_limit=.75;
inline bool lights(const Design& d,const Air& a,double n){return loading(d,a,n)<loading_limit;}

inline State advance(const Design& d,State s,const Air& a,const Drive& in,double dt){
    const auto& f=d.fit;
    double n=std::max(0.,s.n2*.01),low=std::max(0.,s.n1*.01);
    const double theta=a.total_k()/standard_k,delta=a.total_pa()/standard_pa;
    const double idle=f.idle_n2*.01,goal=idle+std::clamp(in.lever,0.,1.)*(1.-idle);
    const double thin=delta/std::sqrt(theta);
    const double crank=in.starter?starter_torque*d.core*d.work*std::max(0.,1.-n/starter_cutout):0.; // N m x design speed
    double torque=crank;
    s.fuelling=1.;
    if(in.lit){
        const double hold=holding(n);
        const double steady=f.turbine_k*hold*theta;
        // Expansion through the turbine shrinks with the pressure ratio.
        const double drop=d.drop*std::max(.3,n*n/hold);
        // The control adds fuel up to a surge margin or the temperature
        // limit, and cuts it no further than the flame survives.
        const double ceiling=std::max(1.04*steady,1.04*f.turbine_k);
        const double most=std::min(surge_margin*std::min(1.,n/idle)*steady,ceiling-steady),least=-.35*steady;
        const double extra=std::clamp(8.*f.turbine_k*(goal-n),least,most);
        const double flow=d.core*thin*std::max(.03,cycle::breathing(d.lift,n/std::sqrt(theta)));
        const double per_k=flow*(1.+d.fuel_air)*hot*drop;
        torque+=per_k*extra/std::max(.1,n);
        double next=n+torque/d.inertia*dt;
        // A governor does not carry the shaft past its demand in one step.
        if(extra!=0. && (next-goal)*(n-goal)<0.)next=goal;
        n=next;
        const double gas=(steady+extra)*(1.-drop-(f.probe_between?0.:d.lp_drop*std::max(.3,n*n/hold)));
        const double delivered=a.total_k()+(d.delivery-standard_k)*n*n*theta;
        s.fuelling=std::clamp((steady+extra-delivered)/std::max(100.,steady-delivered),0.,2.5);
        s.egt_k=gas+d.cooling*(delivered-gas);
    }else{
        const auto core=unlit(d,a,n);
        torque-=n>1.e-6?core.power/std::max(n,.02):-d.core*a.density()/1.225*core.axial/design_axial*
                 d.work*slope*core.axial/design_axial;
        const double drag=(accessory_torque+in.seized)*d.core*d.work;
        const double step=(torque-(n>0.?drag:std::min(drag,std::max(0.,torque))))/d.inertia*dt;
        n=std::max(0.,n+step);
        if(std::abs(a.total_k()-s.egt_k)>1.e-8){
            const double air_flow=d.core*a.density()/1.225*core.axial/design_axial;
            s.egt_k=exchange(f.dry_kg,d.core,air_flow,s.egt_k,a).step(s.egt_k,a.total_k(),dt);
        }
    }
    if(f.spools==1)low=n;
    else{
        // Work left for the low turbine follows the core. The fan absorbs the
        // cube of its own speed. In a dead engine the bypass stream turns it.
        double drive,settle;
        const double full=d.core*d.lp_work;
        if(in.lit){
            const double match=n<idle?f.idle_n1*.01*n/idle:
                f.idle_n1*.01+(n-idle)/(1.-idle)*(1.-f.idle_n1*.01);
            const double flow=thin;
            drive=full*flow*match*match*match/std::max(.1,low);
            settle=full*flow*low*low;
        }else{
            const double core=unlit(d,a,n).axial;
            const double axial=(f.bypass*.5*a.tas_mps+core)/(1.+f.bypass);
            const double r=axial/design_axial,flow=a.density()/1.225*r;
            drive=full*flow*slope*r;
            settle=full*flow*slope*free_ratio*low+accessory_torque*.3*full*std::min(1.,low*50.);
        }
        low=std::max(0.,low+(drive-settle)/d.lp_inertia*dt);
    }
    s.n1=100.*low;s.n2=100.*n;
    return s;
}

} // namespace aircombat::rotor
