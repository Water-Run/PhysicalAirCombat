// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/flight.hpp>
#include <algorithm>
#include <cmath>
#include <filesystem>
#include <iostream>
#include <stdexcept>
using namespace aircombat;
namespace {
void check(bool ok,const char* why){if(!ok)throw std::runtime_error(why);}
double sum_masses(const World& w,int owner){
    double mass=0.;
    for(const auto& c:w.wreckage)if(c.owner==owner)mass+=c.mass();
    for(const auto& c:w.debris)if(c.owner==owner)mass+=c.mass;
    return mass;
}
void fracture(Terrain& atlas){
    for(auto id:{"F-20","MiG-29A","F-15C","J-7G","J-10A","B-36J"}){
        const auto& spec=airframe(id);
        FlightState f;
        f.mass_kg=spec.dry_mass+800;f.fuel_kg=800;f.tanks_kg={140.,140.,520.};
        f.inertia_kg_m2=spec.inertia;
        f.east_mps=66.;f.climb_mps=7.;f.north_mps=-11.;
        f.latitude_deg=26.;f.longitude_deg=119.;f.altitude_m=3200.;
        f.roll_deg=23.;f.pitch_deg=6.;f.heading_deg=175.;
        f.p_rad_s=.73;f.r_rad_s=.173;f.q_rad_s=-.98;
        const auto m=Motion::flight(f);
        const double work=f.mass_kg*5350.;
        Structure structure(spec);
        const auto site=structure.part(Nose).center;
        auto cloud=disintegrate(structure,f,0.,site,{0,1,0},work,false,73U);
        const auto dust=disintegrate(structure,f,0.,site,{0,1,0},work*2.75,false,73U);
        std::cout<<id<<" fragments "<<cloud.shards.size()<<" / "<<dust.shards.size()
                 <<" mass residual "<<cloud.mass()-m.mass<<" energy fraction "<<
                    (cloud.energy()-m.kinetic_energy())/work<<'\n';
        check(cloud.shards.size()>120 && dust.shards.size()>cloud.shards.size(),"fracture work ordering");
        check(std::abs(cloud.mass()-m.mass)<.00001,"fragment mass loss");
        check((cloud.momentum()-m.velocity*m.mass).length()<1.e-5,"fragment linear momentum drift");
        const auto spin=m.basis.world({m.omega.x*m.inertia.x,m.omega.y*m.inertia.y,m.omega.z*m.inertia.z});
        check((cloud.angular_momentum()-spin).length()<1.e-3,"orbital angular momentum drift");
        check(cloud.energy()<=m.kinetic_energy()+work,"fragment kinetic energy creation");
        for(int i=0;i<20;++i)cloud.advance(atlas,{2.,-1.,3.});
        check(std::all_of(cloud.shards.begin(),cloud.shards.end(),[](const auto& s){
            return s.mass>0 && s.center.finite()&&s.velocity.finite()&&s.omega.finite()&&
                   std::abs(s.axes.back.length()-1.)<1.e-7;
        }),"invalid spinning material cell");
    }
}
World pair(Terrain& atlas,double lateral,double vertical,double apart,double speed,double threshold,int loadout=3) {
    Mission m;m.aircraft="F-20";m.loadout=loadout;m.weather=Weather::clear;m.breakup_kj_kg=threshold;
    World w("data/fdm",atlas,m);
    w.slots.clear();
    const Geo start{26.,119.,3500.};
    for(int i=0;i<2;++i){
        Start f;
        f.aircraft=m.aircraft;f.heading_deg=i?180.:0.;f.tas_mps=speed;
        const auto where=i?Vec{lateral,vertical,-apart}.added_to(start):start;
        f.latitude_deg=where.lat;f.longitude_deg=where.lon;f.altitude_m=where.alt;
        f.pitch_deg=0.;f.ground_m=atlas.surface(where.lat,where.lon);f.fuel=.73;
        Avionics fit;fit.set_loadout(m,airframe(f.aircraft));f.mounts_kg=fit.suspended();
        f.store_kg=fit.weight()[0]+fit.weight()[1];
        w.slots.push_back(std::make_unique<AircraftSlot>(i,0,Control::pilot,"data/fdm",f,m));
    }
    return w;
}
void midair(Terrain& atlas){
    auto pass=pair(atlas,9.8,0.,23.,178.,2.65);
    pass.advance(24);
    check(pass.history.size()==1 && pass.at(0).alive()&&pass.at(1).alive(),"near miss generated phantom collision");
    auto glancing=pair(atlas,7.77,0.,18.,157.,2.65);
    glancing.advance(48);
    for(int i=0;i<2;++i){
        auto& p=glancing.at(i);
        std::cout<<"glance "<<i<<" end "<<int(p.end)<<" part "<<p.impact_part<<" links "<<p.structure.broken_links()
                 <<" roll "<<p.flight.roll_deg<<" work "<<p.crush_joules<<'\n';
        check(p.alive() && p.last_collision>0 && p.impact_part==WingR,"glancing collision localised to the wrong section");
        check(p.structure.part(WingL).integrity()>.93,"undamaged opposite wing lost");
    }
    check(glancing.at(0).structure.broken_links()+glancing.at(1).structure.broken_links()>0,
          "wingtip collision did not load either truss");
    auto mounted=pair(atlas,7.77,0.,18.,157.,2.65,0);
    mounted.advance(48);
    for(auto& p:mounted.slots) {
        std::cout<<"loaded pass "<<p->id<<" part "<<p->impact_part<<" end "<<int(p->end)
                 <<" lost mount "<<p->structure.part(Pylon3).detached<<'\n';
        check(p->alive() && p->structure.part(Pylon3).detached && !p->structure.part(Pylon2).detached,
              "external rack strike transmitted terminal work to the fuselage");
    }
    // A perpendicular pass clips the other aircraft's centre section.
    // Inspect both material IDs, independent of later impulse exchange.
    Structure sample(airframe("F-20"));
    auto surface=collision_skin(sample,{},0.);
    Motion first{{26.,119.,2400.},Frame(0.,0.,0.),{0.,0.,-91.}};
    Motion second{Vec{4.13,-.14,1.56}.added_to(first.pos),Frame(0.,0.,0.),{-14.,0.,-91.}};
    bool crossed=false;
    for(const auto& x:surface)if(x.bounds.part==WingR)
        for(const auto& y:surface)if(y.bounds.part==Keel){
            const auto hit=intersect(first,x,second,y,fixed_dt);
            crossed|=hit && hit->id_a==WingR && hit->id_b==Keel;
        }
    check(crossed,"wing-fuselage cell contact missing");
    auto lethal=pair(atlas,0.,0.,24.,201.,2.65);
    const auto mass=lethal.at(0).flight.mass_kg;
    lethal.advance(14);
    for(int i=0;i<2;++i){
        const auto& p=lethal.at(i);
        std::cout<<"direct "<<i<<" end "<<int(p.end)<<" part "<<p.impact_part<<" fragments "<<sum_masses(lethal,i)
                 <<" J/kg "<<p.crush_joules/mass<<'\n';
        check(p.end==End::shattered && p.impact_part==Nose,"high-energy head-on impact");
        check(std::abs(sum_masses(lethal,i)-mass)<.5,"missing mass after head-on");
        check(!p.flight.engines[0].running && p.velocity().length()==0.,"powered invisible parent");
    }
    const auto location=lethal.at(0).geo();
    lethal.command(0,"start");
    lethal.advance(24);
    check(Vec::between(location,lethal.at(0).geo()).length()<1.e-7 && lethal.wreckage.size()==2,
          "anchor moved or a duplicate terminal event fired");
    auto delayed=pair(atlas,0.,0.,19.,90.,25.);
    delayed.advance(3);
    check(delayed.at(0).last_collision>=0 && delayed.at(0).end!=End::shattered,
          "adjustable fracture threshold ignored");
}
void ground(Terrain& atlas){
    Mission m;m.weather=Weather::clear;
    for(double speed:{6.,115.}){
        World w("data/fdm",atlas,m);
        auto& p=w.at(0);
        auto& f=p.flight;
        f.altitude_m=f.ground_m+.8;f.agl_m=.8;
        f.north_mps=f.east_mps=0.;f.climb_mps=-speed;
        f.pitch_deg=0.;f.roll_deg=0.;f.wow=false;
        p.enter_wreck(End::wreck);
        w.advance(20);
        std::cout<<"ground "<<speed<<" end "<<int(p.end)<<" work/kg "<<p.crush_joules/f.mass_kg<<'\n';
        check((p.end==End::shattered)==(speed>90.),"ground breakup threshold");
        if(speed>90.){
            check(!w.wreckage.empty() && w.wreckage[0].shards.size()>100,"missing debris");
            check(p.flight.wow && !p.water_contact,"solid contact misidentified");
        }
    }
}
}
int main(int argc,char** argv){
    if(argc>1)std::filesystem::current_path(argv[1]);
    Terrain t("data/terrain/strait.acd");
    int fail=0;
    for(auto fun:{fracture,midair,ground})try{fun(t);}
        catch(const std::exception& e){std::cerr<<"FAILED "<<e.what()<<'\n';++fail;}
    return fail;
}
