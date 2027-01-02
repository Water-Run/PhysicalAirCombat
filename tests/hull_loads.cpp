// SPDX-License-Identifier: GPL-3.0-or-later
// Shear, bending and torsion along the fuselage against loads whose answer is
// known, and the recorded forces against the momentum the aircraft gained.
#include <aircombat/flight.hpp>
#include <algorithm>
#include <array>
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

// The air bends one end of the body hard enough to break it in several places.
// Each break changes the load on the next, and all go within hundredths of a
// second. A step of flight is no shorter than that, so the sections must not
// wait for one another step by step: the same ones part at any rate. The load
// stays on the bays that are left.
std::array<double,Structure::hull_cuts> parting(const char* id,int part,double g,int hz){
    set_physics_hz(hz);
    const auto& type=airframe(id);
    Structure body(type);
    FlightState f;
    f.mass_kg=type.dry_mass;
    constexpr int bays=MaterialGrid::length;
    std::array<double,Structure::hull_cuts> when;
    when.fill(-1.);
    for(int k=1;k<=hz/10;++k){
        Structure::AirLoads flow{};
        const auto& p=body.part(part);
        if(!p.detached)for(int i=0;i<bays;++i){
            const Vec push{0.,body.hull_left((part==Tail?2*bays:0)+i)/bays*g*9.81*type.dry_mass,0.};
            flow.force[part]+=push;
            flow.moment[part]+=Vec{0.,0.,p.half.z*((2.*i+1.)/bays-1.)}.cross(push);
        }
        body.update(f,{},{},&flow);
        for(size_t i=0;i<when.size();++i)if(when[i]<0. && body.hull_tears()[i]>=1.)when[i]=double(k)/hz;
    }
    return when;
}
// Two sections can be so close to their strength at once that either may go
// first. The runs that end otherwise for that reason are named here. The list
// may only get shorter. In all others a load taken once in a step and a break
// noted at its end allow for two steps.
struct Open {std::string_view id;int part;double g;int hz;};
constexpr std::array undecided{
    Open{"F-15C",Nose,12.,540},Open{"B-52H",Tail,7.,540},
    Open{"C-130H",Tail,12.,120},Open{"C-130H",Tail,12.,240},Open{"C-130H",Tail,12.,360}};
void sequences(){
    int runs=0,open=0,several=0;
    std::string fresh;
    for(const char* id:{"B737-800","F-15C","Tu-154","B-52H","A320-214","C-130H","J-7G"})
        for(int part:{int(Nose),int(Tail)})for(double g:{4.,7.,12.}){
            const auto fine=parting(id,part,g,720);
            const auto count=std::ranges::count_if(fine,[](double t){return t>=0.;});
            several+=count>1;
            for(int hz:{120,240,360,480,540}){
                const auto when=parting(id,part,g,hz);
                int other=0;
                double apart=0.;
                for(size_t i=0;i<when.size();++i){
                    if((when[i]>=0.)!=(fine[i]>=0.))++other;
                    else if(fine[i]>=0.)apart=std::max(apart,std::abs(when[i]-fine[i]));
                }
                ++runs;
                if(!other && apart<=2./hz+1.e-9)continue;
                ++open;
                if(std::ranges::none_of(undecided,[&](const Open& o){return o.id==id && o.part==part && o.g==g && o.hz==hz;}))
                    fresh+=std::string(" ")+id+(part==Tail?" tail ":" nose ")+std::to_string(int(g))+" g "+std::to_string(hz)+" Hz;";
                std::cout<<id<<(part==Tail?" tail ":" nose ")<<g<<" g "<<hz<<" Hz: "<<other<<" of "<<count
                         <<" sections otherwise than at 720 Hz, the rest up to "<<1.e3*apart<<" ms apart\n";
            }
        }
    std::cout<<open<<" of "<<runs<<" runs break otherwise than at 720 Hz, "<<several<<" cases break in several places\n";
    check(several>=10,"too few cases break in several places");
    check(fresh.empty(),"the step rate decides where a hull breaks:"+fresh);
}

