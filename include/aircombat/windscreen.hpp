// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <aircombat/math.hpp>
#include <aircombat/rain.hpp>
#include <algorithm>
#include <array>
#include <cmath>
#include <numbers>

namespace aircombat {

// What meets the glass during one step, in body axes.
struct Shower {
    double rain=0.;       // mm/h
    double droplets=0.;   // kg/m3 of cloud water
    double air_c=15.,density=1.225,humidity=.5;
    Vec stream{};         // air past the aircraft, m/s
    Vec down{0.,-1.,0.};
    double volts=0.,cabin_c=18.;
};

// Exposed laminates represented by their surface heat capacity. The forward
// pane has one unswept patch and 16 equal-area angular strips inside the
// wiper arc. The two sides and the roof follow with one patch each. Water
// stores are kg/m^2 (numerically mm of liquid). The sweep and reservoirs
// advance on physics ticks even with no active cockpit camera.
// Catch, drop size and drainage follow from the drops, the shear of the air
// and gravity on each pane. Cover, contact angle and film widths are fits.
struct Windscreen {
    static constexpr int strips=16;
    static constexpr double tension=.0728,viscosity=1.1e-3,length_m=.9;
    struct Patch { double liquid=0.,ice=0.; };
    // One face of the canopy. "bead" is the radius at which a drop lets go.
    // "turns" counts how often the standing water has been replaced and
    // "run" is the distance covered by the rivulets.
    struct Face {
        Vec normal{};
        double bead=0.,turns=0.,run=0.,speed=0.,caught=0.,rain_flux=0.;
    };
    enum Side {Fore,Left,Right,Roof};
    std::array<Face,4> faces{Face{{0.,.64,-.768}},Face{{-.94,.34,0.}},Face{{.94,.34,0.}},Face{{0.,.985,.17}}};
    std::array<Patch,strips+1> pane{};
    std::array<Patch,3> rest{};
    double glass_c=15.,phase=0.,collected=0.,drained=0.,vapour=0.;
    bool fitted=false,heat_available=false,heat=false,exposed=false;
    int speed=0;
    double sweep() const {return .5-.5*std::cos(phase*2.*std::numbers::pi);}
    bool turning() const {return fitted && (speed!=0 || phase>0.);}
    double current() const {
        return (heat && heat_available?12.:0.)+(turning()?(speed==2?2.9:1.8):0.);
    }
    int size() const{return fitted?strips+1:1;}
    double share(int i) const {return fitted?(i?.67/strips:.33):1.;}
    // Water on the forward pane, then on all four.
    double stored() const {
        double water=0.;
        for(int i=0;i<size();++i)water+=share(i)*(pane[i].liquid+pane[i].ice);
        return water;
    }
    double held() const {
        double water=stored();
        for(const auto& p:rest)water+=p.liquid+p.ice;
        return water;
    }
    // Largest drop that contact angle hysteresis still holds against its
    // weight along the glass and the shear of the air over it.
    static double hold(double shear,double weight){
        const double grip=2.*tension*.35,mass=2.09*weight,drag=8.*shear;
        if(mass<1.)return drag>1.e-6?std::min(.002,grip/drag):.002;
        return std::min(.002,(-drag+std::sqrt(drag*drag+4.*mass*grip))/(2.*mass));
    }
    static double standing(double bead){return 1000.*.3*.45*bead;}
    void advance(double dt,const Shower& w){
        if(!(dt>0.))return;
        const double power=std::clamp(w.volts/28.,0.,1.1);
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
        const double u=w.stream.length();
        const double recovery=w.air_c+.73*u*u/(2.*1005.);
        const double external=8.5+6.2*std::sqrt(u);
        const double heater=(heat && heat_available && power>.5)?power*power*279.:0.;
        const double film_heat=external*(recovery-glass_c)+6.3*(w.cabin_c-glass_c)+heater;
        glass_c+=film_heat*dt/inertia;
        // Raindrops are too heavy to follow the air around the canopy. They
        // cross it at their own velocity. Cloud droplets mostly do follow
        // it. Their share comes from the Stokes number of a 20 um droplet
        // before a canopy 0.3 m in radius (Langmuir and Blodgett).
        RainSpectrum drops;
        if(w.rain>0.)drops=rain_spectrum(w.rain,w.density);
        const Vec path=w.stream+w.down*drops.fall;
        const double stokes=1000.*4.e-10*u/(18.*1.8e-5*.3),follow=stokes/(stokes+.8);
        double falling=0.;
        for(auto& f:faces){
            // Keep the two contributions distinguishable for sound. Cloud
            // water wets a pane without the impulses of millimetre drops.
            f.rain_flux=drops.water*std::max(0.,-path.dot(f.normal));
            f.caught=f.rain_flux+
                std::max(0.,w.droplets)*follow*follow*std::max(0.,-w.stream.dot(f.normal));
            falling+=f.caught;
        }
        const bool first=!exposed;
        exposed=true;
        if(collected==0. && falling==0.)return;
        const double vapor=(1.-std::clamp(w.humidity,0.,1.))*(1.+.042*u)*
            std::max(0.,glass_c+5.)*1.8e-6*dt;
        double latent=0.,spill=0.;
        const auto flow=[&](Face& f,Patch& cell,double supply,double area){
            cell.liquid+=supply;
            const double phase_mass=glass_c>0.?
                std::min(cell.ice,glass_c*dt*.0018):-std::min(cell.liquid,-glass_c*dt*.0031);
            cell.ice-=phase_mass;
            cell.liquid+=phase_mass;
            const double evaporated=std::min(cell.liquid,vapor);
            cell.liquid-=evaporated;
            vapour+=evaporated*area;
            // The one temperature is that of the forward pane.
            if(&f==&faces[Fore])latent+=area*(phase_mass*fusion+evaporated*vaporization);
            // Water beyond the pinned drops leaves in rivulets on 15 % of
            // the glass, a laminar film drawn by the air and its weight.
            const Vec along=w.stream-f.normal*w.stream.dot(f.normal);
            const double shear=.5*w.density*along.squared()*.004;
            const double slope=(w.down-f.normal*w.down.dot(f.normal)).length();
            f.bead=hold(shear,9810.*slope);
            const double mobile=std::max(0.,cell.liquid-standing(f.bead));
            const double depth=std::min(.002,mobile/(1000.*.15));
            const double pace=std::min(2.+.3*u,shear*depth/(2.*viscosity)+9810.*slope*depth*depth/(3.*viscosity));
            const double removed=mobile*(-std::expm1(-dt*pace/length_m));
            cell.liquid-=removed;
            f.speed=pace;
            return removed;
        };
        const auto wetted=[&](const Face& f){
            const Vec along=w.stream-f.normal*w.stream.dot(f.normal);
            return standing(hold(.002*w.density*along.squared(),9810.*(w.down-f.normal*w.down.dot(f.normal)).length()));
        };
        // The aircraft was already out in this weather when the clock began.
        if(first){
            const double fore=std::min(300.*faces[Fore].caught,wetted(faces[Fore]));
            for(int i=0;i<size();++i)pane[i].liquid=fore;
            collected+=fore;
            for(int k=0;k<3;++k){
                rest[k].liquid=std::min(300.*faces[k+1].caught,wetted(faces[k+1]));
                collected+=rest[k].liquid;
            }
        }
        for(int i=size();i-->0;){
            auto& cell=pane[i];
            const double area=share(i);
            double removed=flow(faces[Fore],cell,faces[Fore].caught*dt,area);
            const double mid=(i-.5)/strips;
            if(i && high>low && mid>low && mid<=high){
                const double clear=cell.liquid*.958;
                cell.liquid-=clear;
                drained+=clear*area;
            }
            spill+=removed*area;
        }
        collected+=falling*dt;
        // Half of the runoff passes the frame at speed and wets the panes
        // behind. The rest goes down the frame and off the nose.
        const double carried=.5*spill*std::clamp(u/60.,0.,1.);
        drained+=spill-carried;
        const double lean=std::clamp(w.stream.x/std::max(20.,u)*3.,-1.,1.);
        const std::array<double,3> part{.25*(1.-lean),.25*(1.+lean),.5};
        for(int k=0;k<3;++k)
            drained+=flow(faces[k+1],rest[k],faces[k+1].caught*dt+carried*part[k],1.);
        for(int k=0;k<4;++k){
            auto& f=faces[k];
            const double extra=k?carried*part[k-1]:0.;
            f.turns+=(f.caught*dt+extra)/std::max(.004,standing(f.bead));
            f.run+=dt*f.speed;
        }
        glass_c-=latent/inertia;
    }
};
} // namespace aircombat
