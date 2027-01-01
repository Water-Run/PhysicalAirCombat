// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/flight.hpp>
#include "../src/frame_jobs.hpp"
#include <algorithm>
#include <array>
#include <atomic>
#include <chrono>
#include <cmath>
#include <filesystem>
#include <iostream>
#include <stdexcept>
#include <string_view>
#include <thread>
#include <utility>
#include <vector>

using namespace aircombat;
namespace {
void require(bool ok,const char* msg) {
    if(!ok)throw std::runtime_error(msg);
}
bool event(const World& w,const char* key){
    for(const auto& e:w.history)if(e.name==key)return true;
    return false;
}
void trace(World& w) {
    std::cout<<"time="<<w.time()<<" obj="<<w.objective<<" activity="<<w.objects.size()<<'\n';
    for(auto& o:w.slots){
        auto& p=*o;auto& f=p.flight;
        std::cout<<"  "<<p.id<<" "<<p.model()<<" agl="<<f.agl_m<<" tas="<<f.tas_mps
            <<" roll="<<f.roll_deg<<" hdg="<<f.heading_deg<<" pitch="<<f.pitch_deg
            <<" target="<<p.avionics.selected<<" tracks="<<p.avionics.contacts.size()
            <<" brain="<<p.task.behavior<<" alive="<<p.alive()<<'\n';
    }
}
void same(World& serial,World& concurrent){
    constexpr int n=Structure::surface_width*Structure::surface_height*4;
    std::vector<float> ref(n),sample(n);
    require(serial.tick==concurrent.tick && serial.serial==concurrent.serial &&
            serial.history.size()==concurrent.history.size(),"ordered publication changed");
    for(unsigned j=0;j<serial.history.size();++j){
        const auto& a=serial.history[j];const auto& b=concurrent.history[j];
        require(a.name==b.name && a.sequence==b.sequence && a.actor==b.actor &&
                a.tick==b.tick && a.fraction==b.fraction && a.value==b.value,
                "event order changed");
    }
    require(serial.slots.size()==concurrent.slots.size() && serial.debris.size()==concurrent.debris.size(),
            "different bodies");
    for(size_t i=0;i<serial.debris.size();++i){
        const auto& a=serial.debris[i];const auto& b=concurrent.debris[i];
        require(a.serial==b.serial && a.mass==b.mass && a.fuel==b.fuel &&
                a.pos.lat==b.pos.lat && a.pos.lon==b.pos.lon && a.pos.alt==b.pos.alt &&
                (a.vel-b.vel).squared()==0. && (a.spin-b.spin).squared()==0.,"debris state changed");
    }
    require(serial.wreckage.size()==concurrent.wreckage.size(),"different shard groups");
    for(size_t i=0;i<serial.wreckage.size();++i){
        const auto& a=serial.wreckage[i];const auto& b=concurrent.wreckage[i];
        require(a.serial==b.serial && a.shards.size()==b.shards.size() &&
                a.mass()==b.mass() && a.energy()==b.energy(),"fragment balance changed");
    }
    for(int i=0;i<int(serial.slots.size());++i){
        const auto& a=serial.at(i);const auto& b=concurrent.at(i);
        require(a.flight.latitude_deg==b.flight.latitude_deg &&
                a.flight.longitude_deg==b.flight.longitude_deg &&
                a.flight.altitude_m==b.flight.altitude_m &&
                a.flight.mass_kg==b.flight.mass_kg && a.flight.fuel_kg==b.flight.fuel_kg && a.end==b.end &&
                a.flight.east_mps==b.flight.east_mps && a.flight.north_mps==b.flight.north_mps &&
                a.flight.climb_mps==b.flight.climb_mps && a.flight.nz==b.flight.nz &&
                a.contact_energy==b.contact_energy &&
                a.structure.broken_links()==b.structure.broken_links(),
                "flight state changed with concurrent loads");
        a.structure.field(ref.data(),a.flight);
        b.structure.field(sample.data(),b.flight);
        require(ref==sample,"material snapshot mismatch");
    }
}
void independent_clocks(Terrain& t){
    const int previous_rate=physics_hz;
    const double previous_dt=fixed_dt;
    // Start and join in this order so that the old shared clock fails
    // deterministically, without relying on a simultaneous write.
    set_physics_hz(120);
    fixed_dt*=.375;
    const double short_step=fixed_dt;
    std::thread other([]{set_physics_hz(540);});
    other.join();
    require(physics_hz==120 && fixed_dt==short_step,"a second session changed an input interval");

    FrameWorkers pool(2);
    for(int hz:{120,540,720,240}){
        set_physics_hz(hz);
        for(double part:{1.,.25,.37}){
            const double duration=part/hz;
            fixed_dt=duration;
            pool.run<3>([hz,duration](unsigned){
                require(physics_hz==hz && fixed_dt==duration,"worker lost a partial step");
            });
        }
    }
    // A separate test field can cross a wheel contact while a second
    // field is flying a different rate. Match each to its own serial run.
    Mission a,b;
    a.aircraft="MiG-29A";a.wingman="Tu-144D";a.scenario=Scenario::formation;a.physics_hz=120;
    b.aircraft="J-7G";b.scenario=Scenario::runway;b.physics_hz=540;
    a.weather=b.weather=Weather::clear;
    World slow("data/fdm",t,a),fast("data/fdm",t,b);
    World first("data/fdm",t,a),second("data/fdm",t,b);
    slow.advance(60);fast.advance(270);
    std::exception_ptr failure;
    std::jthread peer([&]{
        try {second.advance(270);}
        catch(...){failure=std::current_exception();}
    });
    first.advance(60,&pool);
    peer.join();
    if(failure)std::rethrow_exception(failure);
    same(slow,first);
    same(fast,second);
    physics_hz=previous_rate;
    fixed_dt=previous_dt;
}
// The encoder pool can serve several phases of the same tick. Check
// re-use after a callback fails and compare ordered material snapshots
// against a second world without a pool.
void parallel_loads(Terrain& t) {
    independent_clocks(t);
    for(unsigned workers:{0u,1u,3u,max_frame_workers}){
        FrameWorkers jobs(workers);
        std::array<std::atomic<unsigned>,9> calls{};
        bool failed=false;
        try {
            jobs.for_each(3,[](unsigned i){if(i==0)throw std::runtime_error("test");});
        } catch(const std::runtime_error&){failed=true;}
        require(failed,"worker failure not returned to the owner");
        for(unsigned count=0;count<=calls.size();++count){
            for(auto& counter:calls)counter=0;
            jobs.for_each(count,[&](unsigned i){++calls.at(i);});
            for(unsigned i=0;i<calls.size();++i)
                require(calls[i]==unsigned(i<count),"aircraft skipped or advanced twice");
        }
        Mission m;
        m.aircraft="F-15C";m.scenario=Scenario::formation;
        m.physics_hz=480;m.weather=Weather::thunder;m.weather_seed=8107;m.loadout=3;
        World serial("data/fdm",t,m),concurrent("data/fdm",t,m);
        for(int batch=0;batch<18;++batch){
            for(auto* w:{&serial,&concurrent}){
                if(batch==2)w->command(0,"gear",1.);
                if(batch==5)w->fault(1,RootR,.14,false);
                if(batch==6)w->fault(2,RootL,.12,false);
                if(batch==9)w->command(0,"gear",0.);
                if(batch==15)w->at(2).enter_wreck(End::wreck);
            }
            serial.advance(12);
            concurrent.advance(12,&jobs);
            same(serial,concurrent);
        }
    }
}
// One aircraft hits the ground while the others fly on, and two aircraft
// collide. Both shorten the step for everyone, and neither may depend on
// the number of threads.
void parallel_wrecks(Terrain& t) {
    FrameWorkers jobs(max_frame_workers);
    {
        Mission m;
        m.aircraft="F-20";m.scenario=Scenario::formation;m.physics_hz=540;m.weather=Weather::thunder;
        World serial("data/fdm",t,m),concurrent("data/fdm",t,m);
        for(auto* w:{&serial,&concurrent}){
            auto& a=w->at(1);
            a.flight.altitude_m-=a.flight.agl_m-22.;a.flight.agl_m=22.;
            a.enter_wreck(End::wreck);
            w->fault(1,RootL,1.7);
        }
        for(int batch=0;batch<24;++batch){
            serial.advance(30);
            concurrent.advance(30,&jobs);
            same(serial,concurrent);
        }
        require(serial.at(1).contact_energy>0. || serial.at(1).structure.broken_links()>0,"wreck met no ground");
    }
    {
        Mission m;
        m.aircraft="J-7G";m.physics_hz=540;m.weather=Weather::clear;
        m.test.kind=TestConditions::Kind::flight;
        m.test.crossing=true;m.test.height=900.;m.test.speed=210.;m.test.offset=1.;m.test.vertical=.7;
        m.test.peer=TestConditions::Peer{"J-12",230.,0.,90.,0.,1.,1.};
        World serial("data/fdm",t,m),concurrent("data/fdm",t,m);
        for(int batch=0;batch<28;++batch){
            serial.advance(27);
            concurrent.advance(27,&jobs);
            same(serial,concurrent);
        }
        require(std::any_of(serial.history.begin(),serial.history.end(),
            [](const auto& e){return e.name=="collision";}),"pair did not meet");
    }
}
// A wreck leaves the flight model but not the weather. Its pressure and
// temperature continue from the last flying step. Heat thins the air near
// the ground and lifts the column, so that it is denser far above. Loose
// parts have to slow down accordingly.
void wreck_air(Terrain& t) {
    for(double height:{1600.,9600.}){
        std::array<double,2> density{},drift{};
        for(int hot:{0,1}){
            Mission m;
            m.aircraft="F-20";m.scenario=Scenario::free;m.physics_hz=360;m.weather=Weather::overcast;
            m.measured=true;m.temperature=hot?38.:-12.;m.pressure_msl=1004.;
            m.airborne.emplace();m.airborne->height=height;m.airborne->speed=210.;
            World w("data/fdm",t,m);
            w.advance(30);
            auto& a=w.at(0);
            const auto before=a.flight;
            a.enter_wreck(End::wreck);
            w.fault(0,RootL,1.7);
            w.advance(1);
            const auto& f=a.flight;
            require(std::abs(f.static_pressure_pa/before.static_pressure_pa-1.)<.001 &&
                    std::abs(f.static_air_c-before.static_air_c)<.1 &&
                    std::abs(f.sound_mps/before.sound_mps-1.)<.001,"air jumps when the flight model ends");
            w.advance(240);
            const auto air=air_at(m,a.geo(),w.time(),a.initial.ground_m);
            require(std::abs(f.static_pressure_pa/air.pressure_pa-1.)<.002 &&
                    std::abs(f.static_air_c-air.temperature_c)<.3,"wreck and its surroundings read different air");
            density[hot]=air.density;
            require(!w.debris.empty(),"no loose part to compare");
            drift[hot]=w.debris.front().vel.length();
        }
        const bool thinner=density[1]<density[0];
        require(thinner==(height<5000.),"column does not follow the observed temperature");
        require((drift[1]>drift[0])==thinner,"loose parts ignore the density of the day");
        std::cout<<"air at "<<height<<" m, cold and hot: density "<<density[0]<<' '<<density[1]
                 <<", part speed "<<drift[0]<<' '<<drift[1]<<'\n';
    }
}
// An operation without effect says why, and the log does not claim that it
// happened. Allowed ones are recorded as before.
void refused_operations(Terrain& t) {
    Mission parked,flying;
    parked.aircraft=flying.aircraft="F-20";parked.scenario=Scenario::runway;
    World ground("data/fdm",t,parked),air("data/fdm",t,flying);
    ground.advance(4);air.advance(4);
    const auto ask=[&](World& w,const char* key,double value,std::string_view why){
        const auto before=w.history.size();
        const bool down=w.at(0).commands.gear_down;
        w.command(0,key,value);
        require(w.history.size()==before+1,"operation left no trace");
        const auto& e=w.history.back();
        require(why.empty()?e.name==key && e.cause.empty():
                e.name=="refused" && e.operation==key && e.cause==why,"wrong answer to an operation");
        if(!why.empty())require(w.at(0).commands.gear_down==down,"a refused operation took effect");
    };
    ask(ground,"gear",0.,"on_ground");
    ask(ground,"flare",1.,"on_ground");
    ask(ground,"jettison",1.,"on_ground");
    ask(ground,"level",1.,"on_ground");
    ask(ground,"canopy",1.,{});
    ask(air,"canopy",1.,"airborne");
    ask(air,"gear",1.,{});
    ask(air,"level",1.,{});
    air.at(0).avionics.flares=0;
    ask(air,"flare",1.,"used");
    ask(air,"extinguish",1.,{});
    ask(air,"extinguish",1.,"used");
    ask(air,"extinguish",2.,"not_fitted");
    ask(air,"jettison",1.,air.at(0).avionics.weight()[0]>0.?"":"nothing");
    air.advance(4);
    ask(air,"jettison_tanks",1.,"nothing");
    ask(air,"next_track",1.,"nothing");
}
void trimmed_transport(Terrain& terrain) {
    // Measure at the elastic axis so twist is not counted as heave.
    auto tip=[](const AircraftSlot& slot){
        const auto& edge=slot.structure.wing_state(0).edge.back();
        return std::lerp(edge.front.y,edge.rear.y,.383);
    };
    double light=0.;
    for(double fuel:{.25,.75}){
        Mission m;m.aircraft="B737-800";m.fuel=fuel;m.scenario=Scenario::runway;m.weather=Weather::clear;
        World w("data/fdm",terrain,m);
        const auto& jet=w.at(0);
        const double parked=tip(jet);
        // The tail stands where the trim and the flaps ask for it.
        const auto& state=jet.systems.state();
        require(parked<light-.01 && std::abs(jet.structure.tail_incidence()-state.trim_incidence-
                    tail_trim(jet.spec).follow(state.controls.flaps))<1.e-12,
                "parked wing omitted its load or moved the stabilizer");
        light=parked;
        for(int i=0;i<30;i++){
            w.advance(9);
            require(std::abs(tip(jet)-parked)<.015,"unforced wing oscillation from parked spawn");
        }
    }
    for(double fuel:{.35,.75}){
        Mission m;m.aircraft="B737-800";m.fuel=fuel;m.assist=false;m.weather=Weather::clear;
        World w("data/fdm",terrain,m);
        const auto& jet=w.at(0);
        const auto& state=jet.systems.state();
        const auto& carrier=jet.structure;
        const double initial=jet.initial.elevator_bias;
        const double rate=SystemsState::stabilizer_gain/tail_trim(jet.spec).travel;
        const double incidence=carrier.tail_incidence();
        const auto& mode=jet.elastic.state().wing[0];
        require(tip(jet)>.1 && std::abs(tip(jet)-(mode.bend_m-mode.second_m))<.0001,
                "unloaded wing rails in first airborne snapshot");
        require(jet.initial.steady_air.sectional && std::abs(initial)>.001,"missing transport trim solution");
        require(std::abs(initial+incidence*rate)<1.e-10 && incidence==state.trim_incidence,
                "air start moment missing from stabilizer");
        require(std::abs(state.manual_trim.y-jet.commands.elevator_trim)<1.e-12,
                "air start trim wheel is not synchronized");
        for(int side=0;side<2;++side)
            require(std::abs(carrier.wing_state(side).elevator.angle)<1.e-10,
                    "stabilizer trim left elevator offset");
        w.advance(54);
        require(std::abs(carrier.tail_incidence()-incidence)<1.e-10 && state.trim_motor_a==0. &&
                std::abs(state.column.y)<1.e-10,"uncommanded trim movement");
        require(std::abs(jet.flight.q_rad_s)<.01,"pitch impulse at trim handover");
    }
}
void scenario_grid(Terrain& terrain) {
    for (const char* model:{"F-20","MiG-29A","F-15C","J-7G","J-10A","J-8I","F-CK-1A"}) for (int weather=0;weather<4;++weather) {
        Mission m;m.aircraft=model;m.weather=Weather(weather);
        World w("data/fdm",terrain,m);
        auto& f=w.at(0).flight;
        const auto& jet=w.at(0);
        const auto& flex=jet.elastic.state().wing;
        require(std::abs(flex[0].root_moment_nm)>1. && std::abs(flex[1].root_moment_nm)>1.,
                "air start left both spars unstressed");
        const auto left=jet.structure.wing_state(0).elevator.angle;
        require(std::abs(left-jet.structure.wing_state(1).elevator.angle)<1.e-9 &&
                std::abs(left-jet.initial.elevator_bias*(jet.spec.canard?1.:-1.)*.406)<1.e-9,
                "air start omitted the trimmed stabilator incidence");
        require(std::abs(f.beta_deg)<.05 && std::abs(f.tas_mps-170.)<.05,"wind-aligned spawn");
        for(const auto& wheel:f.wheels)
            require(!wheel.down && wheel.load_n==0 && wheel.compression_m==0,"airborne wheel carries load");
        w.advance(1200);
        require(w.at(0).structure.broken_links()==0,"intact cruise fractured a load path");
        if(!weather)require(std::abs(f.altitude_m-2410.-runways().front().threshold.alt)<.5,
                            "steady airfoil loads changed the zero-wind trim");
        require(std::abs(f.roll_deg)<2 &&
                std::abs(f.altitude_m-2410.-runways().front().threshold.alt)<3,"wind regression");
    }
    for (const char* model:{"F-20","MiG-29A","F-15C","J-7G","J-10A","J-8I","F-CK-1A"})for (int kind=0;kind<9;++kind) {
        Mission m; m.aircraft=model;m.scenario=Scenario(kind);m.weather=Weather::clear;
        World w("data/fdm",terrain,m);
        require(w.at(0).model()==model,"wrong player");
        auto& p=w.at(0);
        w.advance(240);
        require(p.alive() && p.flight.agl_m>0,"bad spawn");
        if(kind==7){
            std::cout<<"damage exercise "<<model<<" bank "<<p.flight.roll_deg
                     <<" support "<<p.structure.section_health(RootR)<<'\n';
            require(std::abs(p.flight.roll_deg)>1. && std::abs(p.flight.roll_deg)<45. &&
                    p.structure.part(RootR).integrity()<.996,"damaged-flight exercise initial condition");
        }else require(std::abs(p.flight.roll_deg)<5,"spontaneous roll");
        if(kind==1 || kind==2) {
            require(p.flight.wow && std::abs(p.flight.ground_m-runways()[0].threshold.alt)<.25,
                    "wrong runway height");
        }
    }
    Mission m;m.aircraft="F-5E";
    bool rejected=false;
    try{World w("data/fdm",terrain,m);}catch(const std::invalid_argument&){rejected=true;}
    require(rejected,"direct AI seat");
}
void departure(Terrain& terrain) {
    for (const char* model:{"F-20","MiG-29A","F-15C","J-7G","J-10A","J-8I","F-CK-1A"}) {
        Mission m;m.scenario=Scenario::cold;m.weather=Weather::clear;m.aircraft=model;
        World w("data/fdm",terrain,m);
        auto& p=w.at(0);
        w.command(0,"start");
        w.command(0,"flaps",.5);
        w.advance(120*42);
        require(p.flight.engines[p.spec.engine_count-1].running && p.flight.wow,"cold flight startup");
        w.command(0,"parking",0.);
        InputFrame frame;frame.touch.throttle=1.;
        for (int k=0;k<120*40 && w.objective==0;++k){
            if(p.flight.tas_mps>72.)frame.touch.pitch=std::clamp(.68-.041*p.flight.pitch_deg,-.2,.68);
            if (p.flight.agl_m>5.) {p.commands.gear_down=false;p.commands.flaps=0;}
            w.issue(0,frame);
            w.step();
        }
        trace(w);
        require(p.alive() && event(w,"liftoff") && w.objective==1,"sortie departure");
    }
}
void mixed_slots(Terrain& t){
    Mission m;
    m.scenario=Scenario::intercept;
    m.weather=Weather::clear;
    m.aircraft="J-7G";m.wingman="F-5A";m.opponent="MiG-29A";m.opposing_wingman="F-20";
    World four("data/fdm",t,m);
    require(four.slots.size()==4,"incomplete mixed sortie");
    four.advance(60);
    for(int i=0;i<4;++i){
        const auto& a=four.at(i);
        const char* expected[]={"J-7G","F-5A","MiG-29A","F-20"};
        require(a.spec.id==expected[i] && a.team==i/2 && a.alive(),"mixed assignment mismatch");
        require(a.control==(i?Control::computer:Control::pilot),"AI / pilot seat mixup");
        if(i%2)require(a.task.leader==i-1,"invalid team leader");
    }
    m.opposing_wingman.clear();
    World legacy("data/fdm",t,m);
    require(legacy.at(3).spec.id==m.wingman,"old sortie changed companion");
    m.scenario=Scenario::formation;
    m.wingman="B737-800";m.opponent="F-20";
    World trio("data/fdm",t,m);
    trio.advance(240);
    require(trio.slots.size()==3 && trio.at(1).spec.id=="B737-800" && trio.at(1).alive() &&
        trio.at(1).team==0 && trio.at(1).control==Control::computer && trio.at(2).team==0,
        "mixed formation omitted airliner or assigned wrong team");
}

void formation(Terrain& t) {
    Mission m; m.scenario=Scenario::formation;m.weather=Weather::clear;
    World w("data/fdm",t,m);
    w.advance(120*67);
    trace(w);
    require(w.objective==1,"formation objective");
    for(unsigned i=1;i<3;++i) {
        const auto& p=w.at(i);
        const double distance=relative(w.at(0).geo(),p.geo()).distance();
        std::cout<<" formation distance = "<<distance<<'\n';
        require(p.alive() && p.control==Control::computer && distance>45 && distance<600,"AI station keeping");
    }
    bool rejected=false;
    try{w.set_control(1,Control::remote);}catch(const std::invalid_argument&){rejected=true;}
    require(rejected,"AI-only transfer");
    w.assign(1,Intent::return_home,3.);
    w.advance(30);
    require(w.at(1).task.behavior=="return","pilot intent");
    w.advance(375);
    require(w.at(1).task.assigned==Intent::automatic,"expired pilot intent");
}
void sensors(Terrain& t) {
    Mission m;m.scenario=Scenario::duel;m.weather=Weather::clear;m.players=2;m.loadout=1;
    World w("data/fdm",t,m);
    auto& p=w.at(0);
    w.command(0,"arm");w.command(0,"lock");
    w.advance(480);
    require(!p.avionics.locked,"IR too distant");
    p.avionics.contacts={{1,w.at(1).geo(),{},false,true,false,.8,1.,.53}};
    p.avionics.selected=1;
    p.avionics.quality=0;
    w.step();
    require(!p.avionics.locked,"link-only lock");
    w.command(0,"radar",0);
    w.advance(3*120);
    require(!p.avionics.locked,"retained track");
    m.players=1; m.loadout=0;
    World close("data/fdm",t,m);
    close.command(0,"arm");close.command(0,"lock");
    close.advance(120*2);
    auto& v=close.at(0).avionics;
    trace(close);
    require(v.locked && v.seeker==Seeker::tracking,"acquisition");
    auto lever=close.at(0).input;
    lever.trigger=true;close.issue(0,lever);
    close.advance(4);
    require(v.mounts[0].state==Rack::opening && v.weight()[0]>180,"pre-release phase");
    lever.trigger=false;close.issue(0,lever);
    close.advance(74);
    require(v.mounts[0].state==Rack::empty && v.weight()[0]<110 && event(close,"release"),"mass departure");
    close.command(0,"flare");close.command(0,"flare");
    require(close.decoys.size()==1 && v.flares==23,"dispenser");
    close.advance(120*18);
    trace(close);
    for(const auto& e:close.history)if(e.name=="direct" || e.name=="proximity" || e.name=="break_lock")
        std::cout<<e.name<<" actor="<<e.actor<<" target="<<e.target<<" t="<<e.tick*fixed_dt<<'\n';
}
void duel_response(Terrain& t){
    for(const auto* model:{"MiG-29A","F-20"}){
        Mission m; m.scenario=Scenario::duel; m.opponent=model;
        World w("data/fdm",t,m);
        w.advance(8*120);
        const auto& defender=w.at(0);
        require(event(w,"release")&&w.at(1).task.hits>0,"inactive duel opponent");
        const auto arrival=std::find_if(w.history.begin(),w.history.end(),[](const auto& e){
            return e.target==0 && (e.name=="direct"||e.name=="proximity");
        });
        require(arrival!=w.history.end() && arrival->fraction>=0 && arrival->fraction<=1 &&
                arrival->deposited>0 && arrival->deposited<=3.4e6,"invalid first contact or work");
        require(defender.structure.broken_links()>0 || defender.structure.integrity()<1. ||
                defender.structure.part(arrival->part).local_work>0.,"event without local load");
    }
}
void pedal_stability(Terrain& t){
    for(auto model:{"F-20","MiG-29A","J-7G"})for(int sign:{-1,1}){
        Mission m;m.aircraft=model;m.weather=Weather::clear;m.assist=true;
        World w("data/fdm",t,m);
        auto& a=w.at(0);
        double max_bank=0.,max_slip=0.;
        const double height=a.flight.altitude_m;
        for(int i=0;i<120*21;++i){
            InputFrame cmd;
            cmd.touch.throttle=a.initial.starting_power*.84;
            cmd.touch.yaw=sign*(i<960?1.:i<1320?0.:i<2160?-1.:0.);
            w.issue(0,cmd);w.step();
            max_bank=std::max(max_bank,std::abs(a.flight.roll_deg));
            max_slip=std::max(max_slip,std::abs(a.flight.beta_deg));
        }
        std::cout<<"pedal "<<model<<" "<<sign<<" bank "<<max_bank<<" slip "<<max_slip
                 <<" residual "<<a.flight.beta_deg<<" delta h "<<a.flight.altitude_m-height<<std::endl;
        require(a.alive() && std::abs(a.flight.altitude_m-height)<65.,"assisted pedal altitude excursion");
        require(max_slip>1. && max_slip<11. && max_bank<13.,"rudder caused uncommanded rolls");
        require(std::abs(a.flight.beta_deg)<.9,"rudder failed to return");
    }
}
void impact(Terrain& t){
    // A single frame can travel farther than the entire object. Changing
    // the rate must not move the first crossing. The rounded clearance
    // test must also reject a diagonal miss near a square corner.
    SkinCell box;
    for(int i=0;i<8;++i)box.point[i]=Shape{{},{1,1,1},Nose}.corner(i);
    box.fit(Nose);
    for(int rate:{30,60,120,180,240,360}){
        for(double pad:{0.,.73}){
            const double speed=1091.,start=-11.246;
            double time=-1.;
            for(int tick=0;tick<rate;++tick){
                const double x=start+speed*tick/rate;
                auto hit=sweep_skin({box},{x,.2,0},{x+speed/rate,.2,0},pad);
                if(hit.part<0)continue;
                time=(tick+hit.fraction)/rate;
                require(std::abs(hit.surface.x+1.)<1.e-8,"wrong side of skin");
                break;
            }
            require(std::abs(time-(-1.-pad-start)/speed)<1.e-9,"contact time drift");
        }
    }
    require(sweep_skin({box},{-2,1.8,1.8},{2,1.8,1.8},1.).part<0,"inflated box corner");
    Mission m;m.players=2;m.scenario=Scenario::duel;m.weather=Weather::clear;
    World w("data/fdm",t,m);
    const auto& h=w.at(0).structure;
    const Vec c=h.part(WingL).center;
    auto direct=sweep_surface(h,c-Vec{0,12,0},c+Vec{0,12,0},0);
    require(direct.part==WingL && direct.fraction<.51,"swept crossing");
    const auto a=c-Vec{0.,.75,10.},b=c-Vec{0.,.75,-10.};
    require(sweep_surface(h,a,b,0).part<0 && sweep_surface(h,a,b,1).part>=0,"near and direct");
    const double initial_mass=w.at(0).flight.mass_kg;
    const double initial_tensor=w.at(0).flight.inertia_kg_m2[0];
    w.fault(0,RootL,1.89);
    require(w.debris.empty(),"separation bypassed structural solver");
    w.advance(18);
    require(w.at(0).flight.mass_kg<initial_mass-300. &&
            w.at(0).flight.inertia_kg_m2[0]<initial_tensor*.87,"lost mass and reduced roll inertia");
    // This fighter stows the main leg on the wing trunnion. Resolve each
    // released part by ID so a missing rack cannot be hidden by another chip.
    for(int id:{RootL,WingL,GearL,Pylon0,Pylon2}){
        int bodies=0;
        for(const auto& piece:w.debris)if(piece.owner==0 && piece.part==id)++bodies;
        require(bodies==1 && h.part(id).detached,"damaged wing failed to carry one attached member");
    }
    require(w.debris.size()==5 && !h.part(Pylon1).detached && !h.part(GearR).detached &&
            !h.part(NoseGear).detached,"wing removed unsupported sibling or duplicated a part");
    const auto before=w.debris[0].pos;
    w.advance(120);
    require(relative(before,w.debris.front().pos).distance()>50 && std::abs(w.at(0).flight.roll_deg)>1.,
            "moving debris and aerodynamic feedback");
    // The F-20's tail also carries the engine cradle. The first shock
    // can leave a connected remnant despite ejecting the engine. Check
    // that partial failure first, then continue loading the same mounts.
    w.fault(0,Tail,2.);
    w.advance(24);
    const auto after=w.at(0).structure.section_health(Tail);
    require(after<.65 && w.at(1).alive(),"tail overload did no local work");
    if(after>0.){
        w.fault(0,Tail,2.);
        w.advance(24);
    }
    require(!w.at(0).alive() && w.at(1).alive(),"kill isolation");
    require(w.at(0).structure.part(Tail).detached && w.at(0).structure.part(MotorL).detached,
            "rear nozzle remained attached after loss of the cradle");
    require(std::any_of(w.debris.begin(),w.debris.end(),[](const auto& d){return d.owner==0 && d.part==MotorL;}),
            "missing independent engine body");
    w.advance(120*25);
    require(w.at(0).flight.agl_m>=-1.,"wreck floor");
    if(w.at(0).end==End::shattered && w.at(0).flight.wow && !w.at(0).water_contact){
        const auto& a=w.at(0);
        const auto last=std::find_if(w.history.rbegin(),w.history.rend(),[](const auto& e){
            return e.actor==0 && e.name=="breakup";
        });
        require(last!=w.history.rend() && Vec::between(a.geo(),last->point).length()<.01 &&
                std::abs(last->point.alt-t.surface(last->point.lat,last->point.lon))<.01,
                "retired wreck anchor no longer identifies the last surface contact");
    }
}

void physics_rates_and_sas(Terrain& t){
    // Verify 30 / 120 / 360 / 720 Hz benchmark physics rates maintain cruise stability
    // and SAS (assist_level=2) produces zero coupled oscillation at high-q.
    for(const int rate : {30, 120, 360, 480, 720}){
        Mission m; m.aircraft="J-7G"; m.weather=Weather::clear;
        m.physics_hz=rate; m.assist=true; m.assist_level=2;
        World w("data/fdm",t,m);
        require(w.hz==rate && std::abs(fixed_dt-1./rate)<1.e-9,"physics_hz applied");
        auto& a=w.at(0);
        // Accelerate with full stick pull then release and check SAS damping.
        InputFrame cmd; cmd.touch.throttle=1.; cmd.touch.pitch=.85;
        int reversals=0;
        double prev_delta=0., prev_elev=0.;
        for(int i=0;i<rate*6;++i){
            if(i==rate*2) cmd.touch.pitch=0.;
            w.issue(0,cmd);
            w.step();
            if(i>=rate*3){
                const double elev=a.systems.state().controls.pitch;
                const double d=elev-prev_elev;
                if(i>rate*3 && std::abs(d)>0.015 && std::abs(prev_delta)>0.015 && d*prev_delta<0.)
                    ++reversals;
                if(std::abs(d)>0.015) prev_delta=d;
                prev_elev=elev;
            }
        }
        require(a.alive() && reversals<=1,"SAS coupled oscillation under selectable physics_hz");
    }
    set_physics_hz(120);
}

void wing_tear_fire_and_rod(Terrain& t){
    // A charged line can discharge without turning every severed panel
    // into an ignition source. Fluid in the loose tank travels with it.
    {
        Mission m; m.aircraft="MiG-29A"; m.weather=Weather::clear; m.fuel=.75;
        World w("data/fdm",t,m);
        w.advance(30);
        // The fracture can occur on a later step. Even a fully recharged
        // line cannot spill the liquid behind the pickup check valves.
        const auto& inlet=w.at(0).systems.state().tanks[1];
        double line_capacity=0.;
        for(const auto& p:inlet.wing.pumps)line_capacity+=p.riser_capacity_kg;
        require(line_capacity>0. && inlet.collector>line_capacity,"wing delivery column fixture");
        w.fault(0,RootR,1.95);
        w.advance(120);
        const auto& s=w.at(0).structure;
        require(s.part(RootR).detached && event(w,"spill"),"wet line did not discharge");
        const auto& plane=w.at(0);
        require(plane.fuel_released_kg>0. && plane.fuel_released_kg<5.,
                "severed coupling discharged more than the available collector");
        require(plane.fuel_released_kg<=line_capacity+1.e-8,"severed coupling drained the pickup bay");
        std::cerr<<"wing coupling released "<<plane.fuel_released_kg<<" of "<<line_capacity<<" kg line capacity\n";
        require(std::any_of(w.debris.begin(),w.debris.end(),[](const auto& d){
            return d.part==RootR && d.fuel>0. && d.fuel<=d.mass;
        }),"detached tank lost its contents");
    }
    // 2. Wing root tear with empty wing tank must NOT emit fuel spill/fire from that tank.
    {
        Mission m; m.aircraft="MiG-29A"; m.weather=Weather::clear; m.fuel=0.;
        World w("data/fdm",t,m);
        w.at(0).flight.tanks_kg={0.,0.,0.};
        w.at(0).flight.fuel_kg=0.;
        w.fault(0,RootR,1.95);
        w.advance(120);
        require(!event(w,"spill") && w.at(0).structure.part(Keel).fire<.01,"empty tank must not ignite");
    }
    // 3. Continuous-rod warhead slices locally without detaching all 15 airframe parts in 1 tick.
    {
        Mission m; m.aircraft="F-20"; m.weather=Weather::clear;
        World w("data/fdm",t,m);
        auto& s=w.at(0).structure;
        const auto& plan=s.spec().plan;
        const Vec wing=plan.at(.81*plan.ribs[plan.count-1].span).point(1,.52);
        auto work=s.rod_slice(wing,{0.,0.,-1.},2.6,650000.);
        require(work.contacts && work.work>0. && work.work<=650000.,"ring missed skin or multiplied energy");
        w.advance(12);
        int detached_count=0;
        for(int p=0;p<part_count;++p) if(s.part(p).detached) ++detached_count;
        const auto& cells=s.wing_state(1).damage;
        const auto damaged=std::count_if(cells.begin(),cells.end(),[](float d){return d>0.f;});
        require(damaged>0 && damaged<patch_count && !s.part(WingL).detached && detached_count<10,
                "ring must damage intersected cells and leave the opposite wing");
    }
}

void ai_gun_lethality(Terrain& t){
    // Place an AI F-5A (guns-only) ~850m behind a straight-and-level MiG-29A and
    // verify the AI achieves real 3D ballistic gun hits within 18 seconds.
    Mission m; m.scenario=Scenario::duel; m.aircraft="MiG-29A"; m.opponent="F-5A"; m.weather=Weather::clear;
    World w("data/fdm",t,m);
    const auto& player=w.at(0);
    Start s=w.at(1).initial;
    const double hdg=player.flight.heading_deg*radians;
    const Vec behind{-std::sin(hdg)*850., 0., std::cos(hdg)*850.};
    const Geo g=behind.added_to(player.geo());
    s.latitude_deg=g.lat; s.longitude_deg=g.lon; s.altitude_m=g.alt+5.;
    s.heading_deg=player.flight.heading_deg; s.tas_mps=player.flight.tas_mps+25.;
    s.airborne=true; s.hot=true;
    if(auto tr=Dynamics::trim("data/fdm",s)) s=*tr;
    w.slots[1]=std::make_unique<AircraftSlot>(1,1,Control::computer,"data/fdm",s,m);
    auto& ai=w.at(1);
    for(auto& mount:ai.avionics.mounts) mount.state=Rack::empty;
    ai.avionics.cycle_weapon();
    w.advance(18*120);
    std::cout<<"ai_gun_lethality hits="<<ai.task.hits<<" gun_rounds="<<ai.avionics.gun_rounds
             <<" behavior="<<ai.task.behavior<<" player_integrity="<<player.structure.integrity()<<'\n';
    require(ai.task.hits>0 && player.structure.integrity()<0.999,"AI failed to hit straight-and-level target with guns");
}

void dump_audit_regressions(Terrain& t){
    // 1. Hot airborne spawn with empty fuel starts on live battery bus (frame 0).
    {
        Mission m; m.aircraft="F-20"; m.fuel=0.; m.weather=Weather::clear;
        World w("data/fdm",t,m);
        require(w.at(0).systems.state().bus_volts>20. && w.at(0).systems.state().powered,
                "empty-fuel hot spawn lost battery bus at frame 0");
    }
    // 2. Legal 9G turn on MiG-29A keeps all 6 pylons/missiles attached (1.5x ultimate margin).
    {
        Mission m; m.aircraft="MiG-29A"; m.weather=Weather::clear; m.fuel=.75; m.loadout=0;
        World w("data/fdm",t,m);
        auto& a=w.at(0);
        InputFrame cmd; cmd.touch.throttle=.9; cmd.touch.pitch=.9;
        for(int i=0;i<120*4;++i){
            if(a.flight.nz>8.9) cmd.touch.pitch=.45;
            else cmd.touch.pitch=.85;
            w.issue(0,cmd); w.step();
        }
        require(!event(w,"mount_lost"),"MiG-29A shed pylons under legal 9G limit");
    }
    // 3. Mid-air End::wreck keeps cockpit battery bus live when battery/keel are intact,
    //    and keeps leaking/feeding fire on torn wing-root fuel manifolds.
    {
        Mission m; m.aircraft="MiG-29A"; m.weather=Weather::clear; m.fuel=.75;
        World w("data/fdm",t,m);
        w.fault(0,RootR,1.95);
        for(int k=0;k<24 && !w.at(0).structure.part(RootR).detached;++k) w.step();
        require(w.at(0).structure.part(RootR).detached,"RootR detached");
        const auto& detached_tank=w.at(0).systems.state().tanks[1];
        require(detached_tank.collector<=1.e-6 && !detached_tank.open && detached_tank.pressure==0.,
                "severed wing tank retained collector fuel or pressure on separation tick");
        w.fault(0,Tail,2.0);
        w.advance(24);
        const auto& a=w.at(0);
        require(!a.alive() && a.end==End::wreck,"tail loss entered wreck state");
        require(a.systems.state().powered && a.systems.state().bus_volts>20.,
                "wreck state killed intact cockpit battery bus");
    }
    // 4. Direct missile hit on F-20 center fuselage does not rip off all 15 parts simultaneously.
    {
        Mission m; m.scenario=Scenario::duel; m.aircraft="F-20"; m.opponent="MiG-29A"; m.weather=Weather::clear;
        World w("data/fdm",t,m);
        auto& target=w.at(0);
        target.structure.hit(Keel,{target.structure.part(Keel).center,{0.,0.,1.},.68,true});
        target.structure.rod_slice(target.structure.part(Keel).center,{0.,0.,1.},4.4*.55,3.4e6*.38,Keel);
        w.advance(12);
        int detached=0;
        for(int p=0;p<part_count;++p) if(target.structure.part(p).detached) ++detached;
        require(detached<12,"direct Keel missile hit detached entire airframe simultaneously");
    }
}
}
int main(int argc,char** argv) {
    if(argc>1)std::filesystem::current_path(argv[1]);
    Terrain t("data/terrain/strait.acd");
    // Without names every check runs. CTest starts the slow ones side by side.
    const std::pair<std::string_view,void(*)(Terrain&)> checks[]{
        {"parallel",parallel_loads},{"wrecks",parallel_wrecks},{"grid",scenario_grid},{"liner",trimmed_transport},
        {"departure",departure},{"mixed",mixed_slots},{"air",wreck_air},{"refused",refused_operations},{"formation",formation},{"sensors",sensors},{"impact",impact},
        {"pedal",pedal_stability},{"duel",duel_response},{"rates",physics_rates_and_sas},
        {"tear",wing_tear_fire_and_rod},{"guns",ai_gun_lethality},{"dumps",dump_audit_regressions}};
    // A leading minus runs everything except the names that follow.
    const bool all=argc<3,except=!all && std::string_view(argv[2])=="-";
    std::vector<std::string_view> named(argv+std::min(argc,except?3:2),argv+argc);
    for(auto name:named)if(std::none_of(std::begin(checks),std::end(checks),[&](const auto& c){return c.first==name;})){
        std::cerr<<"Unknown check "<<name<<'\n';return 2;
    }
    int failures=0;
    for(const auto& [name,check]:checks){
        if(!all && (std::find(named.begin(),named.end(),name)!=named.end())==except)continue;
        const auto began=std::chrono::steady_clock::now();
        try{check(t);}
        catch(const std::exception& e){std::cout<<"FAILED "<<e.what()<<'\n';++failures;}
        std::cout<<name<<" took "<<std::chrono::duration<double>(std::chrono::steady_clock::now()-began).count()<<" s\n";
    }
    return failures;
}
