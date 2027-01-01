// SPDX-License-Identifier: GPL-3.0-or-later
// Static travel of every type, and one leg dropped at touchdown sink rates.
// "strut_travel print" writes the input of tools/strut_travel.py.
#include <aircombat/dynamics.hpp>
#include <aircombat/gear.hpp>
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <stdexcept>
#include <string>

using namespace aircombat;
namespace {
struct Drop {double peak=0.,back=0.,gap=0.,piston=0.;};
// Lift carries the weight. Everything that comes back is spring work.
Drop drop(const Oleo& leg,double mass,double sink,int hz){
    const double h=1./hz,energy=.5*mass*sink*sink;
    double x=0.,v=sink,piston=0.,heat=0.,before=0.;
    Drop r;
    for(int k=0;k<4*hz;++k){
        const auto next=leg.advance(before,x,piston,h);
        const auto f=leg.at(x,next.position_m,next.speed_mps);
        heat+=f.dissipation_w*h;piston=next.position_m;before=x;
        v-=f.load_n/mass*h;x+=v*h;
        r.peak=std::max(r.peak,f.load_n/(mass*gravity));
        r.piston=std::max(r.piston,f.piston_m);
        if(x<=0.)break;
    }
    const double left=.5*mass*v*v;
    r.back=left/energy;
    r.gap=std::abs(energy-heat-left-leg.at(1.e-9,piston,0.).elastic_j)/energy;
    return r;
}
// Heat in the oil while the wheel is pushed in and let out along a given
// curve, so that the error belongs to the piston alone.
double pumped(const Oleo& leg,double depth,int hz){
    const double h=1./hz;
    double heat=0.,piston=0.,before=0.,power=0.;
    for(int k=0;k<hz/2;++k){
        const double x=depth*.5*(1.-std::cos(4.*std::numbers::pi*(k+1)*h));
        const auto next=leg.advance(before,x,piston,h);
        // The gas still moves the piston as the tyre lifts off.
        const double now=leg.at(std::max(x,1.e-9),next.position_m,next.speed_mps).dissipation_w;
        heat+=.5*(power+now)*h;power=now;
        piston=next.position_m;before=x;
    }
    return heat;
}
void check(bool good,std::string_view id,const char* what){
    if(!good)throw std::runtime_error(std::string(id)+": "+what);
}
// Heights over the ground from the planning manuals, none of them used for the fit.
void published(){
    // A320 Aircraft Characteristics (July 2026), figure 2-3-0-991-032: A320neo at
    // 79.4 t with the mass centre at 17% and 36.8% of the chord, and at 45 t with
    // 26.5%. Figure 2-9-0-991-011 puts the main wheels at 58.4%. The front door is
    // over the nose wheel. Read to a centimetre.
    const auto& a=airframe("A320-214");
    const double reference=a.dry_mass+.75*a.fuel_capacity_kg,ordinary=a.nose_load(loaded_center(a,.75*a.fuel_capacity_kg));
    const auto nose=[&](double kg,double chord){
        const double share=(.584-chord)*4.1935/12.6915;
        return strut(a,0).settled(kg*share/(reference*ordinary));
    };
    const auto main=[&](double kg,double chord){
        const double share=1.-(.584-chord)*4.1935/12.6915;
        return strut(a,1).settled(kg*share/(reference*(1.-ordinary)));
    };
    const double aft=nose(79400.,.17)-nose(79400.,.368),light=nose(79400.,.17)-nose(45000.,.265);
    const double rear=main(79400.,.17)-main(45000.,.265);
    std::printf("A320 rise at the nose %.3f and %.3f m (0.07, 0.10 published), at the main wheels %.3f m (0.10)\n",aft,light,rear);
    check(aft>.05 && aft<.11 && light>.08 && light<.14 && rear>.08 && rear<.12,a.id,"parked heights of the manual");
    // Pavement loads, figure 7-3-0-991-010: 15,820 kg on the nose at 10 ft/s2 of braking.
    const auto braked=strut(a,0).rest(strut(a,0).settled(15820./(reference*ordinary)));
    check(braked.buffer_m==0.,a.id,"nose strut bottoms under ordinary braking");
    // A340-200/-300 Aircraft Characteristics, ground clearance table: 2.02 m at 125 t, 1.82 to 1.83 m at 275.9 t.
    const auto& big=airframe("A340-313");
    const double mass=big.dry_mass+.75*big.fuel_capacity_kg;
    const double sink=strut(big,1).settled(275900./mass)-strut(big,1).settled(125000./mass);
    std::printf("A340 settles %.3f m from 125 t to 275.9 t (0.19 to 0.20 published)\n",sink);
    check(sink>.16 && sink<.23,big.id,"parked heights of the manual");
}
} // namespace

