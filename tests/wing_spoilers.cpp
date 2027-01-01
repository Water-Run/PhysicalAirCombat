// SPDX-License-Identifier: GPL-3.0-or-later
// Panels on the upper surface of the wing.
//   wing_spoilers ROOT table   losses, drag and steady roll rate of every type
//   wing_spoilers ROOT check   the cases CTest runs
#include <aircombat/dynamics.hpp>
#include <aircombat/flight.hpp>
#include <aircombat/high_lift.hpp>
#include <aircombat/spoilers.hpp>
#include <aircombat/structure.hpp>
#include <cstdio>
#include <memory>
#include <span>
#include <string>
using namespace aircombat;
namespace {
void require(bool good,const std::string& what){
    if(!good)throw std::runtime_error(what);
}
struct Forces {double lift=0.,drag=0.,roll=0.,pitch=0.,yaw=0.;};
// The wing in a steady stream. Coefficients of the aircraft's own area, span
// and mean chord, moments about the quarter point of the mean chord.
struct Tunnel {
    const Airframe& spec;
    std::unique_ptr<Structure> body;
    FlightState f;
    SystemsState sys;
    Actuators last;
    explicit Tunnel(const char* id,double alpha=4.,double qbar=4900.):spec(airframe(id)),body(std::make_unique<Structure>(spec)){
        f.qbar_pa=qbar;f.tas_mps=std::sqrt(2.*qbar/1.225);f.cas_mps=f.tas_mps;f.alpha_deg=alpha;f.mach=f.tas_mps/340.;
        f.mass_kg=spec.dry_mass+.5*spec.fuel_capacity_kg;
        sys.powered=true;sys.hydraulic={1.,1.};
    }
    Forces hold(double roll,double lever,double flaps=0.,double sweep=0.,double seconds=12.){
        Forces sum;int n=0;
        const int steps=int(seconds*physics_hz);
        for(int i=0;i<steps;++i){
            Actuators a;a.roll=roll;a.speed_brake=lever;a.flaps=flaps;a.gear=0.;
            body->aerodynamics(f,sys,{},a,{},sweep);
            last=a;
            if(i>=steps-20){
                // The force balance of data/fdm: table lift with the share and
                // the increment of the strips, then the drag due to lift.
                const double cl=spec.plan.lift(f.alpha_deg)*a.aero.lift+a.aero.lift_delta;
                sum.lift+=cl;
                sum.drag+=a.aero.drag+spec.plan.induced*cl*cl*a.aero.induced_scale;
                sum.roll+=a.aero.roll_delta+a.aero.roll_bias*spec.plan.lift(f.alpha_deg);
                sum.pitch+=a.aero.pitch_bias;sum.yaw+=a.aero.yaw_bias;++n;
            }
        }
        for(double* v:{&sum.lift,&sum.drag,&sum.roll,&sum.pitch,&sum.yaw})*v/=n;
        return sum;
    }
    double angle(int side,int i)const{return body->wing_state(side).spoiler[i].angle;}
};
Forces operator-(const Forces& a,const Forces& b){return {a.lift-b.lift,a.drag-b.drag,a.roll-b.roll,a.pitch-b.pitch,a.yaw-b.yaw};}

// Lift and roll that raised panels of the right wing add to an undamaged wing.
struct Change {double lift=0.,roll=0.;};
Change added(const Structure& body,std::span<const double> up,double flaps,double alpha){
    const auto& a=body.spec();
    const auto& wing=body.high_lift();
    std::array<HighLiftWing::Setting,lift_strips> set;
    set.fill({wing.data().flap.angle*flaps,flaps*wing.nose_stop(),0.,0.});
    const std::array<double,SpoilerSet::most> none{};
    const auto own=body.spoilers().losses(up),other=body.spoilers().losses(none);
    const auto base=wing.camber(set);
    const double fraction=ElasticAirframe::wing_fraction(a);
    double total=0.;
    for(int k=0;k<lift_strips;++k){
        const double x0=strip_edge(a.plan,k),x1=strip_edge(a.plan,k+1);
        total+=(x1-x0)*a.plan.at(.5*(x0+x1)).chord();
    }
    const auto box=tail_box(a,1);
    const auto tail=box?horizontal(a,1,*box):Horizontal{};
    const double follow=box && tail.center.z>0.?tail.area*tail.slope()/a.area_m2:0.;
    Change out;
    for(const double side:{-1.,1.}){
        const auto bent=side>0.?wing.camber(set,&own,&other):wing.camber(set,&other,&own);
        for(int k=0;k<lift_strips;++k){
            const double x0=strip_edge(a.plan,k),x1=strip_edge(a.plan,k+1),mid=.5*(x0+x1);
            const double weight=.5*fraction*(x1-x0)*a.plan.at(mid).chord()/total;
            const double section=wing.lift(bent[k],alpha,a.critical_aoa_deg)-wing.lift(base[k],alpha,a.critical_aoa_deg);
            const double change=weight*section;
            out.lift+=change;
            out.roll-=side*change*mid/a.span_m;
            out.lift-=follow*wing.tail_wash(k)*section; // at the tail
        }
    }
    return out;
}
// NASA CR-114494, the 747-100 on 511 m2 and 59.64 m. Lift and roll are brought
// to these sizes. The lines with flaps up and the flap loss are fitted. Panels
// 6 and 7 were only measured together and have no roll.
void jumbo(bool strict){
    const Structure body(airframe("B747-400"));
    const auto& a=body.spec();
    const double area=a.area_m2/511.,lever=area*a.span_m/59.64;
    struct Case {const char* name;int from,to;double flaps,alpha,lift,roll;};
    for(const Case& c:{Case{"2-4",2,4,0.,0.,-.041,.0115},Case{"2-4",2,4,0.,5.,-.047,.0113},Case{"2-4",2,4,0.,10.,-.054,.0122},
                       Case{"2-4",2,4,1.,0.,-.105,.024},Case{"2-4",2,4,1.,5.,-.129,.029},Case{"2-4",2,4,1.,10.,-.153,.033},
                       Case{"1",5,5,0.,5.,-.018,.0046},Case{"6",0,0,0.,5.,-.030,0.},
                       Case{"5",1,1,0.,5.,-.036,.0046},Case{"5",1,1,1.,5.,-.102,.0071},
                       // Hydraulic system 2 off leaves panel 4, system 3 off panels 2 and 3.
                       Case{"4",2,2,0.,5.,-.047*.40,.0113*.32},Case{"2-3",3,4,0.,5.,-.047*.60,.0113*.68}}){
        std::array<double,SpoilerSet::most> up{};
        for(int i=c.from;i<=c.to;++i)up[i]=45.*radians;
        const auto got=added(body,up,c.flaps,c.alpha);
        std::printf("  747 panels %-3s at 45 deg, flaps %2.0f alpha %2.0f: lift %.4f measured %.4f, roll %.4f measured %.4f\n",
                    c.name,30.*c.flaps,c.alpha,got.lift*area,c.lift,got.roll*lever,c.roll);
        // Panel 5 loses half the measured lift, see docs/physical-world.md.
        const double band=c.from==1 && c.to==1?.55:.4;
        if(strict)require(std::abs(got.lift*area/c.lift-1.)<band && (c.roll==0. || std::abs(got.roll*lever/c.roll-1.)<.4),
                          std::string("lift or roll of the 747 panels ")+c.name);
    }
    // Panels 2 to 4 blow back as the speed rises, page 9.3-5. The first point
    // sets the size of the drive.
    for(const auto& [qbar,angle]:{std::pair{13700.,45.},{16000.,40.},{21800.,30.},{25500.,25.},{30400.,20.},{38800.,15.},{45400.,12.}}){
        Tunnel t("B747-400",2.,qbar);
        t.hold(.95,0.,0.,0.,4.);
        const double got=t.angle(1,3)/radians;
        std::printf("  747 panel 3 at %.1f kPa: %.1f deg, published %.0f\n",qbar*.001,got,angle);
        if(strict)require(std::abs(got-angle)<.15*angle+1.,"blow-back of the 747 panels");
    }
}
void fleet(bool strict){
    for(const auto id:airframe_ids()){
        const auto& set=spoilers(id);
        if(!set.count)continue;
        const std::string name(id);
        bool shared=false;
        for(int i=0;i<set.count;++i)shared|=set.panel[i].roll>0. && set.panel[i].brake>0.;
        for(const double flaps:{0.,1.}){
            Tunnel t(name.c_str(),4.);
            const auto clean=t.hold(0.,0.,flaps),half=t.hold(.5,0.,flaps)-clean,full=t.hold(1.,0.,flaps)-clean,
                       left=t.hold(-1.,0.,flaps)-clean,brake=t.hold(0.,1.,flaps)-clean,both=t.hold(1.,1.,flaps)-clean;
            const double kept=(both-brake).roll/full.roll;
            std::printf("%-11s flaps %.0f  roll half %.4f full %.4f dCL %.3f yaw %.4f | brake dCL %.3f dCD %.4f dCm %.3f | roll with brake %.4f\n",
                name.c_str(),flaps,half.roll,full.roll,full.lift,full.yaw,brake.lift,brake.drag,brake.pitch,(both-brake).roll);
            if(!strict){
                std::printf("            by panel, 30 deg");
                for(int i=0;i<set.count;++i){
                    std::array<double,SpoilerSet::most> up{};up[i]=30.*radians;
                    std::printf(" %.4f",added(*t.body,up,flaps,4.).roll);
                }
                std::printf("\n");
                continue;
            }
            require(std::abs(clean.roll)<1.e-6 && std::abs(brake.roll)<1.e-6 && std::abs(brake.yaw)<1.e-6,name+" panels are not symmetric");
            require(full.roll>half.roll && half.roll>0. && std::abs(full.roll+left.roll)<1.e-6,name+" rolls differently to each side");
            if(shared)require(kept>.7,name+" loses its roll with the brakes out");
            if(set.brakes())require(brake.lift<-.05 && brake.drag>brake.lift*.12,name+" brakes do nothing");
        }
        if(!strict)continue;
        // Each source of power moves its own panels. Without it the air
        // closes them again.
        for(int dead=0;dead<4;++dead){
            Tunnel t(name.c_str(),4.,3000.);
            t.f.wow=true;
            const double stick=set.roll_first?.0:1.;
            const auto cut=[&]{
                if(dead==SpoilerPanel::electric)t.sys.powered=false;
                else if(dead==SpoilerPanel::either)t.sys.hydraulic={0.,0.};
                else t.sys.hydraulic[dead]=0.;
            };
            t.hold(stick,1.,0.,0.,3.);
            std::array<double,SpoilerSet::most> before{};
            for(int i=0;i<set.count;++i)before[i]=t.angle(1,i);
            cut();
            t.hold(stick,1.,0.,0.,8.);
            for(int i=0;i<set.count;++i){
                const int feed=set.panel[i].feed;
                const bool lost=dead==feed || (dead==SpoilerPanel::either && feed<SpoilerPanel::either);
                const double goal=set.demand(i,stick,1.,true,0.);
                require(std::abs(before[i]-goal)<.02,name+" panel stopped short of its command");
                require(lost?t.angle(1,i)<.05:std::abs(t.angle(1,i)-goal)<.02,name+" panel follows the wrong supply");
            }
        }
        // The drive of a panel at rest carries the moment of the air.
        Tunnel t(name.c_str(),4.);
        t.hold(1.,0.,0.,0.,6.);
        for(int i=0;i<set.count;++i){
            const auto& hinge=t.body->wing_state(1).spoiler[i];
            if(hinge.angle>.01)require(std::abs(hinge.torque+hinge.moment)<.02*std::abs(hinge.moment),name+" panel is not in balance");
        }
        if(set.fade_to>0.){
            Tunnel back(name.c_str(),4.);
            back.hold(1.,0.,0.,1.,4.);
            for(int i=0;i<set.count;++i)require(back.angle(1,i)<.1*set.panel[i].most(),name+" panels work with the wing swept back");
        }
    }
}
}
int main(int argc,char** argv)try{
    if(argc<3)return 2;
    const bool strict=std::string(argv[2])=="check";
    jumbo(strict);
    fleet(strict);
    std::printf("wing panels OK\n");
    return 0;
}catch(const std::exception& e){
    std::fprintf(stderr,"wing_spoilers: %s\n",e.what());
    return 1;
}
