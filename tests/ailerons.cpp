// SPDX-License-Identifier: GPL-3.0-or-later
// Roll surfaces on the trailing edge, data/ailerons.json.
#include <aircombat/ailerons.hpp>
#include <aircombat/flight.hpp>
#include <aircombat/spoilers.hpp>
#include <aircombat/structure.hpp>
#include <cmath>
#include <cstdio>
#include <memory>
#include <stdexcept>
#include <string>
using namespace aircombat;
namespace {
constexpr double knot=1852./3600.;
void require(bool good,const std::string& what){if(!good)throw std::runtime_error(what);}
struct Tunnel {
    const Airframe& spec;
    std::unique_ptr<Structure> body;
    FlightState f;
    SystemsState sys;
    explicit Tunnel(std::string_view id):spec(airframe(id)),body(std::make_unique<Structure>(spec)){
        f.mass_kg=spec.dry_mass+.5*spec.fuel_capacity_kg;
        sys.powered=true;sys.hydraulic={1.,1.};
    }
    void wind(double speed,double alpha=4.){ // calibrated airspeed at sea level
        f.tas_mps=f.cas_mps=speed;f.qbar_pa=.6125*speed*speed;f.mach=speed/340.;f.alpha_deg=alpha;
    }
    // Rolling moment coefficient once everything has come to rest.
    double hold(double roll,double flaps=0.,double seconds=6.){
        double sum=0.;
        const int steps=int(seconds*physics_hz);
        for(int i=0;i<steps;++i){
            Actuators a;a.roll=roll;a.flaps=flaps;a.gear=0.;
            body->aerodynamics(f,sys,{},a,{},0.);
            if(i>=steps-20)sum+=a.aero.roll_delta+a.aero.roll_bias*spec.plan.lift(f.alpha_deg)-
                .37*a.aero.roll_damping*f.p_rad_s*spec.span_m/(2.*f.tas_mps);
        }
        return sum/20.;
    }
    double angle(int side,int i)const{return body->aileron(side,i).angle;}
};
constexpr double free_play=.03;

// NASA CR-114494, the 747-100 on 511 m2 and 59.64 m, rigid wing. At this
// wheel angle the panels on the upper surface are still down. Pages 5.0-22
// and 5.0-23 give the inboard surfaces, 5.0-26 and 5.0-27 the outboard ones
// and 5.0-12 the damping of the roll. The strips of the wing do not relieve
// each other, which makes both the moment and the damping twice as large as
// measured. Their quotient, the steady turn of the tip path, is compared.
void jumbo(){
    const double stick=.11;
    Tunnel t("B747-400");
    const double size=t.spec.area_m2/511.*t.spec.span_m/59.64;
    const auto both=[](double inner,double k,double up,double down){return 2.*inner*k+up*.31+down*.32;};
    struct Case {const char* name;double knots,flaps,roll,damping;};
    for(const Case& c:{Case{"flaps up, 200 kt",200.,0.,both(.0041,.31,.0128,.0083),.40},
                       Case{"flaps 30, 150 kt",150.,1.,both(.0038,.235,.0155,.0083),.53},
                       Case{"flaps up, 300 kt",300.,0.,2.*.0041*.31,.40}}){
        t.wind(c.knots*knot);
        const double rest=t.hold(0.,c.flaps,40.),roll=(t.hold(stick,c.flaps)-rest)*size;
        t.f.p_rad_s=.1;
        const double helix=t.f.p_rad_s*t.spec.span_m/(2.*t.f.tas_mps),damping=(rest-t.hold(0.,c.flaps))/helix;
        t.f.p_rad_s=0.;t.hold(stick,c.flaps);
        const double got=roll/size/damping,wanted=c.roll/c.damping;
        std::printf("B747 %s: roll %.5f measured %.5f, damping %.3f measured %.2f, quotient %.4f measured %.4f, inner %.1f outer %.1f up, %.1f and %.1f down\n",
            c.name,roll,c.roll,damping,c.damping,got,wanted,-t.angle(1,0)/radians,-t.angle(1,1)/radians,t.angle(0,0)/radians,t.angle(0,1)/radians);
        require(got>.7*wanted && got<1.4*wanted,std::string("roll of the 747 ailerons, ")+c.name);
    }
    // Page 9.3-2: the inboard surfaces reach 20 degrees up to 17 to 22 kPa.
    for(const auto& [qbar,full]:{std::pair{15000.,true},{30000.,false}}){
        t.wind(std::sqrt(qbar/.6125),2.);
        t.hold(1.);
        const double most=t.angle(0,0)/radians;
        std::printf("B747 inboard aileron down at %.0f kPa: %.1f deg\n",qbar*.001,most);
        require(full?most>19.5:most<17. && most>8.,"blow-back of the 747 inboard ailerons");
    }
}

void fleet(){
    int several=0,locking=0;
    for(const auto id:airframe_ids()){
        const std::string name(id);
        const auto& plan=airframe(id).plan;
        Tunnel t(id);
        const auto& bank=t.body->ailerons();
        const auto& set=bank.data();
        require(plan.fixed_tip?!bank.count():bank.count()>0,name+" has the wrong number of ailerons");
        if(!bank.count() || t.spec.elevons())continue;
        several+=bank.count()>1;
        for(int i=0;i<bank.count();++i){
            const auto& s=set.segment[i];
            require(bank.at(.5*(s.inner+s.outer))==i && (!i || s.inner>=set.segment[i-1].outer) && s.outer<=plan.ribs[plan.count-1].span+1.e-6,name+" ailerons overlap");
        }
        // Gentle air: every surface that is not locked reaches its end, the
        // wings mirror each other, and a skin cell moves with its surface.
        t.wind(65.);
        t.f.wow=false;
        const double rest=t.hold(0.);
        const double right=t.hold(1.)-rest;
        std::array<double,AileronSet::most> up{},down{};
        for(int i=0;i<bank.count();++i){
            up[i]=-t.angle(1,i);down[i]=t.angle(0,i);
            const auto& s=set.segment[i];
            const double ends=set.gear_stop;
            if(s.flaps_free && s.lock_up<=0.)require(up[i]<.01 && down[i]<.01,name+" aileron is not locked with the flaps up");
            else require(std::abs(up[i]-ends*s.up)<free_play && std::abs(down[i]-ends*s.down)<free_play,name+" aileron stops short");
            require(t.body->trailing_angle(0,.5*(s.inner+s.outer))==t.angle(0,i),name+" skin and aileron part");
        }
        const double left=t.hold(-1.)-rest;
        require(right>.004 && std::abs(right+left)<1.e-6,name+" rolls differently to each side");
        // Without oil the air takes the surface back.
        t.sys.hydraulic={0.,0.};
        t.wind(120.);
        t.hold(1.,0.,10.);
        for(int i=0;i<bank.count();++i)require(std::abs(t.angle(1,i))<.5*std::max(.1,up[i]),name+" aileron moves without oil");
        t.sys.hydraulic={1.,1.};
        for(int i=0;i<bank.count();++i){
            const auto& s=set.segment[i];
            if(!s.locks())continue;
            ++locking;
            const double stop=std::max(s.lock_up,s.lock_down);
            if(stop>0.){
                // Above its speed the surface comes home, below it returns.
                t.wind(stop+3.);
                t.hold(1.,0.,s.lock_s+4.);
                require(std::abs(t.angle(1,i))<.01 && std::abs(t.angle(0,i))<.01,name+" aileron is not locked at speed");
                if(bank.count()>1)require(-t.angle(1,0)>.05 && t.angle(0,0)>.05,name+" inboard aileron is locked too");
                t.wind(.5*(stop+std::max(s.free_up,s.free_down)));
                t.hold(1.,0.,s.lock_s+4.);
                if(s.free_up<s.lock_up)require(std::abs(t.angle(1,i))<.01,name+" aileron is free too early");
                t.wind(std::min(s.free_up,s.free_down)-3.);
                t.hold(1.,0.,s.lock_s+4.);
                require(-t.angle(1,i)>.04,name+" aileron stays locked");
                if(s.lock_up>s.lock_down){
                    t.wind(.5*(s.lock_up+s.lock_down));
                    t.hold(1.,0.,s.lock_s+4.);
                    require(-t.angle(1,i)>.04 && std::abs(t.angle(0,i))<.01,name+" aileron is not limited to one way");
                }
            }
            if(s.flaps_free){
                t.wind(75.);
                t.hold(1.,0.,s.lock_s+4.);
                // Half way through the time of the lock the surface has half its travel.
                t.hold(1.,.4,.5*s.lock_s);
                const double half=-t.angle(1,i);
                t.hold(1.,.4,s.lock_s+4.);
                const double full=-t.angle(1,i);
                require(full>.9*(s.up>0.?s.up:.391) && (s.lock_s<5. || (half>.35*full && half<.65*full)),name+" lock does not follow the flaps");
            }
        }
    }
    std::printf("%d types with several ailerons on a wing, %d locks\n",several,locking);
    require(several==4 && locking==5,"ailerons missing from the table");
}
}
int main()try{
    jumbo();
    fleet();
    std::printf("ailerons OK\n");
    return 0;
}catch(const std::exception& e){std::fprintf(stderr,"ailerons: %s\n",e.what());return 1;}