int main(int argc,char** argv)try{
    const auto ids=airframe_ids();
    if(argc>1){
        std::printf("{");
        for(const auto& id:ids){
            const auto& a=airframe(id);
            std::printf("%s\n \"%s\": [",id==ids.front()?"":",",std::string(id).c_str());
            for(int i=0;i<a.leg_count;++i)std::printf("%s%.3f",i?", ":"",static_travel(a,i));
            std::printf("]");
        }
        std::printf("\n}\n");
        return 0;
    }
    published();
    Drop worst[2];
    double least=9.,most=0.,pump=0.;
    for(const auto& id:ids){
        const auto& a=airframe(id);
        const double main=static_travel(a,1);
        check(std::abs(a.reference_compression_m-main)<.0011,id,"stale static travel, run tools/strut_travel.py");
        for(int i=0;i<a.leg_count;++i)
            check(std::abs(strut(a,i).settled(1.)-parked_travel(a,i))<1.e-9,id,"leg misses its static height");
        const auto leg=strut(a,1);
        // One implicit stage was off by 1.7 to 2.9 % at 120 Hz and by half of
        // that at 240 Hz. Half the step now has a quarter of the error or less.
        const double depth=.8*leg.bottom(),truth=pumped(leg,depth,7680);
        const double slow=std::abs(pumped(leg,depth,120)/truth-1.),fast=std::abs(pumped(leg,depth,240)/truth-1.);
        pump=std::max(pump,slow);
        check(slow<.002 && fast<.0005,id,"work of the strut depends on the clock");
        const double mass=contact_share(a,1)*landing_mass(a)/(a.dry_mass+.75*a.fuel_capacity_kg);
        for(int k:{0,1}){
            const double sink=k?3.048:1.;
            const auto fine=drop(leg,mass,sink,540),coarse=drop(leg,mass,sink,240);
            check(fine.gap<.005 && coarse.gap<.01,id,"landing energy does not close");
            check(std::abs(coarse.peak/fine.peak-1.)<.02,id,"load depends on the clock");
            worst[k].back=std::max(worst[k].back,fine.back);
            worst[k].gap=std::max(worst[k].gap,fine.gap);
            // A static travel of 0.112 m sent back 0.89 and 0.45 on average.
            check(fine.back<(k?.45:.55),id,"the strut bounces the aircraft");
            if(k){
                check(fine.peak>.7 && fine.peak<3.,id,"load factor at 10 ft/s");
                check(fine.piston<=leg.bottom()+1.e-9 && fine.piston>.5*leg.bottom(),id,"stroke used at 10 ft/s");
                least=std::min(least,fine.peak);most=std::max(most,fine.peak);
            }
        }
    }
    std::printf("%zu types, energy returned at most %.0f %% at 1 m/s and %.0f %% at 10 ft/s, load factor %.2f to %.2f, unexplained %.2f %%\n",
        ids.size(),100.*worst[0].back,100.*worst[1].back,least,most,100.*std::max(worst[0].gap,worst[1].gap));
    std::printf("heat of a given stroke at 120 Hz within %.2f %%\n",100.*pump);
}catch(const std::exception& error){
    std::fprintf(stderr,"%s\n",error.what());
    return 1;
}
