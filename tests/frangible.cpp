// SPDX-License-Identifier: GPL-3.0-or-later
// Signs, approach lights and wind cones that give way: what they hold, what
// breaks them, and where the momentum and the work of a blow go.
#include <aircombat/flight.hpp>
#include <aircombat/frangible.hpp>
#include <algorithm>
#include <bit>
#include <cstdint>
#include <cmath>
#include <iomanip>
#include <iostream>
#include <stdexcept>
#include <string>
using namespace aircombat;

namespace {
int bad=0;
void check(bool good,const std::string& why){
    if(good)return;
    ++bad;
    std::cerr<<"FAIL "<<why<<'\n';
}
const Geo field{25.,121.,10.};
Floor level(Geo){return {field.alt,{0.,1.,0.},false};}
bool loose(const Fitting& f){return std::any_of(f.pieces.begin(),f.pieces.end(),[](const Piece& p){return !p.tied;});}

// The impactor of AC 150/5345-45C, 4.2.5.1: a rigid half tube, 1 m long and
// 250 mm across, on a vehicle of 3,000 kg.
struct Sled {
    Motion body;
    std::vector<SkinCell> face;
    explicit Sled(double speed,double height,double mass=3000.,Vec from={0.,0.,1.},double side=0.,double wide=1.){
        // Moves against the strip's back axis unless told otherwise.
        const Vec way=-from.normalized();
        body.mass=mass;
        body.inertia=Vec{1.,1.,1.}*mass*4.;
        body.velocity=way*speed;
        body.pos=(from.normalized()*.6+Vec{side,height,0.}).added_to(field);
        SkinCell cell;
        const double turn=std::atan2(from.x,from.z);
        const Frame frame(-turn*180./std::numbers::pi,0.,0.);
        const Shape cube{{},{.5*wide,.125,.125},0};
        for(int i=0;i<8;++i)cell.point[i]=frame.world(cube.corner(i));
        cell.fit(0);
        face={cell};
    }
};
struct Outcome {
    double impulse=0.,peak=0.,energy=0.,lost=0.,contact=0.;
    bool parted=false;
    double momentum_error=0.,energy_error=0.;
};
// One blow. rate is the clock of the contact, as the world has it.
Outcome blow(Fitting f,Sled s,double seconds=.6,double rate=2160.,bool falls=true){
    f.stand(field,0.);
    Outcome out;
    const double h=1./rate;
    const Vec before=s.body.velocity*s.body.mass;
    const double work=s.body.kinetic_energy();
    Fitting::Surroundings around;
    if(falls)around.ground=level;
    Vec passed{};
    double window=0.;
    std::vector<double> recent;
    for(int i=0;i<int(seconds*rate);++i){
        const Vec was=f.ledger.received;
        f.strike(s.body,s.face,h);
        s.body.integrate(h);
        f.advance(h,around);
        const double j=(f.ledger.received-was).length();
        // The force as a load cell at 2 kHz reads it.
        recent.push_back(j);window+=j;
        if(recent.size()>std::size_t(std::max(1.,rate/2000.))){window-=recent[recent.size()-1-std::size_t(std::max(1.,rate/2000.))];}
        out.peak=std::max(out.peak,window/(h*std::max(1.,std::floor(rate/2000.))));
        if(j>0.)out.contact=(i+1)*h;
        passed=f.ledger.received;
    }
    out.impulse=passed.length();
    out.energy=f.ledger.received_j;
    out.lost=work-s.body.kinetic_energy();
    out.parted=loose(f);
    // Nothing else acts on the sled, and the ledger names all that acts on the rest.
    const Vec sled=s.body.velocity*s.body.mass-before;
    out.momentum_error=std::max((sled+passed).length(),(f.momentum()-passed-f.ledger.external).length())/std::max(1.,passed.length());
    const auto& l=f.ledger;
    const double kept=f.kinetic()+f.elastic()+f.potential()+l.plastic_j+l.released_j+l.damped_j+l.ground_j+l.air_j;
    out.energy_error=std::max(std::abs(kept-l.received_j),std::abs(out.lost-l.received_j-l.crushed_j))/std::max(1.,out.lost);
    return out;
}
void print(const std::string& name,double speed,const Outcome& o){
    std::cout<<std::left<<std::setw(34)<<name<<std::right<<std::fixed<<std::setprecision(1)<<std::setw(7)<<speed<<" m/s"
             <<std::setw(9)<<o.impulse<<" N s"<<std::setw(8)<<o.peak*.001<<" kN"<<std::setw(8)<<o.energy*.001<<" kJ kept"
             <<std::setw(8)<<o.lost*.001<<" kJ lost"<<std::setw(8)<<o.contact*1000.<<" ms"<<(o.parted?"  parted":"  held")
             <<std::setprecision(5)<<"  errors "<<o.momentum_error<<' '<<o.energy_error<<'\n';
}

// Load raised slowly at one point until something parts, N.
double strength(Fitting f,int piece,Vec at,Vec way,double most){
    f.stand(field,0.);
    const double h=1./2160.,seconds=3.;
    for(int i=0;i<int(seconds*2160.);++i){
        const double load=most*i/(seconds*2160.);
        f.push(piece,at,way*(load*h));
        f.advance(h);
        if(std::any_of(f.joints.begin(),f.joints.end(),[](const Joint& j){return j.parted && j.spent>0.;}))return load;
    }
    return most;
}

void standards(){
    // Distance signs, AC 150/5345-44L: 6.21 kPa held, parted by 8.96 kPa.
    const double area=4.09*1.05;
    const double panel=strength(Fitting::board(),0,{0.,.94,0.},{0.,0.,1.},60.e3)/area;
    std::cout<<"sign parts at "<<panel*.001<<" kPa\n";
    check(panel>6.21e3 && panel<8.96e3,"a sign that parts at "+std::to_string(panel)+" Pa");
    // Conduit couplings, AC 150/5345-46F: 203 N m held, parted by 678 N m.
    auto low=Fitting::rack(1,.68,{0.,0.,0.});
    for(auto& j:low.joints)if(j.axis==0)j.parted=true;
    const Vec bar=low.pieces[1].rest;
    const double coupling=strength(low,1,bar,{0.,0.,1.},4.e3)*(bar.y-.06);
    std::cout<<"coupling parts at "<<coupling<<" N m\n";
    check(coupling>203. && coupling<678.,"a coupling that parts at "+std::to_string(coupling)+" N m");
    // The same for an edge light, pushed at its head.
    const auto light=Fitting::edge();
    const double high=light.pieces[0].rest.y;
    const double stem=strength(light,0,light.pieces[0].rest,{1.,0.,0.},8.e3)*(high-light.joints[0].at.y);
    std::cout<<"edge light parts at "<<stem<<" N m\n";
    check(stem>203. && stem<678.,"an edge light that parts at "+std::to_string(stem)+" N m");
    check(light.joints[0].at.y<=.038 && light.height()<.356,"an edge light too high or with its coupling too high");
    const auto unit=Fitting::slope();
    check(unit.mass()<45. && unit.height()<1.,"a glide path unit too heavy or too high");
    // Taller wind cone, AC 150/5345-27F: 890 N at 4.9 m held.
    const double pole=strength(Fitting::cone(),1,{0.,4.85,0.},{1.,0.,0.},4.e3);
    std::cout<<"wind cone parts at "<<pole<<" N at 4.9 m\n";
    check(pole>890.,"a wind cone that parts at "+std::to_string(pole)+" N");
    // 161 km/h without ice, AC 150/5345-45C, 3.3.1, on every kind of rack.
    const double pressure=.5*1.225*std::pow(161./3.6,2);
    for(const double height:{.68,1.,1.5,2.6,4.,5.5,8.,12.}){
        auto f=Fitting::rack(1,height,{0.,0.,0.});
        f.stand(field,0.);
        double use=0.;
        for(int i=0;i<2160;++i){
            const double share=std::min(1.,i/1080.);
            for(std::size_t k=0;k<f.pieces.size();++k){
                const auto& p=f.pieces[k];
                // Flat faces at 1.3, round poles at 1.2, a lattice by its members.
                const bool mast=p.half.y>p.half.x;
                const double face=mast?1.2*2.*p.half.y*(p.half.x>.2?.28:2.*p.half.x):1.3*(4.*p.half.x*.063+.05);
                f.push(int(k),p.rest,{0.,0.,pressure*face*share/2160.});
            }
            f.advance(1./2160.);
            for(const auto& j:f.joints)use=std::max(use,j.parted?9.:j.use());
        }
        std::cout<<"rack "<<height<<" m: "<<f.mass()<<" kg, wind uses "<<use<<" of its strength\n";
        check(use<1.,"wind breaks a rack of "+std::to_string(height)+" m");
    }
}

void blows(){
    // AC 150/5345-45C, 3.9 and 4.2.5: 140 km/h at 4 m or 1 m below the top,
    // whichever is higher, no more than 45 kN and 55 kJ.
    for(const double height:{2.5,4.,5.5,8.,12.}){
        const double at=std::max(4.,height-1.);
        if(at>height-.2)continue;
        const auto o=blow(Fitting::rack(1,height,{0.,0.,0.}),Sled(140./3.6,at));
        print("rack "+std::to_string(height).substr(0,4)+" m at "+std::to_string(at).substr(0,4)+" m",140./3.6,o);
        check(o.parted,"a mast stops the sled");
        check(o.peak<45.e3 && o.energy<55.e3,"a mast of "+std::to_string(height)+" m is not frangible");
    }
    // AC 150/5220-23A, 3.2.3.1: 50 km/h on the ground, 58 kN and 55 kJ.
    const auto ground=[&](const std::string& name,const Fitting& f,double at){
        const auto o=blow(f,Sled(50./3.6,at));
        print(name,50./3.6,o);
        check(o.parted,name+" stops the sled");
        check(o.peak<58.e3 && o.energy<55.e3,name+" is not frangible");
    };
    ground("sign",Fitting::board(),.94);
    ground("low rack",Fitting::rack(1,.68,{0.,0.,0.}),.52);
    ground("crossbar",Fitting::rack(8,.68,{0.,0.,0.}),.52);
    ground("wind cone",Fitting::cone(),1.);
    ground("edge light",Fitting::edge(),.22);
    ground("glide path unit",Fitting::slope(),.66);
}

void conditions(){
    // Speed, mass and height one at a time. Nothing but the blow changes.
    const auto cone=Fitting::cone();
    double broke=0.;
    for(const double speed:{.5,1.,2.,4.,8.,16.,32.,64.}){
        const auto o=blow(cone,Sled(speed,2.,60.));
        print("wind cone, 60 kg at 2 m",speed,o);
        check(o.momentum_error<1.e-6 && o.energy_error<.02,"balance at "+std::to_string(speed)+" m/s");
        if(o.parted && !broke)broke=speed;
        check(!broke || o.parted,"a faster blow does less");
    }
    check(broke>1. && broke<=16.,"threshold of 60 kg at "+std::to_string(broke)+" m/s");
    double heavy=0.;
    for(const double mass:{5.,20.,80.,320.,1280.}){
        const auto o=blow(cone,Sled(4.,2.,mass));
        print("wind cone, "+std::to_string(int(mass))+" kg at 2 m",4.,o);
        check(o.momentum_error<1.e-6 && o.energy_error<.02,"balance at "+std::to_string(mass)+" kg");
        if(o.parted && heavy==0.)heavy=mass;
        check(heavy==0. || o.parted,"a heavier blow does less");
    }
    check(heavy>5.,"5 kg at walking speed breaks a pole");
    // The lower the blow, the shorter its lever at the neck.
    double last=1.e9;
    for(const double at:{.3,.8,1.6,2.6}){
        const double load=strength(cone,0,{0.,at,0.},{1.,0.,0.},60.e3);
        std::cout<<"wind cone holds "<<load<<" N at "<<at<<" m\n";
        check(load<last,"a longer lever needs more force");
        last=load;
    }
    for(const double at:{.3,1.,2.,4.,5.2}){
        const auto o=blow(cone,Sled(30.,at));
        print("wind cone at "+std::to_string(at).substr(0,3)+" m",30.,o);
        check(o.momentum_error<1.e-6 && o.energy_error<.02,"balance at "+std::to_string(at)+" m");
    }
    // The same pole in steel, as sets for the apron have it, bends and takes
    // far more work before it parts, if it parts at all.
    const auto steel=blow(Fitting::cone(mild_steel),Sled(10.,2.,300.)),light=blow(cone,Sled(10.,2.,300.));
    print("steel pole",10.,steel);print("glass fibre pole",10.,light);
    check(light.parted && steel.lost>2.*light.lost,"the material of the pole makes no difference");
    // Controls: a miss, a graze, mirrored and oblique blows.
    const auto miss=blow(Fitting::board(),Sled(40.,2.));
    check(miss.impulse==0. && miss.lost==0. && !miss.parted,"a blow without contact");
    const auto left=blow(Fitting::board(),Sled(20.,.94,3000.,{0.,0.,1.},-1.4)),right=blow(Fitting::board(),Sled(20.,.94,3000.,{0.,0.,1.},1.4));
    print("sign, left end",20.,left);print("sign, right end",20.,right);
    check(std::abs(left.impulse-right.impulse)<.02*left.impulse,"left and right differ");
    const auto slant=blow(Fitting::board(),Sled(20.,.94,3000.,{1.,0.,1.}));
    print("sign, 45 degrees",20.,slant);
    check(slant.parted && slant.momentum_error<1.e-6 && slant.energy_error<.03,"oblique blow");
    const auto end=blow(Fitting::board(),Sled(20.,.94,3000.,{0.,0.,1.},2.5));
    print("sign, clipped at its end",20.,end);
    check(end.impulse>0. && end.impulse<left.impulse,"a clipped corner takes as much as a full blow");
}

void rates(){
    for(const auto& [name,f,at]:{std::tuple{"sign",Fitting::board(),.94},std::tuple{"low rack",Fitting::rack(1,.68,{0.,0.,0.}),.52},
                                 std::tuple{"mast 8 m",Fitting::rack(1,8.,{0.,0.,0.}),7.},std::tuple{"wind cone",Fitting::cone(),2.}}){
        const auto fine=blow(f,Sled(30.,at),.4,17280.);
        for(const double rate:{1080.,2160.,4320.,8640.}){
            const auto o=blow(f,Sled(30.,at),.4,rate);
            print(std::string(name)+" at "+std::to_string(int(rate))+" Hz",30.,o);
            check(o.momentum_error<1.e-6 && o.energy_error<.03,std::string(name)+" balance at "+std::to_string(rate));
            if(rate>=2160.)check(std::abs(o.impulse-fine.impulse)<.1*fine.impulse && o.parted==fine.parted,
                                 std::string(name)+" depends on the step at "+std::to_string(rate));
        }
        print(std::string(name)+" at 17280 Hz",30.,fine);
    }
}

// A whole aircraft, its structure and the world's own clock.
struct Pass {
    Vec change{},received{},first{}; // first: within 80 ms of the first touch
    double opened=0.,share=0.,mass=0.;
    int events=0;
    std::vector<Vec> track; // velocity after each step
    int spell=-1;           // 0.08 s after the first touch
    bool parted=false,down=false;
};
Pass pass(Terrain& ground,const std::string& root,int hz,Fitting::Kind kind,double speed,double lateral,double height,bool present=true,int divisions=1){
    Mission m;m.aircraft="F-20";m.weather=Weather::clear;m.physics_hz=hz;
    World w(root,ground,m);
    w.slots.clear();
    int site=-1;
    for(int i=0;i<w.fittings.size() && site<0;++i){
        const auto& s=w.fittings.site(i);
        if(s.kind==kind && s.half<2 && (kind!=Fitting::Kind::rack || (s.height>4. && s.height<7.)))site=i;
    }
    check(site>=0,"no such fitting on the chart");
    const auto& s=w.fittings.site(site);
    const auto& r=runways()[s.strip];
    // Towards it along the strip.
    if(!present)w.fittings.active[site].disturbed=true; // nothing stands there
    const Geo start=r.point(s.along-.12*speed-9.,s.across+lateral,s.foot+s.height+height);
    Start f;
    f.aircraft=m.aircraft;f.heading_deg=r.heading_deg;f.tas_mps=speed;
    f.latitude_deg=start.lat;f.longitude_deg=start.lon;f.altitude_m=start.alt;
    f.pitch_deg=4.;f.ground_m=ground.surface(start.lat,start.lon);f.fuel=.5;
    Avionics fit;fit.set_loadout(m,airframe(f.aircraft));f.mounts_kg=fit.suspended();
    f.store_kg=fit.weight()[0]+fit.weight()[1];
    w.slots.push_back(std::make_unique<AircraftSlot>(0,0,Control::pilot,root,f,m));
    w.divisions=divisions;
    const Vec before=w.at(0).velocity();
    Pass out;
    for(int i=0,touched=-1;i<int(.45*hz);++i){
        w.advance(1);
        Vec sum{};
        for(const auto& [id,item]:w.fittings.active)sum+=item.ledger.received;
        if(touched<0 && sum.squared()>0.)touched=i;
        if(touched>=0 && i-touched<=int(.08*hz+.5)){out.first=sum;out.spell=i;}
        out.track.push_back(w.at(0).velocity());
    }
    out.change=w.at(0).velocity()-before;
    out.mass=w.at(0).flight.mass_kg;
    for(const auto& [id,item]:w.fittings.active)if(item.disturbed){
        out.received+=item.ledger.received;
        out.parted|=loose(item);
    }
    for(const auto& e:w.history)if(e.name=="fitting"){++out.events;out.share+=e.deposited;}
    for(int i=0;i<part_count;++i)out.opened+=w.at(0).structure.part(i).opened_m2;
    // The pieces alone from here on. The wreck of the aircraft has its own tests.
    for(int i=0;i<30*hz;++i)w.fittings.advance(1./hz,{[&](Geo p){return Floor::sample(ground,p);},{}});
    out.down=true;
    for(const auto& [id,item]:w.fittings.active)if(item.disturbed)for(const auto& p:item.pieces)
        out.down&=item.resting && (p.tied || p.sunk || std::abs(p.body.pos.alt-ground.surface(p.body.pos.lat,p.body.pos.lon))<1.6);
    return out;
}
// One aircraft goes through a row of lights and another flies four kilometres
// away. Only the first may take shorter steps, and only while it has to.
void clocks(const std::string& data){
    Terrain ground(data+"/terrain/strait.acd");
    const std::string root=data+"/fdm";
    const int hz=120;
    const double speed=75.;
    struct Trace {std::vector<int> own,other;std::vector<FlightState> path;std::vector<double> gap;};
    const auto fly=[&](bool present){
        Mission m;m.aircraft="F-20";m.weather=Weather::clear;m.physics_hz=hz;
        World w(root,ground,m);
        w.slots.clear();
        // The tallest row, as the world as a whole has a shorter step for
        // whoever flies within half a length of the ground.
        int site=-1;
        for(int i=0;i<w.fittings.size();++i)
            if(w.fittings.site(i).kind==Fitting::Kind::rack && (site<0 || w.fittings.site(i).height>w.fittings.site(site).height))site=i;
        const auto& s=w.fittings.site(site);
        if(present)std::cout<<"a row of "<<s.height<<" m\n";
        const auto& r=runways()[s.strip];
        const auto place=[&](double across,double up){
            const Geo at=r.point(s.along-.12*speed-9.,s.across+across,s.foot+s.height+up);
            Start f;
            f.aircraft=m.aircraft;f.heading_deg=r.heading_deg;f.tas_mps=speed;
            f.latitude_deg=at.lat;f.longitude_deg=at.lon;f.altitude_m=at.alt;
            f.pitch_deg=4.;f.ground_m=ground.surface(at.lat,at.lon);f.fuel=.5;
            Avionics fit;fit.set_loadout(m,airframe(f.aircraft));f.mounts_kg=fit.suspended();
            f.store_kg=fit.weight()[0]+fit.weight()[1];
            const int id=int(w.slots.size());
            w.slots.push_back(std::make_unique<AircraftSlot>(id,0,Control::pilot,root,f,m));
        };
        place(1.2,-.2);place(4000.,600.);
        if(!present)for(int i=0;i<w.fittings.size();++i)w.fittings.active[i].disturbed=true;
        const Geo foot=r.point(s.along,s.across,s.foot);
        Trace out;
        for(int i=0;i<3*hz;++i){
            w.advance(1);
            out.own.push_back(w.at(0).divided);out.other.push_back(w.at(1).divided);
            out.path.push_back(w.at(1).flight);
            out.gap.push_back(Vec::between(foot,w.at(0).geo()).length());
        }
        return out;
    };
    const auto hit=fly(true),clean=fly(false);
    int fine=0,last=-1;
    for(int i=0;i<3*hz;++i)if(hit.own[i]>1){++fine;last=i;}
    std::cout<<"shorter steps in "<<fine<<" of "<<3*hz<<", the last "<<(last+1)/double(hz)<<" s from the start and "
             <<(last<0?0.:hit.gap[last])<<" m from the row, up to "<<*std::max_element(hit.own.begin(),hit.own.end())<<" parts\n";
    check(fine>0 && last<int(1.5*hz),"the aircraft does not return to the common step");
    check(std::all_of(hit.other.begin(),hit.other.end(),[](int n){return n==0;}),"an aircraft far away takes shorter steps");
    check(std::all_of(clean.own.begin(),clean.own.end(),[](int n){return n==0;}),"shorter steps where nothing stands");
    int off=-1;
    for(int i=0;i<3*hz && off<0;++i){
        const auto &a=hit.path[i],&b=clean.path[i];
        const auto same=[](double x,double y){return std::bit_cast<std::uint64_t>(x)==std::bit_cast<std::uint64_t>(y);};
        if(!same(a.latitude_deg,b.latitude_deg) || !same(a.longitude_deg,b.longitude_deg) || !same(a.altitude_m,b.altitude_m) ||
           !same(a.north_mps,b.north_mps) || !same(a.east_mps,b.east_mps) || !same(a.climb_mps,b.climb_mps) ||
           !same(a.p_rad_s,b.p_rad_s) || !same(a.q_rad_s,b.q_rad_s) || !same(a.r_rad_s,b.r_rad_s))off=i;
    }
    check(off<0,"the blow changes the flight of an aircraft far away at step "+std::to_string(off));
}
void world(const std::string& data){
    Terrain ground(data+"/terrain/strait.acd");
    const std::string root=data+"/fdm";
    for(const auto& [name,kind,lateral,height]:{std::tuple{"sign",Fitting::Kind::board,1.2,.5},
            std::tuple{"rack",Fitting::Kind::rack,1.2,-.2},std::tuple{"wind cone",Fitting::Kind::cone,2.4,-3.4},
            std::tuple{"glide path unit",Fitting::Kind::slope,1.2,.42}}){
        std::vector<Pass> all;
        for(const auto& [hz,parts]:{std::pair{60,1},{120,1},{240,1},{480,1},{120,4}}){
            const auto hit=pass(ground,root,hz,kind,75.,lateral,height,true,parts),clean=pass(ground,root,hz,kind,75.,lateral,height,false,parts);
            const Vec lost=hit.change-clean.change;
            std::cout<<name<<" at "<<hz<<" Hz in "<<parts<<" parts: first "<<hit.first.length()<<" of "<<hit.received.length()<<" N s, aircraft "<<lost.length()<<" m/s, work "<<hit.share
                     <<" J, opened "<<hit.opened<<" m2, events "<<hit.events<<(hit.parted?", parted":", held")<<(hit.down?", down":", up")<<'\n';
            // Compared as the blow ends. In the half second after it the lift
            // takes back a fifth of what a blow from below gave upwards, and
            // an aircraft this low comes down on the strip.
            const double push=hit.first.length(),felt=hit.spell<0?0.:(hit.track[std::size_t(hit.spell)]-clean.track[std::size_t(hit.spell)]).length()*hit.mass;
            check(std::abs(push-felt)<.1*push+60.,std::string(name)+": the aircraft lost "+std::to_string(felt)+" N s");
            check(hit.events>0 && hit.parted,std::string(name)+" was not struck");
            check(clean.received.length()==0. && clean.events==0,std::string(name)+" struck where nothing stands");
            check(hit.down,std::string(name)+" does not come to rest");
            all.push_back(hit);
        }
        // The blow itself. Afterwards loose lengths meet the airframe again, at
        // moments that a shorter step shifts, and the sum scatters with them:
        // 1.3 to 2.0 kN s for this rack. The balance above holds for all of it.
        for(const auto& p:all)check(std::abs(p.first.length()-all.back().first.length())<.15*all.back().first.length(),
                                    std::string(name)+" depends on the flight rate");
    }
}
}

int main(int count,char** args){
    try{
        std::cout<<std::unitbuf;
        const std::string data=count>1?args[1]:"data";
        standards();
        blows();
        conditions();
        rates();
        clocks(data);
        world(data);
        std::cout<<(bad?"frangible supports failed\n":"frangible supports passed\n");
        return bad?1:0;
    }catch(const std::exception& error){std::cerr<<error.what()<<'\n';return 1;}
}
