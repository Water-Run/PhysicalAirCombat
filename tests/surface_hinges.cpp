// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/motion.hpp>
#include <aircombat/shell.hpp>
#include <cmath>
#include <iostream>
#include <memory>
#include <stdexcept>

using namespace aircombat;

namespace {
void check(bool ok,const char* message){
    if(!ok)throw std::runtime_error(message);
}

Vec turn(Vec p,Vec pin,Vec axis,double angle){
    const Vec d=p-pin;
    return pin+d*std::cos(angle)+axis.cross(d)*std::sin(angle)+axis*(axis.dot(d)*(1.-std::cos(angle)));
}

// A bearing end has a fixed cap on one side and a moving trailing edge
// on the other. A continuous mesh incorrectly pins both to the cap.
void check_skin(const Structure& structure,const std::vector<SkinCell>& rest,
                const std::vector<SkinCell>& deflected,int id){
    const auto shell=ShellProfile::lookup(structure.spec(),id);
    check(bool(shell),"no geometric control skin");
    const bool fin=id==FinL || id==FinR;
    const auto& servo=structure.wing_state(id==StabR || id==FinR);
    auto point=[&](double y){
        for(const auto& row:shell.rows)if(row.station==y)
            return Vec{row.shift*shell.side,y,std::lerp(row.low,row.high,shell.rudder.x)};
        throw std::runtime_error("missing rudder bearing station");
    };
    const auto pin=fin?point(shell.rudder.y):Vec{shell.tail_pin.x*shell.side,shell.tail_pin.y,shell.tail_pin.z};
    const double sweep=shell.elevator_sweep==0.?shell.tail_sweep:shell.elevator_sweep;
    const Vec axis=(fin?point(shell.rudder.z)-pin:Vec{1.,shell.side*shell.tail_slope,shell.side*sweep}).normalized();
    const double angle=fin?servo.rudder.angle:servo.elevator.angle;
    check(std::abs(angle)>.01,"actuator did not travel");
    bool lower=false,upper=false,tip=false;
    check(rest.size()==deflected.size(),"skin topology changed during travel");
    for(size_t j=0;j<rest.size();++j)if(rest[j].bounds.part==id){
        for(int k=0;k<8;++k){
            const auto p=rest[j].point[k],q=deflected[j].point[k];
            if((q-p).squared()<1.e-12)continue;
            check((turn(p,pin,axis,angle)-q).squared()<1.e-16,"contact vertex off hinge");
            if(!fin){
                tip|=std::abs(std::abs(p.x)-shell.rows.back().station)<1.e-7;
            }else{
                check(p.y>=shell.rudder.y-1.e-7 && p.y<=shell.rudder.z+1.e-7,"fixed fin cap moved");
                check(p.y<=shell.rudder_gap[0]+1.e-7 || p.y>=shell.rudder_gap[1]-1.e-7,"rudder inside tailplane");
                if(p.z>pin.z+(p.y-pin.y)*axis.z/axis.y+.02){
                    lower|=std::abs(p.y-shell.rudder.y)<1.e-7;
                    upper|=std::abs(p.y-shell.rudder.z)<1.e-7;
                }
            }
        }
    }
    check(fin?lower&&upper:tip,"pinned trailing edge or tip");
}

// A trimmed tail sweeps the entire elevator about the rear spar after
// deflection about its own axis. Reversing the order moves the hinge.
void check_incidence(const Airframe& spec,const FlightState& live){
    auto s=std::make_unique<Structure>(spec);
    SystemsState sys{};
    sys.hydraulic={1.,1.};
    Actuators drive{};
    for(int i=0;i<120;++i){
        drive={};drive.pitch=.72;
        s->aerodynamics(live,sys,{},drive,{},0.);
    }
    auto control=std::make_unique<Structure>(*s);
    for(double sign:{1.,-1.}){
        sys.trim_incidence=0.;
        drive={};drive.pitch=.72;
        control->aerodynamics(live,sys,{},drive,{},0.);
        const double neutral=drive.pitch;
        const auto before=collision_skin(*control,live,0.);
        sys.trim_incidence=sign*.026;
        drive={};drive.pitch=.72;
        s->aerodynamics(live,sys,{},drive,{},0.);
        const auto moved=collision_skin(*s,live,0.);
        check(std::abs(s->tail_incidence()-sys.trim_incidence)<1.e-9,"tail carrier not driven");
        check((neutral-drive.pitch)*sign>.105,"missing equivalent trim moment");
        check(before.size()==moved.size(),"trim topology");
        for(size_t i=0;i<moved.size();++i){
            const int part=before[i].bounds.part;
            if(part!=StabL && part!=StabR && part!=FinL)continue;
            const auto pin=ShellProfile::lookup(spec,part).trim_pivot;
            for(int j=0;j<8;++j){
                const auto point=before[i].point[j];
                const auto expected=part==FinL?point:turn(point,pin,{1,0,0},sys.trim_incidence);
                if((moved[i].point[j]-expected).length()>.00008){
                    std::cerr<<"part "<<part<<" d "<<(moved[i].point[j]-expected).length()<<" angle "<<s->wing_state(0).elevator.angle<<"\n";
                    check(false,"wrong bearing or trim applied twice");
                }
            }
        }
    }
    Start start{};
    start.aircraft="B737-800";start.airborne=true;start.hot=true;
    Systems jack(start);
    Commands c=Systems::initial(start);
    c.assist=false;c.elevator_trim=1.;
    auto f=live;
    for(int i=0;i<2;++i){f.engines[i].running=true;f.engines[i].n2=76.;}
    for(int i=0;i<480;++i)jack.update(f,c);
    const auto tilt=jack.state().trim_incidence;
    check(tilt<-.003 && tilt>-.005,"powered trim rate");
    check(jack.state().trim_motor_a>0. && std::abs(jack.state().column.y)<1.e-12,"trim moved column or drew no power");
    DamageEffects cut{};cut.bus_short=true;c.elevator_trim=-1.;
    for(int i=0;i<140;++i)jack.update(f,c,cut);
    check(jack.state().trim_incidence==tilt,"jack back-driven after power loss");
    for(int i=0;i<480;++i)jack.update(f,c);
    check(jack.state().trim_incidence>tilt+.003,"jack failed to resume");
}

struct Sample {double yaw,left,right,load;};
Sample run(const Airframe& spec,const FlightState& f,double left,double right,double demand){
    auto s=std::make_unique<Structure>(spec);
    SystemsState sys{};
    sys.hydraulic={left,right};
    const auto rest=collision_skin(*s,f,0.);
    Actuators actual{};
    for(int i=0;i<96;++i){
        actual={};
        actual.pitch=actual.yaw=demand;
        s->aerodynamics(f,sys,{},actual,{},0.);
    }
    const auto moved=collision_skin(*s,f,0.);
    for(int id:{StabL,StabR,FinL,FinR})
        if(s->part(id).active)check_skin(*s,rest,moved,id);
    const auto& a=s->wing_state(0).rudder;
    const auto& b=s->wing_state(1).rudder;
    if(!spec.twin_fin){
        check(a.angle==b.angle && a.rate==b.rate && a.torque==b.torque && a.power==b.power,
              "two states on one shaft");
        check(std::abs(actual.yaw-a.angle/.417)<1.e-9,"yaw authority diverges from single rudder");
    }
    s->update(f,sys,{});
    return {actual.yaw,a.angle,b.angle,s->part(FinL).air_force.x};
}
}