// The nose strikes something and breaks off, at its joint or within. What is
// left is free of that blow in the same step, and carries no load where there
// is no hull any more. With nothing else acting it is not loaded at all. With a
// steady push on the tail it is loaded as in the step after, when the nose has
// been gone from the start.
void remainder(const char* id,double at,double g,double tail,int hz){
    set_physics_hz(hz);
    const auto& type=airframe(id);
    Structure body(type);
    FlightState f;
    f.mass_kg=type.dry_mass;
    const double weight=9.81*type.dry_mass;
    const auto nose=body.part(Nose),back=body.part(Tail);
    const Vec struck=nose.center+Vec{0.,-nose.half.y,at*nose.half.z};
    const Vec pushed{0.,back.center.y,back.center.z+.8*back.half.z};
    const auto gone=[&](int cut){
        return body.hull_tears()[cut]>=1. && (body.part(Nose).detached || body.hull_left(cut)<=0.);
    };
    const auto largest=[&](int from,int to){
        double force=0.;
        for(int i=from;i<to;++i)force=std::max(force,body.hull_sections()[i].force.length());
        return force/weight;
    };
    int first=-1;
    for(int k=0;k<hz/10 && first<0;++k){
        body.reaction(Nose,struck,{0.,g*weight*fixed_dt,0.});
        if(tail>0.)body.reaction(Tail,pushed,{0.,tail*weight*fixed_dt,0.});
        body.update(f,{},{});
        for(int i=MaterialGrid::length-1;i>=0 && first<0;--i)if(gone(i))first=i;
    }
    const std::string name=std::string(id)+" at "+std::to_string(hz)+" Hz ";
    check(first>=0,name+"keeps its nose");
    const double lost=largest(0,first+1),left=largest(first+1,Structure::hull_cuts);
    // The swing may break another section in the next step. Compare two steps
    // of the same body.
    const auto torn=[&]{return std::ranges::count_if(body.hull_tears(),[](double t){return t>=1.;});};
    auto then=body.hull_sections();
    int later=0;
    for(;later<20;++later){
        then=body.hull_sections();
        const auto before=torn();
        if(tail>0. && !body.part(Tail).detached)body.reaction(Tail,pushed,{0.,tail*weight*fixed_dt,0.});
        body.update(f,{},{});
        if(torn()==before)break;
    }
    check(later<20,name+"does not stop breaking");
    double change=0.;
    for(int i=first+1;i<Structure::hull_cuts;++i)change=std::max(change,(body.hull_sections()[i].force-then[i].force).length()/weight);
    std::cout<<name<<"loses its nose ahead of "<<then[first].station<<(body.part(Nose).detached?" at the joint":" within")<<", tail pushed with "<<tail
             <<" g: load in what is gone "<<lost<<" g, in what is left "<<left<<" g, change to the next step "<<change<<" g, "<<later<<" steps of further breaks\n";
    check(lost<1.e-9,name+"loads a part of the hull that is gone");
    check(tail>0. || left<1.e-9,name+"still feels a blow on the nose it has lost");
    check(change<1.e-9,name+"is not loaded as the body that is left");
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
        sequences();
        for(const char* id:{"B737-800","F-15C"})for(int hz:{120,480,720})for(double at:{-.8,.9})for(double tail:{0.,.3})remainder(id,at,9.,tail,hz);
        Terrain atlas("data/terrain/strait.acd");
        for(int hz:{360,540})for(const Case& k:{
            Case{"B737-800","runway",false,true,72.,3.05,4.,3.},Case{"B737-800","water",true,false,62.,3.8,10.,3.},
            Case{"B737-800","hard crash",false,true,72.,14.,4.,2.},Case{"F-15C","runway",false,true,76.,3.05,4.,3.},
            Case{"F-15C","belly",false,false,76.,3.,4.,3.}})momentum(atlas,k,hz);
    }catch(const std::exception& e){std::cerr<<"FAILED "<<e.what()<<'\n';return 1;}
}
