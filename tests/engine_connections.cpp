// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/flight.hpp>
#include <algorithm>
#include <cmath>
#include <filesystem>
#include <iostream>
#include <memory>
#include <stdexcept>

using namespace aircombat;

namespace {
void check(bool ok,const std::string& what){if(!ok)throw std::runtime_error(what);}

Start test_start(const char* name){
    Start start;
    start.aircraft=name;
    start.airborne=true;
    start.hot=true;
    start.fuel=.7;
    start.altitude_m=2600.;
    start.tas_mps=180.;
    return start;
}

FlightState running(const Airframe& a){
    FlightState f;
    f.fuel_kg=a.fuel_capacity_kg*.7;
    f.tanks_kg=fuel_load(a,f.fuel_kg);
    f.mass_kg=a.dry_mass+f.fuel_kg;
    f.agl_m=f.altitude_m=2600.;
    f.static_pressure_pa=74100.;
    f.static_air_c=1.;
    f.sound_mps=332.;
    f.tas_mps=f.cas_mps=180.;
    f.nz=1.;
    for(int i=0;i<a.engine_count;++i){
        f.engines[i].running=true;
        f.engines[i].n2=98.;
        f.engines[i].egt_c=626.;
    }
    return f;
}

void topology(){
    std::vector<std::string> fleet;
    for(const auto& entry:std::filesystem::directory_iterator("native/components/known/aircraft"))
        if(entry.path().extension()==".json")fleet.push_back(entry.path().stem().string());
    check(!fleet.empty(),"no installed models");
    std::ranges::sort(fleet);
    for(const auto& name:fleet){
        const auto& a=airframe(name);
        auto frame=std::make_unique<Structure>(a);
        for(int i=0;i<a.engine_count;++i){
            for(bool fuel:{false,true}){
                bool started=false,arrived=false;
                Vec end{};
                for(const auto& run:frame->engine_runs())if(run.engine==i && run.fuel==fuel){
                    check(frame->part(run.carrier).active && run.section()>0.,"missing carrier");
                    if(fuel)check(std::abs(run.section()*fuel_density_kg_m3*delivery_velocity_mps-
                                           design_fuel_flow(a.units[i]))<1.e-9,
                                  name+" fracture and delivery use different bores");
                    if(started)check((end-run.start).length()<1.e-8,"open service connection");
                    else if(!fuel)check((run.start-a.eye).length()<.82,"remote throttle quadrant");
                    started=true;end=run.end;
                    arrived=run.carrier==engine_part(i);
                }
                check(started && arrived,name+" no engine terminal");
            }
        }
    }
    std::cout<<fleet.size()<<" installed aircraft, fuel and command routes\n";
}

EngineRun choose(const Structure& frame,int index,bool fuel,int carrier){
    for(const auto& run:frame.engine_runs())
        if(run.fuel==fuel && run.engine==index && run.carrier==carrier)return run;
    throw std::runtime_error("no installed service run");
}

void damage(bool hit,bool fuel,int index){
    auto start=test_start("MiG-29A");
    const auto& a=airframe(start.aircraft);
    auto f=running(a);
    auto frame=std::make_unique<Structure>(a);
    const auto run=choose(*frame,index,fuel,fuel?engine_part(index):Nose);
    const auto where=run.start+(run.end-run.start)*(fuel?.74:.19);
    auto point=where;
    if(!hit)point.x+=.31;
    // Narrow contact at the installed cable or hose. No simulated failure
    // flag is supplied, and the surrounding member remains attached.
    frame->crush(run.carrier,point,{},run.radius*2.1,1200.);
    frame->update(f,{},{});
    const auto& path=frame->effects().engine_connection[index];
    const auto& remote=frame->effects().engine_connection[1-index];
    check(!frame->part(run.carrier).detached,"test severed a whole section");
    std::cout<<"route "<<index<<" fuel "<<fuel<<" hit "<<hit<<" command "<<path.control
             <<" delivery "<<path.delivery<<" open "<<path.opening_m2<<'\n';
    check(hit?((fuel?path.delivery:path.control)<.2):(path.delivery==1. && path.control==1.),
          "contact and missed path gave the wrong continuity");
    if(fuel)check(remote.delivery==1. && remote.opening_m2==0.,"other engine delivery severed");
}

void spray(bool hot,bool wet,int side){
    const auto start=test_start("MiG-29A");
    auto cmd=Systems::initial(start);
    const auto& a=airframe(start.aircraft);
    auto frame=std::make_unique<Structure>(a);
    auto f=running(a);
    Systems sys(start);
    cmd.stick.throttle=.94;
    const auto run=choose(*frame,side,true,engine_part(side));
    const auto point=run.start+(run.end-run.start)*.74;
    if(!hot)for(auto& engine:f.engines)engine.egt_c=15.;
    if(!wet){f.fuel_kg=0.;f.tanks_kg.fill(0.);}
    for(int k=0;k<physics_hz/3;++k)sys.update(f,cmd,{});
    frame->crush(run.carrier,point,{},run.radius*2.1,1200.);
    frame->update(f,sys.state(),{});
    const auto fault=frame->effects();
    double released=0.;
    const auto before=f.fuel_kg;
    const auto& motor=frame->part(run.carrier);
    for(int k=0;k<physics_hz;++k){
        const auto& controls=sys.update(f,cmd,fault);
        const auto& state=sys.state();
        check(controls.engines[side].cutoff,"severed line still supplying thrust");
        if(wet)check(!controls.engines[1-side].cutoff,"intact engine starved");
        double loss=0.;
        for(int i=0;i<3;++i){
            double kg=state.service_loss_kg_s[i]*fixed_dt;
            check(kg>=0. && kg<=f.tanks_kg[i],"spray greater than source inventory");
            loss+=kg;f.tanks_kg[i]-=kg;
        }
        released+=loss;f.fuel_kg-=loss;
        check(std::abs(state.engines[side].line_loss_kg_s*fixed_dt-loss)<1.e-9,
              "delivery and released mass disagree");
        frame->release_line_fuel(f,state,fault);
        frame->update(f,state,{});
    }
    std::cout<<physics_hz<<" Hz engine "<<side<<" hot "<<hot<<" fuel "<<wet
             <<" released "<<released<<" kg burnt "<<motor.burned_kg<<" kg\n";
    check(std::abs(before-f.fuel_kg-released)<1.e-7,"invented or double debited fuel");
    check(wet==(released>0.),"failed valve draws from an empty source");
    check((hot && wet)==(motor.burned_kg>0.),"ignition without heat and spray");
    check(motor.burned_kg<=released+1.e-6,"fire exceeds the delivery debit");
}

double relax(int hz){
    set_physics_hz(hz);
    const auto start=test_start("MiG-29A");
    auto cmd=Systems::initial(start);
    auto f=running(airframe(start.aircraft));
    cmd.stick.throttle=1.;
    Systems sys(start);
    for(int k=0;k<hz;++k)sys.update(f,cmd,{});
    DamageEffects cut;
    cut.engine_connection[0].control=0.;
    for(int k=0;k<hz/2;++k)sys.update(f,cmd,cut);
    const auto& s=sys.state();
    check(s.engines[0].metering<.1 && s.engines[1].metering==1. &&
          !s.controls.engines[0].cutoff && s.controls.engines[0].power<.15,"lost throttle link or intact governor");
    const auto actual=s.engines[0].metering;
    cut.distribution=0.;cut.generator_health.fill(0.);
    cut.battery_health=0.;
    for(int k=0;k<hz;++k)sys.update(f,cmd,cut);
    check(!s.powered && !s.controls.engines[1].cutoff && s.controls.engines[1].power<=1.02,
          "electrical failure either killed an independent drive or retained reheat");
    return actual;
}

enum class Cut {none,control,delivery,deck};

// Keep the throttle handle at the same high setting in every run. A free
// airframe with undamaged lines is the control, not the failure signal.
void airborne(Terrain& ground,int hz,bool residual,Cut cut){
    Mission m;
    m.aircraft="MiG-29A";m.weather=Weather::clear;m.physics_hz=hz;
    m.assist=false;m.assist_level=0;m.pilot_tolerance=0.;m.loadout=3;m.fuel=.7;
    m.test={TestConditions::Kind::flight,2600.,180.,0.,0.,2.};
    m.test.power=.98;
    World world("data/fdm",ground,m);
    auto& a=world.at(0);
    const auto& f=a.flight;
    const auto& sys=a.systems.state();
    const auto& frame=a.structure;
    world.advance(hz/8);
    check(f.engines[0].running && f.engines[1].running,"engines cold at start");
    const double demand=sys.engines[0].lever;
    check(demand>.95*military_detent,"throttle handle was below test demand");
    const bool tube=cut==Cut::delivery;
    const auto run=choose(frame,0,tube,tube?MotorL:Nose);
    const auto point=run.start+(run.end-run.start)*(tube?.74:.19);
    const auto initial=f.fuel_kg;
    const double rpm=f.engines[0].n2;
    if(residual)a.enter_wreck(End::wreck);
    if(cut==Cut::deck)world.fault(0,Nose,2.);
    else if(cut!=Cut::none)a.structure.crush(run.carrier,point,{},run.radius*2.1,1200.);
    double spray=0.,spent=0.,out=0.,peak=0.;
    for(int k=0;k<hz;++k){
        world.step();
        const double total=f.tanks_kg[0]+f.tanks_kg[1]+f.tanks_kg[2];
        check(std::abs(total-f.fuel_kg)<1.e-5,"FDM and tanks disagree");
        for(int j=0;j<3;++j)out+=fixed_dt*(sys.service_loss_kg_s[j]+sys.controls.leak_kg_s[j]);
        for(int i=0;i<2;++i)spent+=f.engines[i].fuel_kg_h*fixed_dt/3600.;
        spray+=fixed_dt*sys.engines[0].line_loss_kg_s;
        peak=std::max(peak,frame.part(MotorL).fire);
    }
    const auto& left=f.engines[0];
    const auto& right=f.engines[1];
    const auto& path=frame.effects().engine_connection[0];
    std::cout<<hz<<" Hz residual "<<residual<<" cut "<<int(cut)<<" deck "<<frame.part(Nose).detached
             <<" rpm "<<rpm<<" to "<<left.n2<<" th "<<left.thrust_n<<" / "<<right.thrust_n
             <<" meter "<<sys.engines[0].metering<<" released "<<a.fuel_released_kg
             <<" expected "<<out<<" spray "<<spray<<" fire "<<peak
             <<" balance "<<initial-f.fuel_kg-spent-out<<" kg\n";
    if(cut==Cut::deck){
        check(frame.part(Nose).detached && path.control==0. && frame.effects().engine_connection[1].control==0.,
              "loss of flight deck did not open both engine command paths");
        check(sys.engines[0].metering<.02 && sys.engines[1].metering<.02,
              "throttle frozen at full power after flight deck separated");
        // The break can open the forward tank, which then spills as well as leaks.
        check(left.n2<rpm && right.n2<rpm && std::abs(initial-f.fuel_kg-a.fuel_released_kg-spent)<.002 &&
              a.fuel_released_kg>=out-1.e-5,"deck loss did not preserve rotor and fuel accounting");
        return;
    }
    check(!frame.part(MotorL).detached && right.running && right.thrust_n>0.,"other motor stopped");
    check(std::abs(a.fuel_released_kg-out)<1.e-5 && std::abs(initial-f.fuel_kg-out-spent)<.002,
          "delivery loss or engine consumption debited incorrectly");
    if(tube){
        check(!left.running && left.n2<rpm && left.fuel_kg_h<.001 && path.delivery==0.,
              "damaged branch fed a live engine");
        check(path.carrier==MotorL && (path.outlet-point).length()<.002 &&
              spray>0. && peak>0. && frame.part(MotorR).fire==0.,
              "spray did not burn at the ruptured hot fitting");
    }else{
        check(spray==0. && peak==0. && path.delivery==1.,"unbroken branch leaking or burning");
        if(cut==Cut::control)check(sys.engines[0].metering<.02 && std::abs(sys.engines[1].metering-demand)<1.e-6 &&
              left.n2<right.n2 && left.thrust_n<right.thrust_n,"severed control still commanding power");
        else check(left.running && left.thrust_n>0. && std::abs(sys.engines[0].metering-demand)<1.e-6,
                   "wreck designation stopped an intact motor");
    }
}
}

int main(int argc,char** argv){
    try{
        if(argc>1)std::filesystem::current_path(argv[1]);
        set_physics_hz(120);
        topology();
        for(int i:{0,1})for(bool wet:{true,false})for(bool hit:{false,true})damage(hit,wet,i);
        const double reference=relax(540);
        for(int hz:{30,120,540}){
            check(std::abs(relax(hz)-reference)<1.e-7,"valve response depends on rate");
            for(int side:{0,1})for(bool hot:{false,true})for(bool wet:{false,true})spray(hot,wet,side);
        }
        Terrain ground("data/terrain/strait.acd");
        for(int hz:{120,540}){
            for(bool wreck:{false,true})for(auto cut:{Cut::none,Cut::control,Cut::delivery})
                airborne(ground,hz,wreck,cut);
            airborne(ground,hz,true,Cut::deck);
        }
    }catch(const std::exception& error){
        std::cerr<<error.what()<<'\n';
        return 1;
    }
}
