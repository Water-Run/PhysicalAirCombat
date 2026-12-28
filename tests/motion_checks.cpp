// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/motion.hpp>
#include <aircombat/bearing.hpp>
#include <cmath>
#include <iostream>
#include <stdexcept>

using namespace aircombat;
namespace {
void check(bool condition,const char* label){
    if(!condition)throw std::runtime_error(label);
}
double energy(const Motion& a) {
    const Vec t=a.omega;
    return .5*(a.mass*a.velocity.squared()+a.inertia.dot({t.x*t.x,t.y*t.y,t.z*t.z}));
}
Vec momentum(const Motion& a){
    return a.basis.world({a.inertia.x*a.omega.x,a.inertia.y*a.omega.y,a.inertia.z*a.omega.z});
}
void free_rotation(){
    Motion a;
    a.pos={26.,119.,1400.};a.mass=435.;
    a.omega={1.6,-1.15,.87};
    a.inertia={157.,283.,194.};
    const auto initial=momentum(a);
    const auto e=energy(a);
    for(int k=0;k<2400;++k)a.integrate(fixed_dt);
    check((momentum(a)-initial).length()<1.e-6,"torque-free drift of angular momentum");
    check(std::abs(energy(a)/e-1.)<.00004,"excessive rotational energy drift");
    const auto angles=a.attitude();
    const Frame basis(-angles.y/radians,angles.x/radians,-angles.z/radians);
    check((basis.right-a.basis.right).length()<1.e-9,"orientation round trip");
    for(double spin:{-.3,0.,.3}){
        a.omega={0.,0.,spin};a.basis=Frame(90.,-.5,0.);
        a.integrate(.2);
        check(std::abs(a.attitude().z-.2*spin)<1.e-6,"uncommanded rotation");
    }
    for(int hz:{120,480,720})for(double spin:{-18.,18.}){
        a.basis=Frame(0.,0.,0.);
        a.omega={0.,-spin,0.};
        a.mass_center={.415,-.27,1.733};
        const auto cg=a.basis.world(a.mass_center).added_to(a.pos);
        const auto start=momentum(a);
        for(int k=0;k<hz/2;++k)a.integrate(1./hz);
        const Frame expected(.5*spin/radians,0.,0.);
        check((a.basis.right-expected.right).length()<1.e-10 &&
              (momentum(a)-start).length()<1.e-6,"yaw spin changed across clocks");
        check(Vec::between(cg,a.basis.world(a.mass_center).added_to(a.pos)).length()<1.e-4,
              "off-axis spin displaced stationary mass centre");
    }
}

void bearing_balance(){
    const Vec torque{117.,-283.,149.};
    const std::array<Vec,5> seat{{{.2,-.3,.17},{.26,.4,-.13},{-.27,.4,-.16},
                                 {-.2,-.3,.17},{.2,-.3,.17}}};
    for(auto shift:{Vec{},Vec{16.8,-32.5,7.82}})for(int n:{3,4,5}){
        BearingCouple joint;
        for(int i=0;i<n;++i)joint.anchor(seat[i]+shift);
        joint.resolve(torque);
        Vec force{},moment{};
        for(int i=0;i<n;++i){
            const auto point=seat[i]+shift;
            const auto f=joint.reaction(point);
            force+=f;moment+=point.cross(f);
        }
        check(force.length()<1.e-9 && (moment-torque).length()<1.e-8,
              "bearing redistribution changed force or lost a moment");
    }
    BearingCouple hinge;
    hinge.anchor({0.,0.,1.});
    hinge.anchor({0.,0.,-1.});
    hinge.resolve({0.,0.,95.});
    check(hinge.reaction({0.,0.,1.}).squared()<1.e-10,"a pin line resisted free twist");
    hinge.resolve({0.,80.,0.});
    check(std::abs(hinge.reaction({0.,0.,1.}).x-40.)<1.e-9,"a pin line lost bending");
}

void split_interval(){
    Motion probe{{25.,119.,100.},Frame(0,0,0),{0.,8.,0.},{},{2.,2.,2.},7.};
    Motion target{{25.,119.,102.},Frame(0,0,0),{},{},{3.,3.,3.},12.};
    const auto slab=[](double lower,double upper,int id){
        SkinCell cell;
        const Shape shape{{0.,.5*(lower+upper),0.},{.15,.5*(upper-lower),.15},id};
        for(int i=0;i<8;++i)cell.point[i]=shape.corner(i);
        cell.fit(id);
        return cell;
    };
    const std::vector<SkinCell> actor{slab(-.1,.1,Nose)};
    for(double shift:{0.,.03125,.0925}){
        auto moving=probe;
        moving.pos.alt+=8.*shift;
        for(int pieces:{1,2,4,8}){
            std::vector<SkinCell> panels;
            for(int i=0;i<pieces;++i)panels.push_back(slab(-.1+.2*i/pieces,-.1+.2*(i+1)/pieces,Tail));
            auto hits=manifold(moving,actor,target,panels,.33);
            check(hits.size()==1,"subdivision duplicated a material contact");
            check(std::abs(hits.front().fraction*.33+shift-.225)<1.e-8,"sweep start drifted");
            check(std::abs(hits.front().duration_s-.05)<1.e-8,"seam changed pressure duration");
        }
    }
    const std::vector<SkinCell> separated{slab(-.3,-.2,Tail),slab(.2,.3,Tail)};
    const auto split=manifold(probe,actor,target,separated,.4);
    check(!split.empty() && std::abs(split.front().duration_s-.0375)<1.e-8,"interval bridged a material gap");
    auto adjacent=slab(-.05,.1,Tail);
    for(auto& p:adjacent.point)p.x+=.06;
    adjacent.fit(Tail);
    const auto paths=manifold(probe,actor,target,{slab(-.1,-.05,Tail),adjacent},.33);
    check(!paths.empty() && std::abs(paths.front().duration_s-.03125)<1.e-8,
          "nearby parallel paths were mistaken for a subdivision seam");
}

void swept(){
    Shape tip{{.5,0.,0.},{.2,.053,.13},WingL};
    Shape tail{{-.4,0.,0.},{.1,.31,.15},FinL};
    Motion a{{25.,119.,900.},Frame(0,0,0),{0,0,360.},{},{52.,73.,49.},230.};
    Motion b{Vec{.9,0,2.2}.added_to(a.pos),Frame(0,0,0),{0,0,-345.},{},{63.,80.,52.},245.};
    const auto hit=intersect(a,tip,b,tail,fixed_dt);
    check(hit && hit->fraction>.3 && hit->fraction<.4,"high speed contact tunnel");
    check(hit->id_a==WingL && hit->id_b==FinL,"wrong touching surfaces");
    auto missed=b;
    missed.pos.alt+=.37;
    check(!intersect(a,tip,missed,tail,fixed_dt),"wing gap false positive");
    const auto e=energy(a)+energy(b);
    const auto p=a.velocity*a.mass+b.velocity*b.mass;
    const auto impulse=exchange_impulse(a,b,*hit,.091,.217);
    check(impulse.z>0 && a.omega.length()>0 && b.omega.length()>0,"lever arm omitted");
    check((a.velocity*a.mass+b.velocity*b.mass-p).length()<1.e-7,"momentum not conserved");
    check(energy(a)+energy(b)<e,"collision supplied energy");
    check(exchange_impulse(a,b,*hit,.091,.217).squared()<1.e-8,"double contact");
}
void slide(){
    Motion body{{25.,119.,4.5},Frame(0,0,0),{39.,-13.,5.},{},{160.,390.,350.},460.};
    Floor floor{4.,{0,1,0},false};
    const auto energy_in=energy(body);
    const auto contact=strike_floor(body,floor,{-1.,-.5,.7},.54,.37,.001);
    check(contact.impulse.y>0 && contact.impulse.x<0 && body.omega.z<0,"ground contact signs");
    check(energy(body)<energy_in,"friction did work on the body");
    SurfaceWork work;
    work.sample(WingL,contact);
    check(work.normal_j>0. && work.sliding_j>0. && work.speed_work>0.,"lost normal/sliding split");
    check(std::abs(energy_in-energy(body)-work.normal_j-work.sliding_j)<1.e-6,
          "sound measurement changed the mechanical energy");
    check(work.part==WingL && (work.point-contact.point).squared()<1.e-12,"contact source moved");
    // The same taper seen from both ends must have the same area
    // and available compression stroke.
    SkinCell tip,other;
    for(int k=0;k<8;++k){
        const double chord=(k&1)?.7:1.92;
        const double height=(k&1)?.044:.186;
        tip.point[k]={(k&1)?1.:0.,(k&2)?height:-height,(k&4)?chord:0.};
        other.point[k^1]=tip.point[k];
    }
    tip.fit(WingL);other.fit(WingR);
    check(std::abs(tip.area-other.area)<1.e-10 && std::abs(tip.depth-other.depth)<1.e-10,
          "mirrored taper changed crush stroke");
    auto coupon=[&](double gap,double pressure){
        Motion sample{{25.,119.,4.+gap},Frame(0,0,0),{0.,-4.,0.},{},{100.,100.,100.},200.};
        const auto before=energy(sample);
        const auto result=strike_floor(sample,floor,{},.034,.22,.002,pressure);
        check(result.slide_j==0. && result.slide_mps==0.,"vertical compression generated abrasion");
        if(gap>0. && gap<.008)check(std::abs(result.fraction-gap/.008)<1.e-9,"lost in-step contact time");
        check(sample.velocity.y<=1.e-7 && energy(sample)<=before,"sheet rebound added energy");
        check(std::abs(before-energy(sample)-result.dissipated)<1.e-6,"indentation work ledger");
        return result.impulse.y;
    };
    const auto near=coupon(.004,1.e5);
    const auto full=coupon(.0,1.e5);
    check(coupon(.02,1.e5)==0. && near>0. && near<full &&
          full<coupon(-.044,1.e5) && full<coupon(.0,2.e5),"plastic contact order or compaction");
    auto fluid=body;
    fluid.velocity={13.,-3.,19.};fluid.omega={};
    fluid.pos.alt=3.8; floor.water=true;
    const auto load=strike_floor(fluid,floor,{},2.,.43,.001);
    check(load.wet && load.impulse.y>0 && fluid.velocity.z<19 && fluid.velocity.y<0,"water treated as ground");
    const double prior=energy(fluid);
    airflow(fluid,{1.,0,0},{1.,1.,1.},{},1.225,.2);
    check(energy(fluid)<prior,"airflow not dissipative");
}
}
int main(){
    try{free_rotation();bearing_balance();swept();split_interval();slide();}
    catch(const std::exception& e){std::cerr<<e.what()<<'\n';return 1;}
}
