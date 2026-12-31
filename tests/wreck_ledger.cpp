// Energy ledger of an aircraft dropped flat on a runway, gear up. For looking
// into a rebound; impact_checks holds the limits.
//   wreck_ledger ROOT                                   standard table
//   wreck_ledger ROOT ID SPEED HZ [PITCH ROLL GAP]      one fall
// GAP is the height of the lowest skin over the ground at the start, .3 m by
// default. A negative one starts inside the ground, which no flight does.
#include <aircombat/flight.hpp>
#include <aircombat/scenery.hpp>
#include <algorithm>
#include <cstdlib>
#include <filesystem>
#include <iomanip>
#include <iostream>
#include <string>
#include <vector>
using namespace aircombat;

namespace {
struct Case {std::string id;double speed;int hz;double pitch=0.,roll=0.,gap=.3;};
struct Sum {double kinetic=0.,potential=0.,momentum=0.,mass=0.,rising=0.,fastest=0.;};

Sum tally(const World& w,const FlightState& f){
    Sum s;
    const auto add=[&](double mass,Vec v,double spin,double height){
        s.mass+=mass;
        s.kinetic+=.5*mass*v.squared()+spin;
        s.potential+=mass*gravity*height;
        s.momentum+=mass*v.y;
        if(v.y>0.)s.rising+=.5*mass*v.y*v.y;
        if(mass>1.)s.fastest=std::max(s.fastest,v.length());
    };
    if(f.mass_kg>1.e-6){
        const auto q=Motion::flight(f);
        add(f.mass_kg,q.velocity,q.kinetic_energy()-.5*f.mass_kg*q.velocity.squared(),
            f.altitude_m+q.basis.world(q.mass_center).y-f.ground_m);
    }
    for(const auto& d:w.debris){
        const Vec j=d.inertia(),o=d.spin;
        add(d.mass,d.vel,.5*(j.x*o.x*o.x+j.y*o.y*o.y+j.z*o.z*o.z),d.pos.alt-f.ground_m);
    }
    for(const auto& set:w.wreckage)for(const auto& p:set.shards)
        add(p.mass,p.velocity,.5*p.inertia()*p.omega.squared(),set.origin.alt+p.center.y-f.ground_m);
    return s;
}

void fall(Terrain& atlas,const Case& c){
    Mission m;m.aircraft=c.id;m.weather=Weather::clear;m.physics_hz=c.hz;
    World w("data/fdm",atlas,m);
    auto& p=w.at(0);auto& f=p.flight;
    const auto level=runways().front().point(1200.,0.);
    f.latitude_deg=level.lat;f.longitude_deg=level.lon;f.ground_m=atlas.elevation(level.lat,level.lon);
    f.north_mps=f.east_mps=0.;f.climb_mps=-c.speed;
    f.pitch_deg=c.pitch;f.roll_deg=c.roll;f.p_rad_s=f.q_rad_s=f.r_rad_s=0.;f.wow=false;
    f.altitude_m=f.ground_m+50.;f.agl_m=50.;
    const auto q=Motion::flight(f);
    double low=0.;
    for(const auto& face:collision_skin(p.structure,f,0.))if(!gear_part_id(face.bounds.part))
        for(const auto& v:face.point)low=std::min(low,q.basis.world(v).y);
    f.agl_m=c.gap-low;f.altitude_m=f.ground_m+f.agl_m;
    p.enter_wreck(End::wreck);

    Sum a=tally(w,f);
    const Sum start=a;
    double hull=0.,pieces=0.,gained=0.,rising=0.,fastest=0.,centre=-1.e9,body=-1.e9,body_kg=0.;
    bool counted=false;
    for(int i=0;i<c.hz;++i){
        w.advance(1);
        const Sum b=tally(w,f);
        // The hull keeps its last contact work once it has gone to pieces.
        const bool gone=p.end==End::shattered;
        const double work=gone && counted?0.:p.contact_energy;
        counted=gone;
        const double rest=a.kinetic+a.potential-b.kinetic-b.potential-work;
        hull+=work;
        (rest<0.?gained:pieces)+=rest;
        rising=std::max(rising,b.rising);
        fastest=std::max(fastest,b.fastest);
        centre=std::max(centre,b.momentum/b.mass);
        if(f.mass_kg>1. && f.climb_mps>body){body=f.climb_mps;body_kg=f.mass_kg;}
        a=b;
    }
    std::cout<<std::fixed<<std::setprecision(2)<<c.id<<' '<<c.speed<<" m/s, "<<c.hz<<" Hz, pitch "<<c.pitch
        <<", roll "<<c.roll<<", gap "<<c.gap<<": MJ before "<<start.kinetic/1.e6<<", height "
        <<(start.potential-a.potential)/1.e6<<", hull crush and slide "<<hull/1.e6<<", pieces and air "
        <<pieces/1.e6<<", gained "<<gained/1.e6<<", left "<<a.kinetic/1.e6<<", upward "<<rising/1.e6
        <<" ("<<100.*rising/start.kinetic<<"%); m/s up, all "<<centre<<", hull ";
    if(body_kg>0.)std::cout<<body<<" at "<<body_kg<<" kg";
    else std::cout<<"none";
    std::cout<<", fastest piece "<<fastest<<std::endl;
}
}

int main(int argc,char** argv){
    if(argc<2 || (argc>2 && argc<5)){
        std::cerr<<"usage: wreck_ledger ROOT [ID SPEED HZ [PITCH ROLL GAP]]\n";
        return 2;
    }
    std::filesystem::current_path(argv[1]);
    Terrain atlas("data/terrain/strait.acd");
    const auto number=[&](int i,double other){return argc>i?std::atof(argv[i]):other;};
    std::vector<Case> cases;
    if(argc>2)cases.push_back({argv[2],number(3,60.),std::atoi(argv[4]),number(5,0.),number(6,0.),number(7,.3)});
    else {
        for(const char* id:{"F-20","J-12","MiG-29A","B737-800","B-52H"})for(double speed:{20.,60.,115.})
            cases.push_back({id,speed,540});
        cases.push_back({"J-12",60.,540,8.});
        cases.push_back({"MiG-29A",60.,120});
        cases.push_back({"F-20",60.,240});
        cases.push_back({"MiG-29A",115.,540,0.,0.,-.5});
    }
    for(const auto& c:cases)fall(atlas,c);
}
