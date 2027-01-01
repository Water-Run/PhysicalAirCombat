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
    {"J-10A",24,25,7},{"F-5A",20,20,7},{"J-12",0,23,6},{"J-8I",27,0,7},{"F-CK-1A",0,28,8},{"B737-800",0,0,6}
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
        if(m.aircraft=="J-8I")std::fill_n(fit.begin(),4,Weapon::pl2b);
        if(m.aircraft=="F-CK-1A"){
            fit[2]=fit[3]=Weapon::aim9p4;
            fit[4]=fit[5]=Weapon::tc1;
            fit[6]=fit[7]=Weapon::tc2;
        }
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
void lightning_training_fit(Terrain& terrain){
    Mission config;
    config.aircraft="Lightning-F6";config.scenario=Scenario::runway;
    config.weather=Weather::clear;config.physics_hz=live_physics_hz;
    config.fuel=.75;
    const auto fields=runways();
    const auto runway=std::find_if(fields.begin(),fields.end(),[](const auto& r){
        return r.airport=="RCBS" && r.number=="06";
    });
    require(runway!=fields.end(),"missing RCBS 06");
    config.runway=int(runway-fields.begin());
    const auto& spec=airframe(config.aircraft);
    constexpr auto exhibit=Weapon::red_top_training;
    require(!payload(exhibit) && !external_tank(exhibit),"inert exhibit entered the trial catalogue");
    for(int k=0;k<spec.station_count();++k){
        require(Avionics::accepts(spec,k,exhibit)==(k<2),"display body on unused station");
        require(!Avionics::accepts(airframe("F-15C"),k,exhibit),"aircraft accepted a foreign exhibit");
        require(spec.body_station(k)==(k<2),"fuselage rail transferred mass to wing");
    }
    const auto kg=Avionics::weight_of(exhibit);
    require(kg>0.,"missing inert mass");
    double empty_mass=0.;
    for(int preset:{3,0,1,2}){
        config.loadout=preset;
        World w("data/fdm",terrain,config);
        auto& a=w.at(0);
        auto& av=a.avionics;
        const bool fitted=preset==0 || preset==1;
        if(preset==3)empty_mass=a.flight.mass_kg;
        near(a.flight.mass_kg-empty_mass,fitted?2.*kg:0.,.01,"ground start disagreed with suspended mass");
        require((av.drag(spec)>0.)==fitted,"exhibit drag did not follow the fit");
        for(int i=0;i<2;++i){
            const auto& station=av.mounts[i];
            require(station.attached()==fitted && station.store==(fitted?exhibit:Weapon::none),"preset not fitted");
            near(av.weight()[i],fitted?kg:0.,1.e-8,"incorrect side mass");
            if(!fitted)continue;
            const auto& rail=a.structure.part(Pylon0+i);
            require(rail.parent==Keel && rail.active && !rail.detached,"fuselage fitting unsupported");
            near(rail.payload,kg,1.e-8,"suspension mass mismatch");
            near((station.location-spec.stations[i]).length(),0.,1.e-8,"misplaced exhibit");
            av.rack=i;
            require(av.selected_weapon()==Weapon::none,"exhibit selectable by index");
            av.cycle_weapon();
            require(av.rack==-1,"inert attachment entered trigger cycle");
        }
        w.advance(54);
        require(a.alive() && av.mounts[0].attached()==fitted && av.mounts[1].attached()==fitted,
                "fit changed while parked");
        std::cout<<"RCBS 06 preset "<<preset<<", carried "<<av.weight()[0]+av.weight()[1]
                 <<" kg, airframe "<<a.flight.mass_kg<<" kg\n";
    }
    config.fit.emplace().fill(Weapon::none);
    (*config.fit)[1]=exhibit;
    Avionics one;
    one.set_loadout(config,spec);
    require(one.weight()[0]==0. && one.weight()[1]==kg,"explicit asymmetric fit ignored");
}
void eagle_standard_loadout(Terrain& terrain){
    const auto& spec=airframe("F-15C");
    require(spec.station_count()==8 && spec.carrier_count()==11 && spec.center_index()==10,
            "unexpected F-15C station layout");
    const std::array<Weapon,8> standard{
        Weapon::aim120c5,Weapon::aim120c5,Weapon::aim9m,Weapon::aim9m,
        Weapon::aim120c5,Weapon::aim120c5,Weapon::aim120c5,Weapon::aim120c5
    };
    const double amraam=Avionics::weight_of(Weapon::aim120c5);
    const double sidewinder=Avionics::weight_of(Weapon::aim9m);
    const double side_mass=3.*amraam+sidewinder;
    require(spec.stations[2].x!=0. && std::abs(spec.stations[2].x)>std::abs(spec.stations[0].x) &&
            spec.stations[2].x*spec.stations[3].x<0. &&
            spec.stations[4].x<0. && spec.stations[5].x>0. &&
            spec.stations[4].z>0. && spec.stations[5].z>0. &&
            spec.stations[6].z<0. && spec.stations[7].z<0.,
            "F-15C wing outer or body corner positions changed");
    for(int k=0;k<8;++k){
        for(auto model:{Weapon::aim120,Weapon::aim120b,Weapon::aim120c5}){
            require(Avionics::accepts(spec,k,model),"AMRAAM refused on combat station");
            require(!Avionics::accepts(airframe("F-20"),k,model),"prototype received a later missile");
        }
        require(Avionics::accepts(spec,k,Weapon::aim9m)==(k<4),"AIM-9M station compatibility changed");
        for(auto model:{Weapon::aim7,Weapon::aim7f})
            require(Avionics::accepts(spec,k,model)==(k>=4),"Sparrow requires a fuselage ejector");
        require(Avionics::accepts(spec,k,Weapon::aim9x)==(k<4),"Sidewinder requires a wing rail");
    }

    Mission m;
    m.aircraft="F-15C";m.scenario=Scenario::free;m.loadout=0;m.weather=Weather::clear;
    Avionics v;
    v.set_loadout(m,spec);
    int amraams=0,sidewinders=0;
    for(int k=0;k<spec.station_count();++k){
        const auto& slot=v.mounts[k];
        require(slot.store==standard[k] && slot.attached(),"standard preset station mismatch");
        require(Avionics::accepts(spec,k,slot.store),"standard preset loaded incompatible store");
        require((slot.location-spec.stations[k]).length()<1.e-12,"preset mount left its station");
        near(slot.weight_kg,Avionics::weight_of(slot.store),1.e-10,"preset store weight");
        amraams+=slot.store==Weapon::aim120c5?1:0;
        sidewinders+=slot.store==Weapon::aim9m?1:0;
    }
    require(amraams==6 && sidewinders==2,"standard preset is not six AIM-120C-5 plus two AIM-9M");
    for(int k=8;k<spec.carrier_count();++k)
        require(!v.mounts[k].attached() && v.mounts[k].store==Weapon::none,"unrequested tank fitted");
    require(v.visible_count(spec)==spec.station_count(),"visible mounts differ from eight stations");
    near(v.weight()[0],side_mass,1.e-9,"left standard store mass");
    near(v.weight()[1],side_mass,1.e-9,"right standard store mass");
    near(v.weight()[0]+v.weight()[1],6.*amraam+2.*sidewinder,1.e-9,"total standard store mass");
    require(v.drag(spec)>0.,"standard preset produced no drag");
    require(v.gun_rounds==Avionics::gun_capacity(spec) && v.rack==0 &&
            v.selected_weapon()==Weapon::aim120c5,"initial weapon selection not on AIM-120");
    const int expected_rack[]={1,2,3,4,5,6,7,-1,0};
    const Weapon expected_weapon[]={Weapon::aim120c5,Weapon::aim9m,Weapon::aim9m,Weapon::aim120c5,
        Weapon::aim120c5,Weapon::aim120c5,Weapon::aim120c5,Weapon::gun,Weapon::aim120c5};
    for(int step=0;step<9;++step){
        v.cycle_weapon();
        require(v.rack==expected_rack[step] && v.selected_weapon()==expected_weapon[step],
                "weapon cycle order disagrees with loaded rails");
    }

    Mission wet=m;
    wet.center_tank=Weapon::eagle_tank;
    wet.wing_tanks={Weapon::eagle_tank,Weapon::eagle_tank};
    wet.external_fuel=.5;
    Avionics with_tanks;
    with_tanks.set_loadout(wet,spec);
    require(with_tanks.visible_count(spec)==spec.carrier_count(),"tank carriers not visible");
    for(int k=0;k<8;++k)
        require(with_tanks.mounts[k].store==standard[k],"tanks disturbed missile preset");
    for(int k=8;k<spec.carrier_count();++k)
        require(with_tanks.mounts[k].tank() && with_tanks.mounts[k].store==Weapon::eagle_tank &&
                Avionics::accepts(spec,k,Weapon::eagle_tank),"eagle tank carrier incompatible");

    struct PresetExpectation{int loadout;Scenario scenario;std::array<Weapon,8> stores;};
    const std::array<Weapon,8> legacy_std{Weapon::aim9m,Weapon::aim9m,Weapon::aim9m,Weapon::aim9m,
        Weapon::aim7,Weapon::aim7,Weapon::aim7,Weapon::aim7};
    const std::array<Weapon,8> close_air{Weapon::aim9l,Weapon::aim9l,Weapon::aim9l,Weapon::aim9l,
        Weapon::none,Weapon::none,Weapon::none,Weapon::none};
    const std::array<Weapon,8> ground_wing{Weapon::aim9m,Weapon::aim9m,Weapon::aim9m,Weapon::aim9m,
        Weapon::none,Weapon::none,Weapon::none,Weapon::none};
    const std::array<Weapon,8> clean_fit{Weapon::none,Weapon::none,Weapon::none,Weapon::none,
        Weapon::none,Weapon::none,Weapon::none,Weapon::none};
    for(const auto& e:std::array<PresetExpectation,5>{{
        {0,Scenario::range,legacy_std},
        {1,Scenario::free,close_air},
        {2,Scenario::free,ground_wing},
        {2,Scenario::range,ground_wing},
        {3,Scenario::free,clean_fit}}}){
        Mission p;
        p.aircraft="F-15C";p.loadout=e.loadout;p.scenario=e.scenario;
        Avionics pv;
        pv.set_loadout(p,spec);
        for(int k=0;k<8;++k)
            require(pv.mounts[k].store==e.stores[k] && !pv.mounts[k].tank(),
                    "other F-15C preset changed");
        if(e.loadout==3)near(pv.weight()[0]+pv.weight()[1],0.,1.e-12,"clean preset gained mass");
    }

    Mission snapshot=m;
    snapshot.scenario=Scenario::range;
    Avionics range_fit;
    range_fit.set_loadout(snapshot,spec);
    Mission ranged;
    ranged.aircraft="F-15C";ranged.scenario=Scenario::free;ranged.loadout=0;
    Avionics free_fit;
    free_fit.set_loadout(ranged,spec);
    auto ui_fit=std::array<Weapon,max_stations>{};
    ui_fit.fill(Weapon::none);
    for(int k=0;k<spec.station_count();++k)ui_fit[k]=free_fit.mounts[k].store;
    Mission home_range=snapshot;
    home_range.fit=ui_fit;
    Avionics home_applied;
    home_applied.set_loadout(home_range,spec);
    for(int k=0;k<8;++k)
        require(range_fit.mounts[k].store!=Weapon::none &&
                home_applied.mounts[k].store==standard[k] &&
                home_applied.mounts[k].store==free_fit.mounts[k].store,
                "home.gd range preset snapshot diverged from standard fit");

    std::array<Weapon,max_stations> custom{};
    custom.fill(Weapon::none);
    custom[0]=Weapon::aim9m;custom[1]=Weapon::aim120;custom[2]=Weapon::aim120;
    custom[4]=Weapon::aim7;custom[5]=Weapon::aim120;custom[7]=Weapon::aim7;
    for(int loadout:{0,1,2})for(Scenario scenario:{Scenario::free,Scenario::range}){
        Mission cm;
        cm.aircraft="F-15C";cm.loadout=loadout;cm.scenario=scenario;cm.fit=custom;
        Avionics cv;
        cv.set_loadout(cm,spec);
        for(int k=0;k<8;++k)
            require(cv.mounts[k].store==custom[k],"explicit custom fit overwritten by preset");
        require(std::abs(cv.weight()[0]-cv.weight()[1])>1.,"asymmetric custom mass balanced away");
    }

    const struct{const char* id;int loadout;std::array<Weapon,8> expected;} other[]{
        {"MiG-29A",0,{Weapon::r27,Weapon::r27,Weapon::r73,Weapon::r73,Weapon::r73,Weapon::r73,Weapon::none,Weapon::none}},
        {"MiG-29A",1,{Weapon::r60,Weapon::r60,Weapon::r73,Weapon::r73,Weapon::r73,Weapon::r73,Weapon::none,Weapon::none}},
        {"MiG-29A",2,{Weapon::practice,Weapon::pod,Weapon::r73,Weapon::r73,Weapon::none,Weapon::none,Weapon::none,Weapon::none}},
        {"J-10A",0,{Weapon::none,Weapon::none,Weapon::pl12,Weapon::pl12,Weapon::pl8,Weapon::pl8,Weapon::none,Weapon::none}},
        {"J-10A",2,{Weapon::practice,Weapon::pod,Weapon::none,Weapon::none,Weapon::none,Weapon::none,Weapon::none,Weapon::none}},
        {"J-7G",0,{Weapon::pl8,Weapon::pl8,Weapon::pl5e,Weapon::pl5e,Weapon::none,Weapon::none,Weapon::none,Weapon::none}},
        {"J-7G",1,{Weapon::pl5e,Weapon::pl5e,Weapon::pl5e,Weapon::pl5e,Weapon::none,Weapon::none,Weapon::none,Weapon::none}},
        {"F-20",0,{Weapon::aim7,Weapon::aim7,Weapon::aim9l,Weapon::aim9l,Weapon::none,Weapon::none,Weapon::none,Weapon::none}},
    };
    for(const auto& row:other){
        Mission om;
        om.aircraft=row.id;om.loadout=row.loadout;
        om.scenario=row.loadout==2?Scenario::range:Scenario::free;
        const auto& ospec=airframe(row.id);
        Avionics ov;
        ov.set_loadout(om,ospec);
        for(int k=0;k<ospec.station_count();++k)
            require(ov.mounts[k].store==row.expected[k],"other aircraft preset changed");
    }

    double clean_mass=0.;
    for(Scenario scenario:{Scenario::free,Scenario::runway,Scenario::cold}){
        Mission config;
        config.aircraft="F-15C";config.scenario=scenario;config.loadout=0;
        config.weather=Weather::clear;config.physics_hz=live_physics_hz;config.fuel=.75;
        Mission clean=config;
        clean.loadout=3;
        World empty("data/fdm",terrain,clean);
        const double baseline=empty.at(0).flight.mass_kg;
        if(clean_mass==0.)clean_mass=baseline;
        World w("data/fdm",terrain,config);
        auto& a=w.at(0);
        const auto& av=a.avionics;
        require(std::string_view(a.spec.id)=="F-15C","spawned wrong aircraft");
        require(av.visible_count(a.spec)==8,"spawned 3D mount count mismatch");
        for(int k=0;k<8;++k){
            const auto& mount=av.mounts[k];
            const auto& support=a.structure.part(Pylon0+k);
            require(mount.attached() && mount.store==standard[k],"spawned mount differs from preset");
            require(support.active && !support.detached,"spawned station pylon missing");
            if(k>=4)require(support.parent==Keel,"body-corner station not carried by fuselage");
            near(support.payload,mount.weight_kg,1.e-6,"structure payload missed store mass");
            near(av.suspended()[k],mount.weight_kg,1.e-9,"FDM suspended mass differs from avionics");
        }
        near(av.weight()[0],side_mass,1.e-6,"spawned left mass summary");
        near(av.weight()[1],side_mass,1.e-6,"spawned right mass summary");
        near(a.flight.mass_kg-baseline,6.*amraam+2.*sidewinder,.01,"aircraft mass omitted store change");
        w.advance(120);
        require(a.alive() && av.selected_weapon()==Weapon::aim120c5,"spawned aircraft failed after opening steps");
        for(int k=0;k<8;++k){
            require(av.mounts[k].attached() && av.mounts[k].store==standard[k],"mounts changed in opening");
            near(a.structure.part(Pylon0+k).payload,av.mounts[k].weight_kg,1.e-6,"pylon load drifted");
        }
        std::cout<<"F-15C scenario "<<int(scenario)<<" standard carried "
                 <<av.weight()[0]+av.weight()[1]<<" kg, airframe "<<a.flight.mass_kg<<" kg\n";
    }

    Mission custom_world;
    custom_world.aircraft="F-15C";custom_world.scenario=Scenario::runway;custom_world.loadout=0;
    custom_world.weather=Weather::clear;custom_world.physics_hz=live_physics_hz;
    custom_world.fit=custom;
    World cw("data/fdm",terrain,custom_world);
    double custom_kg=0.;
    for(int k=0;k<8;++k){
        custom_kg+=cw.at(0).avionics.mounts[k].store==custom[k]?cw.at(0).avionics.mounts[k].weight_kg:0.;
        require(cw.at(0).avionics.mounts[k].store==custom[k],"world start overwrote custom template");
    }
    near(cw.at(0).flight.mass_kg-clean_mass,custom_kg,.01,"world custom fit mass mismatch");
}
void fit_and_drop(Terrain& terrain){
    for(const auto& c:examples){
        if(!airframe(c.id).player)continue;
        auto m=setup(c);
        World w("data/fdm",terrain,m);
        auto& a=w.at(0);
        const auto& v=a.avionics;
        const auto totals=v.weight();
        if(!c.wing && !c.center){
            // The 737 now has a player seat but no external tank station.
            near(remaining(a),0.,1.e-10,"clean aircraft invented external fuel");
            const double fuel=a.flight.fuel_kg;
            w.advance(120);
            near(remaining(a),0.,1.e-10,"unfitted reservoir received fuel");
            require(a.flight.fuel_kg<fuel,"internal fuel did not supply the engines");
            continue;
        }
        if(a.spec.carrier_count()>8){
            std::array<float,Structure::surface_width*Structure::surface_height*4> field{};
            a.structure.field(field.data(),a.flight);
            for(int i=8;i<a.spec.carrier_count();++i){
                const auto& mount=a.structure.part(Pylon0+i);
                const int row=61+i-8;
                const auto* out=field.data()+row*Structure::surface_width*4;
                require(mount.active && !mount.detached,"wet pylon absent at setup");
                near(out[0],mount.center.x,1.e-5,"wet station lattice lateral");
                near(out[1],mount.center.y,1.e-5,"wet station lattice height");
                near(out[2],mount.center.z,1.e-5,"wet station lattice longitudinal");
                near(out[4],mount.half.x,1.e-5,"wet station extent overwritten by airloads");
            }
        }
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
void residual_bearings(Terrain& terrain){
    for(int hz:{120,480,540,720}){
        Mission m;
        m.aircraft="J-7G";m.weather=Weather::clear;m.physics_hz=hz;
        m.assist=false;m.assist_level=0;m.pilot_tolerance=0.;
        World w("data/fdm",terrain,m);
        auto& a=w.at(0);
        w.advance(hz/5);
        const auto initial=a.avionics.mounts;
        a.enter_wreck(End::wreck);
        a.flight.p_rad_s=.65;
        double shift=0.;
        for(int i=0;i<hz/5;++i){
            w.step();
            for(int j=0;j<4;++j){
                const auto& mount=a.avionics.mounts[j];
                const auto seat=a.structure.station_point(j);
                require(mount.attached() && !a.structure.part(Pylon0+j).detached,
                        "light residual load broke the station");
                near((seat-mount.location).length(),0.,1.e-8,"free-body station left behind on the old wing pose");
                near(mount.weight_kg,initial[j].weight_kg,1.e-8,"residual pose changed carried mass");
                shift=std::max(shift,(seat-initial[j].location).length());
            }
        }
        require(shift>1.e-4,"residual bearing fixture never moved");
        std::cout<<"J-7G "<<hz<<" Hz suspension shift "<<shift<<" m\n";
    }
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
    require(tank.wall.area_m2==0.,"small tap perforated shell");
    a.absorb(id,bottom,{0.,1.,0.},5200.);
    require(tank.wall.area_m2>0.,"contact work did not open wetted wall");
    w.advance(1);
    require(tank.leak_kg_s>0. && a.fuel_released_kg>0.,"low breach remained dry");
    near(kg-tank.fuel_kg,(tank.leak_kg_s+tank.transfer_kg_s)*fixed_dt,1.e-8,"leak debit counted twice");
    const double retained=tank.fuel_kg;
    const auto& p=a.structure.part(id);
    const double demand=2.*a.structure.station_strength(6);
    // The load stays on until the aircraft has moved past the lugs' stretch.
    for(int k=0;k<60 && !p.detached;++k){
        Structure::Bearing carried{};
        a.structure.contact_limit(id,bottom,{0.,demand,0.},carried,1./400.,1./60.);
    }
    require(p.detached,"failed bracket retained its load");
    w.advance(1);
    require(!w.debris.empty() && tank.state==Rack::damaged,"no released adapter");
    const auto piece=std::find_if(w.debris.begin(),w.debris.end(),[=](const auto& d){return d.part==id;});
    require(piece!=w.debris.end() && piece->store==Weapon::fulcrum_tank,"detached tank lost its identity");
    near(piece->fuel,retained,1.e-7,"fracture created or discarded fuel");
    near(remaining(a),0.,1.e-9,"severed tank still connected");
    near(piece->wall.area_m2,tank.wall.area_m2,1.e-10,"fracture sealed an existing hole");
    require(piece->spray.mist_kg>0.,"source mist did not move to the severed shell");
    const auto dry=piece->mass-piece->fuel;
    w.advance(1);
    const auto later=std::find_if(w.debris.begin(),w.debris.end(),[=](const auto& d){return d.part==id;});
    require(later!=w.debris.end() && later->leak_kg_s>0. && later->fuel<retained,
            "detached shell stopped draining");
    near(later->mass-later->fuel,dry,1.e-8,"lost metal with spray");
}
void loose_tank(Terrain& terrain){
    const auto& fit=*external_tank(Weapon::fulcrum_tank);
    const Vec low{0.,-fit.radius,0.};
    double baseline=-1.;
    for(double fill:{0.,.65,1.}){
        const auto cfg=setup(examples[1],fill);
        World w("data/fdm",terrain,cfg);
        w.command(0,"jettison_tanks");
        require(w.debris.size()==1,"missing centre tank");
        auto& d=w.debris.front();
        if(baseline<0.)baseline=d.work_capacity;
        near(d.work_capacity,baseline,1.e-6,"liquid counted as structural metal");
        const double stock=d.fuel;
        d.advance_spray(1.,1.2,80.,false);
        near(d.fuel,stock,1.e-8,"intact coupling leaked");
        d.strike_tank(low,18000.);
        require(d.wall.area_m2>0.,"secondary contact did not open skin");
        d.advance_spray(1.,1.2,80.,false);
        near(d.mass-d.fuel,fit.dry_kg,1.e-8,"secondary leakage eroded dry wall");
        require(d.spray.burned_kg==0. && d.spray.flash_kg==0.,"cold impact ignited fuel");
        if(fill==0.){
            require(d.leak_kg_s==0. && d.spray.mist_kg==0.,"dry tank produced vapour");
            d.stopped=true;
            d.leak_kg_s=2.;
            w.advance(1);
            require(!w.debris.empty() && w.debris.front().leak_kg_s==0.,"sleeping dry tank retained a stale flow");
            continue;
        }
        require(d.leak_kg_s>0. && d.spray.mist_kg>0.,"wet low outlet gave no flow");
        near(d.fuel+d.spray.mist_kg+d.spray.vented_kg,stock,1.e-7,"spray balance");
        auto damaged=d;
        Motion loose{d.pos,Frame(0.,0.,0.),{0.,-12.,80.},{},
                     Motion::box_tensor(d.mass,d.half),d.mass};
        auto chips=damaged.erode(loose,low,{0.,1.,0.},d.work_capacity*.24,false);
        require(!chips.shards.empty() && damaged.mass>0. && damaged.wall.remaining<1.,
                "wall erosion did not leave a partially opened tank");
        near(damaged.mass+chips.mass(),d.mass,1.e-7,"eroded mass");
        near(damaged.fuel+damaged.spray.mist_kg+chips.fuel+chips.spray.mist_kg,
             d.fuel+d.spray.mist_kg,1.e-7,"tank and fragments duplicated liquid or mist");
        near(damaged.fuel/damaged.wall.remaining,d.fuel,1.e-7,"fill changed without drainage");
        if(fill<1.){
            const auto gauge=d.fuel;
            d.wall.apparent={0.,1.,0.};
            d.advance_spray(1.,1.2,80.,false);
            near(d.fuel,gauge,1.e-9,"upward opening remained wet");
            d.wall.apparent={};
            d.advance_spray(1.,1.2,80.,false);
            near(d.fuel,gauge,1.e-9,"unloaded liquid retained a 1g head");
        }
        d.wall.apparent={0.,-1.,0.};
        d.spray.heat=.87;
        double integral=0.,flash=0.;
        for(int i=0;i<120;++i){
            d.advance_spray(1.,1.2,80.,false);
            integral+=d.spray.burn_kg_s*fixed_dt;
            flash+=d.spray.flash_kg;
        }
        require(integral>0. && flash>0. && flash<=integral,"missing or duplicated light-off");
        near(integral,d.spray.burned_kg,1.e-9,"burn rate not derived from lost mass");
        near(d.fuel+d.spray.mist_kg+d.spray.vented_kg+d.spray.burned_kg,stock,1.e-7,
             "detached liquid, vapour and burned mass do not balance");
        d.advance_spray(1.,1.2,80.,true);
        require(d.leak_kg_s==0. && d.spray.flash_kg==0. && d.spray.burn_kg_s==0.,
                "submerged opening emitted airborne combustion");
    }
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
        lightning_training_fit(terrain);
        eagle_standard_loadout(terrain);
        fit_and_drop(terrain);
        first_moment(terrain);
        residual_bearings(terrain);
        leak_and_fracture(terrain);
        loose_tank(terrain);
        rate(terrain);
        return 0;
    }catch(const std::exception& e){std::cerr<<e.what()<<'\n';return 1;}
}
