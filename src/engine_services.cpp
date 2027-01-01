// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/engine_services.hpp>
#include <aircombat/systems.hpp>
#include <algorithm>
#include <cmath>
#include <numbers>

namespace aircombat::rotor {
void Lubrication::step(double mass_kg,double shaft_w,double speed,double metal_k,const Air& a,
                       bool running,double dt){
    const double n=std::max(0.,speed);
    const double air=a.total_k();
    const double size=std::max(35.,mass_kg);
    // Scale flow and cooler to shaft power, reservoir and gallery to
    // installed mass. Use the oil in the gallery as the pressure spring.
    constexpr double psi=pa_per_psi;
    const double rated_m3_s=std::clamp(4.4e-4*std::sqrt(shaft_w/16.e6),.000063,.0028);
    const double oil_kg=.012*size;
    const double metal_w_k=oil_kg*1.23;
    const double cooler_w_k=oil_kg*(8.8+16.*n+std::sqrt(a.density()*std::abs(a.tas_mps)));
    const double capacity=oil_kg*1950.;
    const double heating=.00053*shaft_w*n*n;
    const double equilibrium=(heating+metal_w_k*metal_k+cooler_w_k*air)/(metal_w_k+cooler_w_k);
    const bool initial=temperature_k<=0.;
    if(initial)temperature_k=running?std::clamp(equilibrium,air,air+100.):air;
    temperature_k+=(-std::expm1(-std::max(0.,dt)*(metal_w_k+cooler_w_k)/capacity))*(equilibrium-temperature_k);
    const double viscosity=std::clamp(std::exp(1680.*(1./temperature_k-1./352.)),.34,5.);
    // Entrained air and the flex of the hoses lower the effective bulk
    // modulus. Elastic storage is measured as an equivalent oil volume.
    compliance=(.16*oil_kg/855.)/18.e6;
    const double relief=61.*psi,flow=rated_m3_s*n;
    const double bearing=rated_m3_s/(76.*psi*viscosity);
    const double bypass=rated_m3_s/(4.2*psi);
    if(initial){
        pressure_pa=flow/bearing;
        if(pressure_pa>relief)pressure_pa=(flow+bypass*relief)/(bearing+bypass);
    }
    const auto before=pressure_pa;
    double remaining=std::max(0.,dt);
    // The two pieces of this pressure/flow law are linear. Integrate up
    // to a relief-valve crossing, then finish on the other conductance.
    bool open=pressure_pa>relief || (pressure_pa==relief && flow>relief*bearing);
    for(int pass=0;pass<2 && remaining>0.;++pass){
        const double g=bearing+(open?bypass:0.);
        const double target=(flow+(open?relief*bypass:0.))/g;
        const double end=pressure_pa+(target-pressure_pa)*(-std::expm1(-remaining*g/compliance));
        if(pass || (open?end>=relief:end<=relief)){
            pressure_pa=end;
            break;
        }
        remaining-=std::max(0.,compliance/g*std::log((pressure_pa-target)/(relief-target)));
        pressure_pa=relief;
        open=!open;
    }
    pumped_m3=flow*std::max(0.,dt);
    returned_m3=std::max(0.,pumped_m3-(pressure_pa-before)*compliance);
}

void Augmentor::step(const Design& d,const cycle::Map& map,const Air& air,double request,
                     double full,double dry,double rise,double dt){
    metered_kg_s=burned_kg_s=purged_kg_s=0.;
    fraction=0.;
    if(!d.fit.augmented || dt<=0.)return;
    const double demand=std::clamp(request,0.,1.);
    const double target=dry+std::max(0.,rise)*demand;
    double requested=0.;
    if(full>0. && target>dry){
        const auto flow=[&](double thrust){return cycle::consumed(map,air.mach,air.static_k,full,dry,thrust);};
        requested=std::max(0.,flow(target)-flow(dry));
    }
    // Header section from design flow, fuel density and line velocity.
    // One annular spray bar plus the run to the metering unit. Prime
    // the upstream column before any fuel can reach a hot pilot zone.
    const double diameter=std::sqrt(4.*d.air/(std::numbers::pi*1.225*design_axial));
    constexpr double velocity=16.,rho=fuel_density_kg_m3;
    const double reference=d.core*d.fuel_air*1.6;
    const double area=reference/(rho*velocity);
    if(requested>0.){
        // Fuel-operated, spring-loaded metering spool. A pilot orifice
        // supplies the piston against its return spring. Linearise the
        // pressure/flow relation at the port drop. Integrate the volume
        // that actually passed in this interval, including partial lift.
        const double piston=2.1*area,port=.0038*area;
        const double stroke=.26*std::sqrt(4.*piston/std::numbers::pi);
        constexpr double drop=1.35e6;
        const double spring=drop*piston/stroke;
        const double conductance=.68*port/std::sqrt(2.*rho*drop);
        const double tau=piston*piston/(spring*conductance);
        const double change=(requested-valve_kg_s)*(-std::expm1(-dt/tau));
        metered_kg_s=std::max(0.,requested-change*(tau/dt));
        valve_kg_s+=change;
    }else valve_kg_s=0.; // upstream shutoff isolates the gallery immediately
    if(!metered_kg_s && !stored_kg)return;
    charge_kg=area*rho*(std::numbers::pi+.84)*diameter;
    const double prime=.57*charge_kg;
    const double compliance=(charge_kg-prime)/reference;
    const double available=stored_kg+metered_kg_s*dt;
    if(metered_kg_s>0.){
        if(available<=prime){stored_kg=available;return;}
        const double flowing=dt-std::max(0.,prime-stored_kg)/metered_kg_s;
        const double previous=std::max(0.,stored_kg-prime);
        stored_kg=prime+previous+(metered_kg_s*compliance-previous)*
            (-std::expm1(-std::max(0.,flowing)/compliance));
    }else{
        // Purged when the metering unit closes. No new withdrawal from a
        // dry or disconnected tank, and no heat when the pilot is out.
        stored_kg*=std::exp(-dt/compliance);
        if(stored_kg<1.e-12)stored_kg=0.;
    }
    stored_kg=std::clamp(stored_kg,0.,available);
    const double out=(available-stored_kg)/dt;
    purged_kg_s=out;
    if(!metered_kg_s || !out || full<=0.)return;
    // An annular pilot lights only if mixture and residence time permit.
    // Pressure and temperature are those behind the turbine. Estimated
    // flameholder depth, active spray area and chemical-delay law.
    const auto gas=map.dry(air.mach,air.static_k,dry/full);
    const double core=full/std::max(1.,gas.thrust);
    const double dilution=map.plant().mixed()?1.+d.fit.bypass:1.;
    const double oxygen=core*std::max(0.,.068*dilution-gas.fuel);
    const double injected=std::min(out,metered_kg_s);
    const double active=std::max(.075,demand);
    const double ratio=injected/std::max(.0001,oxygen*active);
    const double pressure=air.static_pa*std::exp(gas.jet_log);
    const double temperature=std::clamp(gas.jet_k,250.,2400.);
    residence_s=.55*diameter/std::max(10.,.14*gas.jet_mps);
    reaction_s=.00084*std::pow(standard_pa/std::max(1.,pressure),.86)*
               std::exp(2540.*(1./temperature-1./880.));
    const double exposure=residence_s/std::max(1.e-7,reaction_s);
    const double lean=.064*(1.+1./std::max(.01,exposure));
    if(exposure<=1. || ratio<=lean || ratio>=1.32)return;
    burned_kg_s=std::min(injected,oxygen);
    purged_kg_s=std::max(0.,out-burned_kg_s);
    fraction=demand*std::min(1.,burned_kg_s/requested);
}
} // namespace aircombat::rotor