int main(){
    set_physics_hz(480);
    for(const auto id:{"F-20","MiG-29A","F-5A","J-7G","B737-800","F-15C","J-12","J-10A",
                       "Tu-154","J-8I","F-CK-1A","Trident-1E","A340-313","H-6N","B-52H",
                       "Lightning-F6","Mirage-2000-5","An-22","Su-15TM"}){
        try{
            const auto& spec=airframe(id);
            FlightState f{};
            f.agl_m=f.altitude_m=2500.;
            f.north_mps=f.tas_mps=f.cas_mps=110.;
            f.mach=.335;f.nz=1.;f.qbar_pa=6000.;f.mass_kg=spec.dry_mass;
            if(spec.id=="B737-800")check_incidence(spec,f);
            for(double sign:{-1.,1.}){
                const auto a=run(spec,f,1.,0.,sign),b=run(spec,f,0.,1.,sign);
                check(a.left*sign>0. && a.load*sign<0.,"reversed or unpowered rudder");
                check(std::abs(a.yaw-b.yaw)<1.e-9,"asymmetric net rudder authority");
                if(spec.twin_fin){
                    check(std::abs(a.left-a.right)>.001 && std::abs(a.left-b.right)<1.e-9,
                          "independent fin servos coupled");
                }else check(std::abs(a.load-b.load)<1.e-7,"local force changed with feed swap");
            }
        }catch(const std::exception& e){
            std::cerr<<id<<": "<<e.what()<<'\n';
            return 1;
        }
    }
    std::cout<<"19 types: reversed travel, hydraulic feeds and contact hinges OK\n";
}
