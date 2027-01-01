// SPDX-License-Identifier: GPL-3.0-or-later
// Shear, bending and torsion along the fuselage against loads whose answer is
// known, and the recorded forces against the momentum the aircraft gained.
#include <aircombat/flight.hpp>
#include <algorithm>
#include <cmath>
#include <filesystem>
#include <iostream>
#include <stdexcept>
#include <string>

using namespace aircombat;
namespace {
void check(bool ok,const std::string& why){if(!ok)throw std::runtime_error(why);}
struct Push {int part;Vec at,force;};

// Loads that balance one another accelerate nothing, so the section load
// between them follows from statics alone, whatever the mass distribution.
const HullSection& between(Structure& body,std::initializer_list<Push> loads,double z){
    FlightState f;
    f.mass_kg=body.spec().dry_mass;
    for(const auto& p:loads)body.reaction(p.part,p.at,p.force*fixed_dt);
    body.update(f,{},{});
    const auto& cuts=body.hull_sections();
    return *std::ranges::min_element(cuts,{},[&](const auto& c){return std::abs(c.station-z);});
}
void statics(const char* id){
    set_physics_hz(360);
    const auto& type=airframe(id);
    const Structure whole(type);
    const auto& nose=whole.part(Nose);const auto& keel=whole.part(Keel);const auto& tail=whole.part(Tail);
    const double a=nose.center.z,b=keel.center.z,c=tail.center.z;
    const double push=type.dry_mass,tolerance=1.e-6*push*type.length_m;
    const auto near=[&](Vec got,Vec want,const char* what){
        if((got-want).length()>tolerance)std::cout<<what<<' '<<got.x<<' '<<got.y<<' '<<got.z<<" for "<<want.x<<' '<<want.y<<' '<<want.z<<'\n';
        check((got-want).length()<=tolerance,std::string(id)+" "+what);
    };
    // Three-point bending, first upright and then sideways. The middle load
    // shares itself so that neither force nor couple is left over.
    const double fore=push*(c-b)/(c-a),aft=push*(b-a)/(c-a);
    for(double z:{.5*(a+b),.5*(b+c)}){
        Structure body(type);
        const auto& cut=between(body,{{Nose,{0.,0.,a},{0.,fore,0.}},{Keel,{0.,0.,b},{0.,-push,0.}},{Tail,{0.,0.,c},{0.,aft,0.}}},z);
        const double s=cut.station,left=s>b?push:0.;
        near(cut.force,{0.,fore-left,0.},"vertical shear");
        near(cut.moment,{-(a-s)*fore+(b-s)*left,0.,0.},"vertical bending");
        Structure other(type);
        const auto& turn=between(other,{{Nose,{0.,0.,a},{fore,0.,0.}},{Keel,{0.,0.,b},{-push,0.,0.}},{Tail,{0.,0.,c},{aft,0.,0.}}},z);
        check(std::abs(turn.force.x-(fore-left))<=tolerance,std::string(id)+" side shear");
        check(std::abs(turn.moment.y-((a-s)*fore-(b-s)*left))<=tolerance,std::string(id)+" side bending");
    }
    // A couple about the long axis, taken out again at the other end.
    Structure body(type);
    const double r=.5*keel.half.x;
    const auto& twist=between(body,{{Nose,{r,0.,a},{0.,push,0.}},{Nose,{-r,0.,a},{0.,-push,0.}},
                                    {Tail,{r,0.,c},{0.,-push,0.}},{Tail,{-r,0.,c},{0.,push,0.}}},b);
    near(twist.force,{},"shear under torsion");
    near(twist.moment,{0.,0.,2.*r*push},"torsion");
    // Loads in balance leave nothing beyond the outermost of them.
    for(const auto* end:{&body.hull_sections().front(),&body.hull_sections().back()}){
        near(end->force,{},"load beyond the last force");
        near(end->moment,{},"moment beyond the last force");
    }
    // Mirrored loads on the two wings leave mirrored sections, if the aircraft
    // is its own mirror image. The nose leg of the Trident stands to port.
    double lean=0.;
    for(const auto& part:whole.parts())if(part.active)lean+=part.mass*part.center.x;
    if(std::abs(lean)>1.e-9*type.dry_mass){std::cout<<id<<" is not symmetric, "<<lean<<" kg m to starboard\n";return;}
    Structure left(type),right(type);
    const auto& wing=whole.part(WingR);
    const auto l=between(left,{{WingL,{-wing.center.x,wing.center.y,wing.center.z},{0.,push,-push}}},.5*(a+b));
    const auto m=between(right,{{WingR,wing.center,{0.,push,-push}}},.5*(a+b));
    near({l.force.x,l.force.y,l.force.z},{-m.force.x,m.force.y,m.force.z},"mirrored shear");
    near({l.moment.x,l.moment.y,l.moment.z},{m.moment.x,-m.moment.y,-m.moment.z},"mirrored moment");
}

struct Case {const char* id;const char* name;bool sea,gear;double speed,sink,pitch,seconds;};
void momentum(Terrain& atlas,const Case& k,int hz){
    const auto& type=airframe(k.id);
    Mission m;
    m.aircraft=k.id;m.weather=Weather::clear;m.physics_hz=hz;m.fuel=.4;
    m.assist=false;m.assist_level=0;m.pilot_tolerance=0.;
    auto& t=m.test;
    t.kind=TestConditions::Kind::flight;t.sea=k.sea;t.gear=k.gear;t.flaps=.67;t.power=.3;
    t.speed=k.speed;t.sink=k.sink;t.pitch=k.pitch;
    const double s=std::sin(k.pitch*radians);
    double low=type.plan.ribs[0].span+.5*type.length_m*s;
    if(k.gear)low=std::max(low,type.gear_height_m+s*std::max(std::abs(type.nose_x_m),std::abs(type.main_x_m)));
    t.height=low+.4;
    World w("data/fdm",atlas,m);
    auto& a=w.at(0);
    a.control=Control::pilot;
    a.input.touch.throttle=.3;
    double bend=0.,shear=0.;
    for(int i=0;i<int(k.seconds*w.hz) && a.end!=End::shattered;++i){
        w.step();
        for(const auto& cut:a.structure.hull_sections()){
            bend=std::max(bend,std::abs(cut.moment.x));
            shear=std::max(shear,std::abs(cut.force.y));
        }
    }
    const auto& audit=a.structure.momentum_audit();
    const double total=audit.exchanged+audit.contact,share=audit.missing.length()/total;
    std::cout<<k.id<<' '<<k.name<<' '<<hz<<" Hz: end "<<int(a.end)<<", largest bending "<<bend/1.e6<<" MN m, shear "<<shear/1.e6
             <<" MN, unexplained "<<100.*share<<" %, recoil of lost parts "<<100.*audit.released.length()/total<<" %\n";
    check(share<.01,std::string(k.id)+" "+k.name+" has a contact that the hull does not record");
}
}
int main(int argc,char** argv){
    try{
        if(argc>1)std::filesystem::current_path(argv[1]);
        for(const auto& entry:std::filesystem::directory_iterator("data/fdm/aircraft"))
            if(entry.is_directory())statics(entry.path().filename().string().c_str());
        Terrain atlas("data/terrain/strait.acd");
        for(int hz:{360,540})for(const Case& k:{
            Case{"B737-800","runway",false,true,72.,3.05,4.,3.},Case{"B737-800","water",true,false,62.,3.8,10.,3.},
            Case{"B737-800","hard crash",false,true,72.,14.,4.,2.},Case{"F-15C","runway",false,true,76.,3.05,4.,3.},
            Case{"F-15C","belly",false,false,76.,3.,4.,3.}})momentum(atlas,k,hz);
    }catch(const std::exception& e){std::cerr<<"FAILED "<<e.what()<<'\n';return 1;}
}
