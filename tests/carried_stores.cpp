// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/flight.hpp>
#include <algorithm>
#include <cmath>
#include <filesystem>
#include <iostream>
#include <stdexcept>

using namespace aircombat;
namespace {
void require(bool ok,const char* why){if(!ok)throw std::runtime_error(why);}
void near(double a,double b,double tolerance,const char* why){
    if(std::isfinite(a) && std::isfinite(b) && std::abs(a-b)<=tolerance)return;
    std::cerr.precision(14);
    std::cerr<<why<<" "<<a<<" expected "<<b<<'\n';
    throw std::runtime_error(why);
}
struct Case {
    const char* id;
    int center,wing,slots;
};
constexpr Case examples[]{
    {"F-15C",17,17,11},{"MiG-29A",18,0,7},{"F-20",19,19,7},{"J-7G",21,22,7},
    {"J-10A",24,25,7},{"F-5A",20,20,7},{"J-12",0,23,6},{"J-8I",27,0,7},{"B737-800",0,0,6}
};
Mission setup(const Case& c,double fill=.64){
    Mission m;
    m.aircraft=c.id;m.weather=Weather::clear;m.fuel=.48;
    m.center_tank=Weapon(c.center);m.external_fuel=fill;
    auto& fit=m.fit.emplace();
    fit.fill(Weapon::none);
    if(m.aircraft=="F-15C"){
        m.wing_tanks.fill(Weapon(c.wing));
        std::fill_n(fit.begin(),8,Weapon::aim120);
    }else{
        fit[0]=fit[1]=Weapon(c.wing);
        if(m.aircraft=="J-8I")std::fill_n(fit.begin(),4,Weapon::pl2);
        if(m.aircraft=="J-10A"){
            fit[2]=fit[3]=Weapon::pl12;
            fit[4]=fit[5]=Weapon::pl8;
        }
    }
    return m;
}
double remaining(const AircraftSlot& a){
    double total=0.;
    for(const auto& m:a.avionics.mounts)if(m.attached())total+=m.fuel_kg;
    return total;
}
void catalogue(){
    require(!external_tank(Weapon::pl12) && external_tank(Weapon::j8_belly),"sparse store index");
    for(const auto& c:examples){
        const auto& spec=airframe(c.id);
        require(spec.carrier_count()==c.slots,"wrong physical station count");
        const auto m=setup(c);
        Avionics v;v.set_loadout(m,spec);
        require(v.visible_count(spec)==c.slots,"optional carrier not emitted");
        if(!c.center && !c.wing)require(v.gun_rounds==0,"civilian aircraft acquired a gun");
        for(int i=0;i<spec.carrier_count();++i){
            const auto& p=v.mounts[i];
            require(Avionics::accepts(spec,i,p.store),"loaded incompatible item");
            const int tank=i==spec.center_index()?c.center:
                (i==0 || i==1) && spec.id!="F-15C"?c.wing:(i==8 || i==9)?c.wing:0;
            for(int id=17;id<int(Weapon::count);++id)if(external_tank(Weapon(id)))
                require(Avionics::accepts(spec,i,Weapon(id))==(id==tank),"wet adapter on wrong carrier");
            if(!tank)continue;
            require(p.tank() && p.store==Weapon(tank),"missing selected tank");
            near(p.capacity_kg,external_tank(p.store)->capacity(),1.e-10,"usable capacity");
            near(p.weight_kg,p.capacity_kg*m.external_fuel+Avionics::weight_of(p.store),1.e-10,"empty and wet mass");
        }
        for(int i=0;i<20;++i){
            require(!external_tank(v.selected_weapon()),"tank entered trigger cycle");
            v.cycle_weapon();
        }
        v.set_loadout(Mission{},spec);
        require(v.visible_count(spec)==spec.station_count(),"optional carrier changed legacy shape");
    }
}
void fit_and_drop(Terrain& terrain){
    for(const auto& c:examples){
        if(!airframe(c.id).player)continue;
        auto m=setup(c);
        World w("data/fdm",terrain,m);
        auto& a=w.at(0);
        const auto& v=a.avionics;
        const auto totals=v.weight();
        near(totals[0],totals[1],1.e-9,"symmetric weigh-in");
        near(a.flight.mass_kg,a.spec.dry_mass+a.flight.fuel_kg+totals[0]+totals[1],.003,"initial inventory");
        const auto initial_cd=v.drag(a.spec);
        const auto stock=remaining(a);
        const auto gross=a.flight.mass_kg;
        const auto fuel_initial=a.flight.fuel_kg;
        w.advance(120);
        require(a.alive() && w.debris.empty(),"normal cruise detached a carrier");
        const double transferred=stock-remaining(a);
        require(transferred>.1,"pressurised external tank never delivered fuel");
        near(initial_cd,v.drag(a.spec),1.e-12,"fuel quantity changed closed tank drag");
        near(gross-a.flight.mass_kg,fuel_initial+transferred-a.flight.fuel_kg,.04,"transfer created mass");
        for(int i=0;i<c.slots;++i){
            const auto& rack=a.structure.part(Pylon0+i);
            if(!v.mounts[i].attached())continue;
            near(rack.payload,v.mounts[i].weight_kg,.0001,"support has stale load");
            require(rack.applied_load.length()>0. && !rack.detached,"missing load path");
        }
        const auto before=a.flight;
        const auto aboard=remaining(a);
        const auto selected=v.selected_weapon();
        w.command(0,"jettison_tanks");
        double dropped=0.,loose=0.;
        for(const auto& piece:w.debris){
            require(piece.serial && piece.part<0 && external_tank(piece.store),"wrong object jettisoned");
            near(piece.mass,piece.fuel+Avionics::weight_of(piece.store),1.e-7,"dropped tank mass");
            dropped+=piece.mass;loose+=piece.fuel;
            const auto& support=a.structure.part(Pylon0+piece.station);
            require(support.payload==0. && !support.detached,"jettison broke the adapter");
        }
        near(remaining(a),0.,1.e-10,"jettison left inaccessible fuel");
        require(v.selected_weapon()==selected,"tank release changed weapon selection");
        near(aboard,loose,1.e-7,"lost carried liquid");
        near(before.mass_kg-a.flight.mass_kg,dropped,1.e-7,"jettison mass mismatch");
        require(v.drag(a.spec)<initial_cd,"dropped tank still produces drag");
        w.command(0,"jettison_tanks");
        near(before.mass_kg-a.flight.mass_kg,dropped,1.e-7,"repeated release changed mass");
        w.advance(1);
        near(before.mass_kg-a.flight.mass_kg,dropped,.05,"dropped tank returned on next FDM step");
        std::cout<<c.id<<" external "<<stock<<" transferred "<<transferred<<" dropped "<<dropped<<'\n';
    }
}
void first_moment(Terrain& terrain){
    auto m=setup(examples[0],1.);
    m.center_tank=Weapon::none;
    m.wing_tanks={};
    World empty("data/fdm",terrain,m);
    const auto& air=empty.at(0);
    const auto& initial=air.flight;
    for(int side=0;side<2;++side){
        m.wing_tanks={};
        m.wing_tanks[side]=Weapon::eagle_tank;
        World loaded("data/fdm",terrain,m);
        const auto& a=loaded.at(0);
        const auto& f=a.flight;
        const auto& station=a.avionics.mounts[8+side];
        const auto delta=f.mass_center*f.mass_kg-initial.mass_center*initial.mass_kg;
        near((delta-station.location*station.weight_kg).length(),0.,2.e-4,"JSBSim CG misses a suspended point");
        require(f.inertia_kg_m2[0]>initial.inertia_kg_m2[0],"wing load missing from inertia");
        near(f.mass_kg-initial.mass_kg,station.weight_kg,.0001,"one-sided load silently mirrored");
    }
    m.wing_tanks={};
    m.fit->fill(Weapon::none);
    World bare("data/fdm",terrain,m);
    m.center_tank=Weapon::eagle_tank;
    World center("data/fdm",terrain,m);
    auto& c=center.at(0);
    near(c.flight.mass_kg-bare.at(0).flight.mass_kg,c.avionics.mounts[10].weight_kg,.0001,"double counted centreline");
    auto cold=setup(examples[0]);cold.scenario=Scenario::cold;
    World parked("data/fdm",terrain,cold);
    parked.advance(60);
    const auto fuel=remaining(parked.at(0));
    parked.command(0,"jettison_tanks");
    require(parked.debris.empty() && parked.at(0).flight.wow,"ground release interlock");
    parked.advance(60);
    near(fuel,remaining(parked.at(0)),1.e-8,"unpowered tank pressurised itself");
}
void leak_and_fracture(Terrain& terrain){
    auto m=setup(examples[1],.91);
    World w("data/fdm",terrain,m);
    auto& a=w.at(0);
    auto& tank=a.avionics.mounts[6];
    const int id=Pylon6;
    const double kg=tank.fuel_kg;
    const auto bottom=tank.location-Vec{0.,Avionics::envelope(tank.store).y,0.};
    a.absorb(id,bottom,{0.,1.,0.},1.);
    require(tank.aperture_m2==0.,"small tap perforated shell");
    a.absorb(id,bottom,{0.,1.,0.},5200.);
    require(tank.aperture_m2>0.,"contact work did not open wetted wall");
    w.advance(1);
    require(tank.leak_kg_s>0. && a.fuel_released_kg>0.,"low breach remained dry");
    near(kg-tank.fuel_kg,(tank.leak_kg_s+tank.transfer_kg_s)*fixed_dt,1.e-8,"leak debit counted twice");
    const double retained=tank.fuel_kg;
    Structure::Bearing carried{};
    const auto& p=a.structure.part(id);
    const double demand=2.*a.structure.station_strength(6);
    a.structure.contact_limit(id,bottom,{0.,demand,0.},carried);
    require(p.detached,"failed bracket retained its load");
    w.advance(1);
    require(!w.debris.empty() && tank.state==Rack::damaged,"no released adapter");
    const auto piece=std::find_if(w.debris.begin(),w.debris.end(),[=](const auto& d){return d.part==id;});
    require(piece!=w.debris.end() && piece->store==Weapon::fulcrum_tank,"detached tank lost its identity");
    near(piece->fuel,retained,1.e-7,"fracture created or discarded fuel");
    near(remaining(a),0.,1.e-9,"severed tank still connected");
}
void rate(Terrain& terrain){
    double reference=0.;
    for(int hz:{120,480,720,30}){
        auto m=setup(examples[1],.73);
        m.physics_hz=hz;
        World w("data/fdm",terrain,m);
        auto& a=w.at(0);
        const auto fuel=remaining(a);
        w.advance(hz);
        const double moved=fuel-remaining(a);
        if(hz==120)reference=moved;
        near(moved,reference,.035,"transfer depends on solver frequency");
    }
}
}

int main(int argc,char** argv){
    try{
        if(argc>1)std::filesystem::current_path(argv[1]);
        Terrain terrain("data/terrain/strait.acd");
        catalogue();
        fit_and_drop(terrain);
        first_moment(terrain);
        leak_and_fracture(terrain);
        rate(terrain);
        return 0;
    }catch(const std::exception& e){std::cerr<<e.what()<<'\n';return 1;}
}
