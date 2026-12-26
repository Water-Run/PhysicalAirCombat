// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/flight.hpp>
#include <cmath>
#include <stdexcept>
#include <utility>

namespace aircombat {
namespace {
double sat(double v) {return std::clamp(v,-1.,1.);}
double move(double x,double target,double speed) {
    return x+std::clamp(target-x,-speed*fixed_dt,speed*fixed_dt);
}
double variate(double phase) {
    // Band-limited gusts, with co-located aircraft sharing the same air.
    return .51*std::sin(phase)+.27*std::sin(2.764*phase+1.87)+
           .148*std::sin(6.213*phase+1.221)+.072*std::sin(10.541*phase+.7);
}
} // namespace

WeatherSample wind_at(const Mission& mission,Geo pos,double time) {
    constexpr double strengths[]={0.,.49,1.87,4.1};
    const double strength=strengths[static_cast<int>(mission.weather)];
    const double x=(pos.lon-120.)*105.,y=(pos.lat-25.)*111.;
    const double p=time*.304+x*.161-y*.19+mission.seed;
    const double a=variate(3.19*p+x+2.73*y);
    const double b=variate(2.34*p-y);
    const double shear=variate(time*5.18+x*27.-y*13.);
    return {strength*(.7*a+.3*b),strength*b,strength*variate(2.11*p+2.*x-y),
            strength*.18*shear};
}

double visibility(const Mission& mission,Geo a,Geo b) {
    const double d=Vec::between(a,b).length();
    if (mission.weather==Weather::clear) return std::exp(-d/84000.);
    const bool storm=mission.weather==Weather::squall;
    const double base=storm?626.:mission.weather==Weather::overcast?1150.:3280.;
    const double top=storm?3350.:mission.weather==Weather::overcast?2600.:4860.;
    const double lo=std::min(a.alt,b.alt),hi=std::max(a.alt,b.alt);
    const double layer=hi-lo>1. ? std::max(0.,std::min(hi,top)-std::max(lo,base))/(hi-lo) :
                                    (lo>=base && lo<top?1.:0.);
    const double extinction=storm?1./280.:mission.weather==Weather::overcast?1./530.:1./3900.;
    return std::exp(-d*(1./(storm?12600.:58500.)+layer*extinction));
}

AircraftSlot::AircraftSlot(int index,int faction,Control pilot,const std::string& root,
                           const Start& start,const Mission& mission)
    : id(index),team(faction),control(pilot),spec(airframe(start.aircraft)),initial(start),
      dynamics(root,start),systems(start),elastic(spec),structure(spec),
      commands(Systems::initial(start)),flight(dynamics.state()) {
    Registry registry;
    register_initial_aircraft(registry);
    const auto* profile=registry.find(start.aircraft);
    if(!profile) throw std::invalid_argument("Unregistered airframe");
    if(profile->seat==Seat::player) modes.emplace(*profile);
    if(pilot!=Control::computer && !modes) throw std::invalid_argument("AI-only seat");
    commands.assist=mission.assist || control==Control::computer;
    avionics.set_loadout(mission,spec);
    commands.stores_kg=avionics.weight();
    input.touch.throttle=commands.stick.throttle;
    task.hold_height=flight.altitude_m;
    task.hold_heading=flight.heading_deg;
    wheels=flight.wow;
    canopy_target=canopy=!start.hot&&!start.airborne?1:0;
}

void AircraftSlot::command(std::string_view key,double value) {
    if(!std::isfinite(value))throw std::invalid_argument("Invalid command value");
    const bool on=value>.5;
    auto& f=commands;
    auto& v=avionics;
    if(key=="power")f.battery=on;
    else if(key=="start") {
        if(on){
            f.battery=true;
            input.touch.throttle=0;
            f.stick.throttle=0;
            canopy_target=0;
            if(flight.wow) f.parking=true;
        }
        std::fill_n(f.run.begin(),spec.engine_count,on);
    }
    else if(key=="engine1") f.run[0]=on;
    else if(key=="engine2" && spec.engine_count>1) f.run[1]=on;
    else if(key=="parking") f.parking=on;
    else if(key=="canopy") {if(flight.wow && flight.tas_mps<15.)canopy_target=on?1.:0.;}
    else if(key=="gear") {
        if(on || (!flight.wow && flight.agl_m>spec.gear_height_m+.75))f.gear_down=on;
    }
    else if(key=="flaps")f.flaps=saturate(value);
    else if(key=="airbrake")f.speed_brake=on?1.:0.;
    else if(key=="trim")f.elevator_trim=sat(value);
    else if(key=="assist")f.assist=on;
    else if(key=="split")f.split=sat(value);
    else if(key=="radar")v.radar=on;
    else if(key=="arm")v.armed=on;
    else if(key=="lock")v.lock_request=on;
    else if(key=="mode") {
        if(value!=std::trunc(value) || value<1 || value>7) throw std::invalid_argument("Mode outside 1-7");
        if (modes && !modes->select(static_cast<int>(value)))return;
        v.mode=static_cast<Mode>(static_cast<int>(value));
        if(v.mode==Mode::navigation || v.mode==Mode::ground) {
            v.selected=-1;v.lock_request=v.locked=false;v.quality=0;
        } else if(v.mode!=Mode::seeker) v.radar=true;
    }
    else if(key=="next_weapon")v.cycle_weapon();
    else if(key=="next_track")v.cycle_track();
    else if(key=="look_az")v.sight_azimuth=std::clamp(value,-150.,150.);
    else if(key=="look_el")v.sight_elevation=std::clamp(value,-72.,85.);
    else if(key=="level" && (!on || !flight.wow)){
        task.autopilot=on;
        task.hold_height=flight.altitude_m;
        task.hold_heading=flight.heading_deg;
    }
    else if(key=="level")return;
    else if(key=="extinguish") {
        const int n=value<1.5?0:1;
        if(task.bottles[n] && n<spec.engine_count){
            task.bottles[n]=false; f.run[n]=false;structure.suppress(n);
        }
    }
    else if(key=="center") mobile.recenter();
    else if(key=="eject")enter_wreck(End::ejected);
    else throw std::invalid_argument("Unknown aircraft command");
}

void AircraftSlot::steer(const Mission& mission,Terrain& atlas) {
    const auto before=flight;
    if(control!=Control::computer){
        if(input.center){mobile.recenter();input.center=false;}
        if(input.pose) {
            auto orientation=*input.pose;
            orientation.time_s=life;
            mobile.observe(orientation);
            input.pose.reset();
        }
        commands.stick=mobile.update(life,fixed_dt,input.touch);
        commands.brake=input.brakes;
        avionics.trigger=input.trigger;
        auto& a=commands.stick;
        if(task.autopilot && (std::abs(a.roll)>.18 || std::abs(a.pitch)>.18 ||
            !systems.state().powered || before.wow))task.autopilot=false;
        if(task.autopilot) {
            const double roll_target=std::clamp(1.4*signed_deg(task.hold_heading-before.heading_deg),-24.,24.);
            a.roll=sat(.018*(roll_target-before.roll_deg)-.158*before.p_rad_s);
            const double climb_target=std::clamp((task.hold_height-before.altitude_m)*.095,-12.,12.);
            a.pitch=sat(.011*(climb_target-before.climb_mps)-.22*before.q_rad_s);
            a.yaw=0;
        }
    }
    if(structure.pilot().incapacitated) {
        commands.stick.roll=commands.stick.pitch=commands.stick.yaw=0.;
        avionics.trigger=false;
    }
    canopy=move(canopy,canopy_target,.224);
    if(before.tas_mps>15.)canopy_target=0.;
    const auto& damage=structure.effects();
    auto a=systems.update(before,commands,damage);
    elastic.couple(a.aero);
    if(damage.gear_fault && (structure.part(GearL).detached||structure.part(GearR).detached))
        a.gear=std::min(a.gear,.987);
    const auto gust=wind_at(mission,geo(),life);
    a.gust_north=gust.north;a.gust_east=gust.east;a.gust_up=gust.up;
    const double elevation=atlas.surface(flight.latitude_deg,flight.longitude_deg);
    flight=dynamics.step(a,elevation);
    elastic.step(flight,a,structure.wing_integrity(),gust.shear);
    structure.update(flight,systems.state(),elastic.state());
    for (int i=0;i<3;++i) {
        const auto& wheel=flight.wheels[i];
        const auto size=i==0?.243:.368;
        rotation[i]=std::fmod(rotation[i]+fixed_dt*wheel.speed_mps/size,2*std::numbers::pi);
    }
    if (model()=="F-14B" || model()=="F-111F" || model()=="MiG-23MLD" ||
        model()=="MiG-27K" || model()=="Tu-22M3" || model()=="B-1B") {
        const double target=a.gear>.1?0.:saturate((flight.mach-.43)/.95);
        if(damage.hydro_health[0]>.3) sweep=move(sweep,target,.111);
    }
    life+=fixed_dt;
}

void AircraftSlot::enter_wreck(End why) {
    if(!alive())return;
    end=why;impact_time=life;
    commands.run.fill(false);
    commands.battery=false;
    avionics.power_down();
}
void AircraftSlot::move_wreck(Terrain& atlas) {
    auto& f=flight;
    const double floor=atlas.surface(f.latitude_deg,f.longitude_deg);
    const bool water=floor<=0;
    const double radius=water?-.42:spec.gear_height_m*.364;
    const bool grounded=f.altitude_m<=floor+radius+.002;
    f.time=life+=fixed_dt;
    if(grounded){
        if(end==End::ejected || end==End::outside || end==End::invalid) {
            // Keep the original reason visible in the debrief.
        } else if(water)end=End::water;
        if (f.climb_mps<-4.)f.climb_mps*=-.126;
        else f.climb_mps=0;
        f.roll_deg=move(f.roll_deg,0.,46.);
        f.pitch_deg=move(f.pitch_deg,-3.7,59.);
    } else {
        f.climb_mps-=gravity*fixed_dt;
        f.roll_deg=signed_deg(f.roll_deg+fixed_dt*(f.p_rad_s/radians+16.));
        f.pitch_deg=move(f.pitch_deg,-52.,21.);
    }
    const double speed=std::hypot(f.east_mps,f.north_mps);
    const double loss=grounded?(water?4.8:.407):.025;
    const double damp=std::max(0.,1.-fixed_dt*(loss+ (grounded?3.75:0.)/std::max(.1,speed)));
    f.east_mps*=damp; f.north_mps*=damp;
    const auto next=(velocity()*fixed_dt).added_to(geo());
    f.latitude_deg=next.lat;f.longitude_deg=next.lon;
    f.altitude_m=std::max(next.alt,floor+radius);
    f.agl_m=f.altitude_m-floor;
    f.tas_mps=velocity().length();f.cas_mps=f.tas_mps;
    f.wow=grounded;
    for(auto& e:f.engines){
        e.n2*=.996;e.n1*=.996;e.fuel_kg_h=e.thrust_n=0;
        e.running=e.afterburner=false;
    }
}
} // namespace aircombat
