// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <algorithm>
#include <array>
#include <cmath>
#include <numbers>

namespace aircombat {

// An exposed laminate represented by its surface heat capacity. Each pane
// has one unswept patch and 16 equal-area angular strips inside the wiper
// arc. Water stores are kg/m^2 (numerically mm of liquid). The sweep and
// reservoirs advance on physics ticks even with no active cockpit camera.
// Rates are visual/thermal approximations for the simulator.
struct Windscreen {
    static constexpr int strips=16;
    struct Patch { double liquid=0.,ice=0.; };
    std::array<Patch,strips+1> pane{};
    double glass_c=15.,phase=0.,runoff_m=0.,collected=0.,drained=0.,vapour=0.;
    double rate=0.,drift=0.,impingement=0.;
    bool fitted=false,heat_available=false,heat=false;
    int speed=0;
    double sweep() const {return .5-.5*std::cos(phase*2.*std::numbers::pi);}
    bool turning() const {return fitted && (speed!=0 || phase>0.);}
    double current() const {
        return (heat && heat_available?12.:0.)+(turning()?(speed==2?2.9:1.8):0.);
    }
    int size() const{return fitted?strips+1:1;}
    double share(int i) const {return fitted?(i?.67/strips:.33):1.;}
    double stored() const {
        double water=0.;
        for(int i=0;i<size();++i)water+=share(i)*(pane[i].liquid+pane[i].ice);
        return water;
    }
    void advance(double dt,double rain,double air_c,double airspeed,double bank,
                 double sideslip,double volts,double cabin_c,double humidity){
        if(!(dt>0.))return;
        const double power=std::clamp(volts/28.,0.,1.1);
        const double t0=sweep();
        const double old_phase=phase;
        double next=old_phase;
        if(turning() && power>.5){
            next+=dt*(speed==2?1.15:.664)*power;
            phase=next>=1. && !speed?0.:next-std::floor(next);
        }
        const double t1=sweep();
        const bool reversed=old_phase<.5 && next>=.5;
        const bool parked=next>=1.;
        const double high=reversed?1.:std::max(t0,t1),low=parked?0.:std::min(t0,t1);
        // Recovery temperature, forced convection, cabin conduction,
        // latent energy of freezing, melting and evaporation. An
        // electrically heated pane requires the actual energized bus.
        constexpr double inertia=9620.,fusion=334000.,vaporization=2.38e6;
        const double u=std::max(0.,airspeed);
        const double recovery=air_c+.73*u*u/(2.*1005.);
        const double external=8.5+6.2*std::sqrt(u);
        const double heater=(heat && heat_available && power>.5)?power*power*279.:0.;
        const double film_heat=external*(recovery-glass_c)+6.3*(cabin_c-glass_c)+heater;
        glass_c+=film_heat*dt/inertia;
        // Convert horizontal rainfall to the forward inclined surface.
        // The collection efficiency varies with incidence. The 7 m/s
        // terminal velocity is a single effective raindrop size.
        const double catch_rate=.48*std::max(0.,std::cos(bank))+.69*u*std::max(.0,std::cos(sideslip))/7.;
        impingement=std::max(0.,rain)/3600.*catch_rate;
        const double caught=impingement*dt;
        collected+=caught;
        if(collected==0.)return;
        const double shear=.00136*u*u;
        const double gravity=-.55*std::cos(bank);
        const double slide=(gravity+shear)*.012;
        drift=std::clamp(std::sin(sideslip)*u*.004+std::sin(bank)*.014,-.23,.23);
        double latent=0.;
        const double vapor=(1.-std::clamp(humidity,0.,1.))*(1.+.042*u)*
            std::max(0.,glass_c+5.)*1.8e-6*dt;
        for(int i=0;i<size();++i){
            auto& cell=pane[i];
            const double area=share(i);
            cell.liquid+=caught;
            const double phase_mass=glass_c>0.?
                std::min(cell.ice,glass_c*dt*.0018):-std::min(cell.liquid,-glass_c*dt*.0031);
            cell.ice-=phase_mass;
            cell.liquid+=phase_mass;
            const double evaporated=std::min(cell.liquid,vapor);
            cell.liquid-=evaporated;
            vapour+=evaporated*area;
            latent+=area*(phase_mass*fusion+evaporated*vaporization);
            // Drip only beyond a pinned contact line. Local wind shear
            // shortens the residence of mobile water. A passing blade
            // removes liquid only within the annulus, retaining the ice.
            const double mobile=std::max(.0,cell.liquid-.0045/(1.+shear));
            double removed=mobile*(-std::expm1(-dt*(.73+std::abs(slide)*8.3+mobile*10.)));
            cell.liquid-=removed;
            const double mid=(i-.5)/strips;
            if(i && high>low && mid>low && mid<=high){
                const double clear=cell.liquid*.958;
                cell.liquid-=clear;
                removed+=clear;
            }
            drained+=removed*area;
        }
        glass_c-=latent/inertia;
        rate=slide*std::clamp(pane[0].liquid*115.,0.,1.);
        runoff_m+=dt*rate;
    }
};
} // namespace aircombat
