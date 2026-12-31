// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/flight.hpp>

#include <algorithm>
#include <cmath>
#include <filesystem>
#include <iostream>
#include <stdexcept>

using namespace aircombat;
namespace {
void require(bool ok, const char* msg) {
    if (!ok) throw std::runtime_error(msg);
}

struct Rig {
    Dynamics fdm;
    Systems systems;
    Commands cmd;
    DamageEffects fault{};
    const FlightState& s;
    const SystemsState& bus;
    explicit Rig(const Start& start)
        : fdm("data/fdm",start), systems(start), cmd(Systems::initial(start)),
          s(fdm.state()), bus(systems.state()) {}
    void tick(int count=1) {
        for (int i=0;i<count;++i)
            fdm.step(systems.update(s,cmd,fault),35.);
    }
    void report(const char* event) {
        std::cout << event << " t=" << s.time << " alt=" << s.altitude_m
                  << " tas=" << s.tas_mps << " g=" << s.nz << " attitude="
                  << s.roll_deg << "/" << s.pitch_deg << "/" << s.heading_deg
                  << " aoa=" << s.alpha_deg << " climb=" << s.climb_mps
                  << " N2=" << s.engines[0].n2 << "," << s.engines[1].n2
                  << " pitch_cmd=" << bus.controls.pitch << '\n';
    }
};

void cold_launch(Start start) {
    start.airborne = start.hot = false;
    const bool twin=airframe(start.aircraft).engine_count==2;
    Rig r(start);
    r.tick(120);
    require(r.s.wow && r.s.engines[0].thrust_n==0, "cold state");
    r.cmd.run = {true,true};
    r.tick(120);
    require(r.bus.engines[0].blocked==Inhibit::power, "battery interlock");
    r.cmd.battery = true;
    r.cmd.stick.throttle = .7;
    r.tick(120);
    require(r.bus.engines[0].blocked==Inhibit::idle, "idle interlock");
    r.cmd.stick.throttle=0;
    r.tick(2*120);
    require(r.s.engines[0].n2>5 && r.s.engines[1].n2<.1 &&
            r.bus.engines[1].blocked==(twin?Inhibit::waiting:Inhibit::none), "starter ownership");
    // How long a start takes follows from the engine. The second one waits.
    int waited=0;
    for(;waited<45*120 && !(r.s.engines[0].running && r.bus.generator);++waited)r.tick();
    r.report("starter");
    require(waited>5*120 && r.s.engines[0].running && !r.s.engines[1].running && r.s.engines[1].n2<25. &&
            r.bus.generator,"left generator");
    r.tick(32*120);
    require(r.s.engines[1].running==twin && r.bus.hydraulic[1]>.98,"online hydraulics");
    require(r.s.tas_mps<.05 && r.s.fuel_kg<airframe(start.aircraft).fuel_capacity_kg*start.fuel,
            "parked, fuel used");
    r.cmd.gear_down=false;
    r.tick();
    require(r.bus.gear_lock==GearLock::wheels && r.bus.controls.gear==1,"gear ground lock");
    r.cmd.gear_down=true;
    r.cmd.flaps=.5;
    r.tick(3*120);
    r.cmd.stick.throttle=1;
    r.cmd.parking=false;
    r.tick(10);
    require(!r.s.engines[0].afterburner && r.s.engines[0].n2<85,"instant spool");
    double rotate=0, airborne=0, peak=0;
    for(int i=0;i<36*120;++i){
        if (r.s.tas_mps>72 && rotate==0) rotate=r.s.time;
        r.cmd.stick.pitch = rotate==0 ? 0 : std::clamp(.68-.041*r.s.pitch_deg,-.2,.68);
        if (r.s.agl_m>5) {
            if (airborne==0) {
                airborne = r.s.time;
                r.report("airborne");
            }
            r.cmd.gear_down=false;
            r.cmd.flaps=0;
        }
        r.tick();
        peak=std::max(peak,r.s.nz);
    }
    r.report("climb");
    require(rotate>0 && airborne>rotate && r.s.agl_m>120 && r.s.climb_mps>3,"takeoff");
    require(r.s.engines[0].afterburner && r.bus.controls.gear<.01 && peak<7.5,"gear up and wet thrust");
}

void cruise(Start start) {
    auto trimmed = Dynamics::trim("data/fdm", start);
    require(trimmed.has_value(),"trim convergence");
    start = *trimmed;
    std::cout<<"trim angle="<<start.pitch_deg<<" throttle="<<start.starting_power<<" elevator="<<start.elevator_bias<<'\n';
    Rig r(start);
    require(std::abs(r.s.pitch_deg-start.pitch_deg)<.1,"initial pitch");
    const auto& definition=airframe(start.aircraft);
    const double mass=definition.dry_mass+definition.fuel_capacity_kg*start.fuel;
    require(std::abs(r.s.mass_kg-mass)<1,"airframe mass");
    double peak=0;
    for (int i=0;i<120*90;++i) {
        r.tick();
        peak=std::max(peak,std::abs(r.s.altitude_m-start.altitude_m));
    }
    r.report("stabilized");
    std::cout << "peak altitude departure " << peak << '\n';
    require(peak<3 && std::abs(r.s.roll_deg)<1 && std::abs(r.s.nz-1)<.02 &&
            std::abs(r.s.tas_mps-start.tas_mps)<1,"stabilized cruise");
    r.cmd.stick.roll=.38;
    r.tick(65);
    r.report("right bank");
    require(r.s.roll_deg>6 && r.s.roll_deg<90,"right roll");
    r.cmd.stick.roll=0;
    r.cmd.stick.pitch=.7;
    r.tick(85);
    r.report("pull");
    require(r.s.pitch_deg>6 && r.s.nz>2.5,"positive G pull");
}

void trim_envelope(Start start){
    if (start.aircraft=="F-5E") {
        start.fuel=.55;
        Rig r(start);
        const auto& j=r.s.inertia_kg_m2;
        std::cout<<"F-5E clean 55% mass="<<r.s.mass_kg<<" inertia="<<j[0]<<","<<j[1]<<","<<j[2]<<'\n';
        require(std::abs(r.s.mass_kg*9.80665-57821)<60 && std::abs(j[0]-4610)<24 &&
                std::abs(j[1]-52063)<260 && std::abs(j[2]-55317)<277,
                "NASA TM SX-3556 table II clean loading");
    }
    for (const double height : {800., 3800., 6000.}) {
        for (const double fuel : {.3,.95}) {
            start.altitude_m=height;
            start.fuel=fuel;
            start.store_kg=420;
            start.tas_mps=height>5000 ? 205 : 155;
            auto result=Dynamics::trim("data/fdm",start);
            require(result.has_value(),"loaded trim convergence");
            Rig r(*result);
            r.tick(1200);
            require(std::abs(r.s.altitude_m-height)<2 && std::abs(r.s.tas_mps-start.tas_mps)<1,
                    "loaded trim accuracy");
        }
    }
    start.tas_mps=45.;
    require(!Dynamics::trim("data/fdm",start),"impossible trim rejected");
}

void transport_trim(){
    const int prior=physics_hz;
    set_physics_hz(540);
    Start start;
    start.aircraft="B737-800";start.altitude_m=11277.6;
    for(double speed:{200.,220.,232.8,240.}){
        double light=0.;
        for(double fuel:{.45,.75}){
            start.tas_mps=speed;start.fuel=fuel;
            const auto trim=Dynamics::trim("data/fdm",start,balanced_air);
            require(trim && trim->steady_air.sectional,"loaded transport reached a discontinuous throttle derivative");
            require(trim->starting_power>light && trim->starting_power<=1.,"trim ignored carried mass");
            light=trim->starting_power;
        }
    }
    Terrain terrain("data/terrain/strait.acd");
    Mission m;
    m.aircraft=start.aircraft;m.weather=Weather::clear;m.assist=false;m.assist_level=0;
    m.physics_hz=540;m.loadout=3;m.pilot_tolerance=0.;
    auto& initial=m.airborne.emplace();
    initial.height=start.altitude_m-runways()[m.runway].threshold.alt;
    initial.speed=232.8;
    World w("data/fdm",terrain,m);
    const auto& a=w.at(0);
    require(a.initial.steady_air.sectional,"air start discarded the trim solution");
    w.advance(3*w.hz);
    const double rise=a.flight.altitude_m-start.altitude_m;
    const double acceleration=a.flight.tas_mps-initial.speed;
    require(a.alive() && std::abs(rise)<.6 && std::abs(acceleration)<.2,
            "uncommanded departure from transport cruise");
    std::cout<<"Upper branch trim, power "<<a.initial.starting_power<<", alpha "<<a.initial.pitch_deg
             <<", altitude change "<<rise<<" m, speed change "<<acceleration<<" m/s\n";
    set_physics_hz(prior);
}

void asymmetry(Start start){
    start.store_kg = 360;
    Rig r(start);
    r.tick(120);
    const auto mass=r.s.mass_kg;
    r.cmd.stores_kg={0,0};
    r.tick(10);
    require(std::abs((mass - r.s.mass_kg)-360)<.6, "stores affect mass");
    r.cmd.run[0] = false;
    r.cmd.stick.throttle=.84;
    r.tick(3*120);
    r.report("left shutdown");
    if (airframe(start.aircraft).engine_count==1) {
        require(!r.s.engines[1].running && r.s.engines[1].n2==0 &&
                !r.s.engines[0].running && !r.bus.generator,"single-engine total loss");
        r.cmd.stick.throttle=0;
        r.cmd.run[0]=true;
        r.tick(25*120);
        require(r.s.engines[0].running && r.bus.generator && r.s.engines[1].n2==0,
                "single-engine restart");
        return;
    }
    require(!r.s.engines[0].running && r.s.engines[1].running &&
            r.s.engines[1].thrust_n>10000 && r.s.heading_deg<90,"single engine yaw");
    const double fuel=r.s.fuel_kg;
    // The F-5E has no fuel in the wings.
    r.fault.leak_kg_s[r.s.tanks_kg[0]>0.?0:2]=4;
    r.fault.hydro_health[0]=0;
    r.fault.engine_health[1]=0;
    r.tick(2*120);
    require(fuel-r.s.fuel_kg>7.99 && r.bus.hydraulic[0]<.01 && !r.s.engines[1].running,
            "failure propagation");
}

void recovery(Start start) {
    start.altitude_m = 4500;
    start.pitch_deg = airframe(start.aircraft).critical_aoa_deg+2;
    start.tas_mps = 92;
    start.starting_power=.17;
    Rig r(start);
    r.cmd.assist=false;
    r.tick(3);
    r.report("stall");
    require(r.bus.stall,"stall indication");
    r.cmd.stick.pitch = -.5;
    r.cmd.stick.throttle = 1;
    // Measure elapsed time to the same unloaded angle on all three airframes.
    // A fixed wall-clock sample can miss the crossing and the subsequent push.
    for (int ticks=0;ticks<180 && r.s.alpha_deg>=12.;++ticks) r.tick();
    r.report("recover");
    require(!r.bus.stall && r.s.alpha_deg<12 && r.s.altitude_m>4350,"unload to recover");
}
} // namespace

int main(int argc, char** argv){
    if(argc>1) std::filesystem::current_path(argv[1]);
    int failed=0;
    try {transport_trim();}
    catch(const std::exception& e){++failed;std::cout<<"FAILED transport "<<e.what()<<'\n';}
    for (auto id : {"F-20","F-5E","MiG-29A","F-15C","J-7G","J-10A","J-8I","F-CK-1A"}) {
        std::cout << "\n" << id << '\n';
        Start start;
        start.aircraft=id;
        start.ground_m=35.;
        if(start.aircraft=="MiG-29A") start.starting_power=.435;
        for(auto check : {cold_launch,cruise,trim_envelope,asymmetry,recovery}) {
            try { check(start); }
            catch (const std::exception& e) {
                ++failed;
                std::cout << "FAILED " << id << " " << e.what() << '\n';
            }
        }
    }
    return failed;
}
