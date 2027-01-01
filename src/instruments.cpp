// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/instruments.hpp>
#include <algorithm>
#include <cmath>

namespace aircombat {
namespace {
double approach(double v,double x,double time){
    return v+(x-v)*(-std::expm1(-fixed_dt/std::max(.001,time)));
}
double angles(double v,double x,double time){return signed_deg(v+approach(0.,signed_deg(x-v),time));}
double gyro_drive(double speed,double electric){
    return approach(speed,electric,electric>.25?3.76:26.);
}
constexpr unsigned alarm_mask=annunciation(Notice::fire_left)|annunciation(Notice::fire_right)|
    annunciation(Notice::stall)|annunciation(Notice::pull_up)|annunciation(Notice::limit);
}

Equipment::Equipment(const Airframe& a,const FlightState& s,bool hot):spec_(a){
    align(s,hot);
}

void Equipment::align(const FlightState& s,bool hot){
    readings_={};warnings_={};timers_.fill(0.);closure_=0.;test_=false;
    auto& d=readings_;
    d.airspeed=last_speed_=s.cas_mps;
    d.altitude=s.altitude_m;d.radar_height=last_height_=std::max(0.,s.agl_m);
    d.climb=s.climb_mps;d.mach=s.mach;
    d.roll=s.roll_deg;d.pitch=s.pitch_deg;d.heading=s.heading_deg;
    d.alpha=s.alpha_deg;d.beta=s.beta_deg;d.dynamic_pressure=s.qbar_pa;
    d.static_pressure=s.static_pressure_pa;
    d.gyro_speed=d.warmup=hot?1.:0.;
    d.air_data=true;d.attitude_valid=hot;d.radar_valid=hot && s.agl_m<1550.;
    // NG centre instrument panel and the F-CK-1A upper auxiliary pair.
    // The cockpit builder uses eye-relative coordinates. Retain that datum
    // when mapping the face to its supporting structural cell.
    if(spec_.id=="B737-800")d.standby={d.roll,d.pitch,d.gyro_speed,true,hot,{-.17,.039,-15.94},true};
    if(spec_.id=="F-CK-1A")
        d.standby={d.roll,d.pitch,d.gyro_speed,true,hot,spec_.eye+Vec{.1332,-.2525,-.69945},true};
}

void Equipment::watch(Notice code,bool condition,double trip,double clear){
    auto& state=warnings_;
    auto& time=timers_[unsigned(code)];
    const auto bit=annunciation(code);
    const bool existing=(state.visible&bit)!=0;
    if(existing==condition){time=0.;return;}
    time+=fixed_dt;
    if(time<(existing?clear:trip))return;
    time=0.;
    if(existing){
        state.visible&=~bit;
        state.muted&=~bit;
    }else state.visible|=bit;
}

void Equipment::acknowledge(){
    // Master caution silences the current caution group. Immediate hazards
    // remain audible while present. A fresh occurrence re-arms the channel.
    warnings_.muted|=warnings_.visible&~alarm_mask;
}

void Equipment::update(const FlightState& f,const SystemsState& bus,const Structure& structure,bool wheels){
    auto& d=readings_;
    const double nose=structure.part(Nose).integrity();
    const double electric=bus.powered?saturate(bus.bus_volts/26.):0.;
    d.gyro_speed=gyro_drive(d.gyro_speed,electric);
    d.warmup=approach(d.warmup,electric, electric>.25 ? 1.23:.43);
    d.air_data=nose>.33;
    d.attitude_valid=d.gyro_speed>.51 && structure.part(Keel).integrity()>.53;
    d.radar_valid=d.warmup>.65 && nose>.556 && f.agl_m<1550. && std::abs(f.roll_deg)<58. &&
        std::abs(f.pitch_deg)<53.;
    // Pneumatic instruments respond independently of the electric bus.
    // Restricted lines increase the lag and an isolated port traps pressure.
    const double permeability=saturate((nose-.31)/.6);
    if(permeability>.001){
        const double k=1./(permeability*permeability);
        d.dynamic_pressure=approach(d.dynamic_pressure,f.qbar_pa,.101*k);
        d.static_pressure=approach(d.static_pressure,f.static_pressure_pa,.121*k);
        d.airspeed=approach(d.airspeed,f.cas_mps,.115*k);
        d.mach=approach(d.mach,f.mach,.198*k);
        d.altitude=approach(d.altitude,f.altitude_m,.137*k);
        d.climb=approach(d.climb,f.climb_mps,.413*k);
    }else d.climb=approach(d.climb,0.,1.34);
    // Vane torque falls with dynamic pressure. At taxi speed even a small
    // tailwind can put raw atan2 near its +/-180 degree seam. The physical
    // vane bears on a stop and cannot make a full revolution.
    const double forward=f.tas_mps*std::cos(f.alpha_deg*radians)*std::cos(f.beta_deg*radians);
    const double dynamic=saturate((f.qbar_pa-72.)/188.);
    const double authority=dynamic*dynamic*(3.-2.*dynamic)*saturate((forward-6.)/10.);
    if(d.warmup>.31 && d.air_data){
        const double incidence=authority*std::clamp(f.alpha_deg,-14.,43.);
        const double side=authority*std::clamp(f.beta_deg,-32.,32.);
        d.alpha=approach(d.alpha,incidence,.073+.205*(1.-authority));
        d.beta=approach(d.beta,side,.081+.184*(1.-authority));
    }else{
        d.alpha=approach(d.alpha,0.,.372);d.beta=approach(d.beta,0.,.33);
    }
    if(d.attitude_valid){
        d.roll=angles(d.roll,f.roll_deg,.023);
        d.pitch=angles(d.pitch,f.pitch_deg,.023);
        d.heading=wrap_deg(angles(d.heading,f.heading_deg,.036));
    }
    if(d.standby.installed){
        // Separate bearing and rotor on the same simulated bus. Loss of
        // display power does not stop a free-running mechanical gyro.
        auto& backup=d.standby;
        const auto& section=structure.part(Nose);
        const int seat=MaterialGrid::at(section,backup.socket);
        backup.mounted=section.active && !section.detached && structure.volume(Nose).strain[seat]<1.f;
        backup.speed=gyro_drive(backup.speed,backup.mounted?electric:0.);
        backup.valid=backup.mounted && backup.speed>.51;
        if(backup.valid){
            const double lag=.023/backup.speed;
            backup.roll=angles(backup.roll,f.roll_deg,lag);
            backup.pitch=angles(backup.pitch,f.pitch_deg,lag);
        }
    }
    d.acceleration=approach(d.acceleration,(d.airspeed-last_speed_)/fixed_dt,.214);
    last_speed_=d.airspeed;
    if(d.radar_valid){
        const double target=std::max(0.,f.agl_m-spec_.gear_height_m+.113);
        d.radar_height=approach(d.radar_height,target,.062);
    }
    closure_=approach(closure_,std::clamp((last_height_-f.agl_m)/fixed_dt,-230.,230.),.184);
    last_height_=f.agl_m;
    if(!bus.powered){
        timers_.fill(0.);warnings_={};
        return;
    }
    const bool air=!f.wow && f.agl_m>spec_.gear_height_m+.7;
    const bool established=bus.generator || air;
    const bool safe_gear=bus.gear_least>=1. && bus.gear_lock!=GearLock::broken;
    const bool approach_config=wheels && safe_gear && bus.controls.flaps>.21 && closure_<9.;
    const bool descent=closure_>8.7 && f.agl_m<closure_*4.4+12.;
    const double escape=std::max(.0,-f.climb_mps);
    const double recovery=escape*.85+escape*escape/(2.*gravity*std::max(1.,spec_.limit_g*.62-1.));
    const bool approaching=air && !approach_config && f.tas_mps>35.;
    watch(Notice::pull_up,approaching && (descent || f.agl_m<recovery),.12,.58);
    watch(Notice::stall,air && bus.stall,.084,.317);
    watch(Notice::limit,air && bus.over_g,.045,.535);
    bool fire[2]{},lost[2]{},oil=false;
    for(int i=0;i<spec_.engine_count;++i) {
        const auto& motor=structure.part(engine_part(i));
        const auto& e=f.engines[i];
        fire[i%2]|=motor.fire>.083 && !motor.detached;
        lost[i%2]|=motor.detached || bus.engines[i].stage==EngineStage::failed || (air && !e.running);
        oil|=e.running && e.n2>63 && e.oil_psi<7.5;
    }
    watch(Notice::fire_left,fire[0],.076,.501);
    watch(Notice::fire_right,fire[1],.076,.501);
    watch(Notice::hydraulic,established && std::min(bus.hydraulic[0],bus.hydraulic[1])<.369,2.16,1.24);
    watch(Notice::engine_left,lost[0],.71,1.31);
    watch(Notice::engine_right,lost[1],.71,1.31);
    watch(Notice::gear,bus.gear_lock==GearLock::broken ||
          (air && !safe_gear && f.agl_m<176. && f.climb_mps< -1.9 && f.cas_mps<137.),.83,1.0);
    watch(Notice::oil,oil,1.44,.641);
    watch(Notice::generator,air && !bus.generator,.509,.716);
    watch(Notice::fuel,bus.low_fuel,.68,1.46);
    watch(Notice::data,!d.air_data || (air && !d.attitude_valid),.232,.729);
    watch(Notice::pressure,established && bus.bus_volts<21.2,1.1,.942);
    watch(Notice::test,test_,.003,.001);
    auto& w=warnings_;
    const unsigned audible=w.visible&~w.muted;
    w.master_warning=(w.visible&alarm_mask)!=0 || test_;
    w.master_caution=(audible&~alarm_mask)!=0;
    Notice priority=Notice::quiet;
    for(unsigned i=1;i<unsigned(Notice::count);++i)if(audible&(1u<<i)){priority=Notice(i);break;}
    w.age=priority==w.active?w.age+fixed_dt:0.;
    w.active=priority;
}
} // namespace aircombat
