// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/flight.hpp>
#include <cmath>
#include <filesystem>
#include <iostream>
#include <stdexcept>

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
void scenario_grid(Terrain& terrain) {
    for (const char* model:{"F-20","MiG-29A","F-15C","J-7G","J-10A"}) for (int weather=0;weather<4;++weather) {
        Mission m;m.aircraft=model;m.weather=Weather(weather);
        World w("data/fdm",terrain,m);
        auto& f=w.at(0).flight;
        require(std::abs(f.beta_deg)<.05 && std::abs(f.tas_mps-170.)<.05,"wind-aligned spawn");
        for(const auto& wheel:f.wheels)
            require(!wheel.down && wheel.load_n==0 && wheel.compression_m==0,"airborne wheel carries load");
        w.advance(1200);
        require(w.at(0).structure.broken_links()==0,"intact cruise fractured a load path");
        require(std::abs(f.roll_deg)<2 &&
                std::abs(f.altitude_m-2410.-runways().front().threshold.alt)<3,"wind regression");
    }
    for (const char* model:{"F-20","MiG-29A","F-15C","J-7G","J-10A"})for (int kind=0;kind<9;++kind) {
        Mission m; m.aircraft=model;m.scenario=Scenario(kind);m.weather=Weather::clear;
        World w("data/fdm",terrain,m);
        require(w.at(0).model()==model,"wrong player");
        auto& p=w.at(0);
        w.advance(240);
        require(p.alive() && p.flight.agl_m>0,"bad spawn");
        if(kind==7){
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
    for (const char* model:{"F-20","MiG-29A","F-15C","J-7G","J-10A"}) {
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
        require(event(w,"direct") && defender.structure.broken_links()>0,"swept hit swallowed by near event");
    }
}
void pedal_stability(Terrain& t){
    for(auto model:{"F-20","MiG-29A"})for(int sign:{-1,1}){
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
        require(a.alive() && std::abs(a.flight.altitude_m-height)<65.,"assisted pedal altitude excursion");
        require(max_slip>1. && max_slip<11. && max_bank<13.,"rudder caused uncommanded rolls");
        require(std::abs(a.flight.beta_deg)<.9,"rudder failed to return");
    }
}
void impact(Terrain& t){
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
    require(w.debris.size()==4 && w.at(0).structure.part(Pylon0).detached &&
            w.at(0).structure.part(Pylon2).detached && !w.at(0).structure.part(Pylon1).detached,
            "damaged wing must carry away its own stations");
    const auto before=w.debris[0].pos;
    w.advance(120);
    require(relative(before,w.debris.front().pos).distance()>50 && std::abs(w.at(0).flight.roll_deg)>1.,
            "moving debris and aerodynamic feedback");
    w.fault(0,Tail,2.);
    w.advance(24);
    require(!w.at(0).alive() && w.at(1).alive(),"kill isolation");
    require(w.at(0).structure.part(Tail).detached && w.at(0).structure.part(MotorL).detached,
            "rear nozzle remained attached after loss of the cradle");
    require(std::any_of(w.debris.begin(),w.debris.end(),[](const auto& d){return d.owner==0 && d.part==MotorL;}),
            "missing independent engine body");
    w.advance(120*25);
    require(w.at(0).flight.agl_m>=-1.,"wreck floor");
}
}
int main(int argc,char** argv) {
    if(argc>1)std::filesystem::current_path(argv[1]);
    Terrain t("data/terrain/strait.acd");
    int failures=0;
    for(auto check : {scenario_grid,departure,formation,sensors,impact,pedal_stability,duel_response}) {
        try{check(t);}
        catch(const std::exception& e){std::cout<<"FAILED "<<e.what()<<'\n';++failures;}
    }
    return failures;
}
