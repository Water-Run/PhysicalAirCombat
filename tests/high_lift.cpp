// SPDX-License-Identifier: GPL-3.0-or-later
// Lift, drag, moment and balance of flaps and leading edge devices.
//   high_lift ROOT table   every type, with its trimmed approach
//   high_lift ROOT polar   the figures kept in data/high-lift-polar.json
//   high_lift ROOT check   the cases CTest runs
#include <aircombat/dynamics.hpp>
#include <aircombat/gear.hpp>
#include <aircombat/high_lift.hpp>
#include <aircombat/structure.hpp>
#include <aircombat/flight.hpp>
#include <cstdio>
#include <filesystem>
#include <fstream>
#include <iterator>
#include <string>
using namespace aircombat;
namespace {
constexpr double knot=.514444;
double stall_mps(const Airframe& a,const HighLiftWing& wing,double mass,double flaps){
    return std::sqrt(2.*mass*gravity/(1.225*a.area_m2*wing.peak(flaps)));
}
Start approach(const Airframe& a,double speed,double flaps,double fuel,double climb=0.){
    Start s;s.aircraft=std::string(a.id);s.altitude_m=300.;s.tas_mps=speed;s.climb_mps=climb;
    s.fuel=fuel;s.initial_flaps=flaps;s.gear_down=false;s.pitch_deg=6.;s.starting_power=.5;
    return s;
}
std::string polar(){
    std::string text="{\n";char line[200];
    const auto ids=airframe_ids();
    for(size_t i=0;i<ids.size();++i){
        const auto& a=airframe(ids[i]);
        const Structure body(a);
        const auto& wing=body.high_lift();
        std::snprintf(line,sizeof(line)," \"%s\": {\"clean\": %.3f, \"peak\": %.3f, \"gain\": %.3f}%s\n",std::string(ids[i]).c_str(),
            wing.peak(0.),wing.peak(1.),wing.total(8.,1.)-wing.total(8.,0.),i+1<ids.size()?",":"");
        text+=line;
    }
    return text+"}\n";
}
void require(bool good,const std::string& what){
    if(!good)throw std::runtime_error(what);
}
void sections(){
    // Closed forms of thin aerofoil theory for a hinge at 75 % chord.
    const HingedPlate plate(.25);
    require(std::abs(plate.turn-(std::numbers::pi/3.+std::sqrt(.75))/std::numbers::pi)<1.e-12,"flap effectiveness");
    require(std::abs(plate.couple+.5*std::sqrt(.75)*1.5)<1.e-12,"flap moment about the quarter chord");
    // The load on a plate hinged at its nose is the load on the aerofoil.
    const HingedPlate whole(.9);
    require(plate.hinge_turn>0. && plate.hinge_alpha>0. && plate.normal_turn>plate.normal_alpha && whole.normal_alpha>plate.normal_alpha,"load on the flap");
    // Each slot keeps the flow attached further, and past that angle the
    // flap still turns it a little more.
    for(double deg=5.;deg<=60.;deg+=5.)for(int slots=0;slots<=3;++slots){
        const double angle=deg*radians;
        require(flap_turning(angle,slots).angle>flap_turning(angle-.05,slots).angle,"turning grows with the deflection");
        if(slots)require(flap_turning(angle,slots).angle>=flap_turning(angle,slots-1).angle,"a slot never hurts");
    }
    require(std::abs(flap_turning(.5,0,1.).angle)>std::abs(flap_turning(.5,0).angle),"blowing keeps the flap attached");
}
// Profile drag of a full-span flap against the formula of Young, ARC R&M 2622:
// 1.7 (plain) or 0.9 (slotted) (cf/c)^1.38 sin^2.
void drag(){
    for(const char* id:{"F-15C","C-130H"}){
        const auto& a=airframe(id);
        const HighLiftWing wing(a);
        const double share=1.-a.plan.hinge;
        double area=0.,force=0.;
        const double angle=wing.data().flap.angle;
        for(int k=0;k<lift_strips;++k){
            const double y=strip_edge(a.plan,k),z=strip_edge(a.plan,k+1);
            area+=(z-y)*a.plan.at(.5*(y+z)).chord()*wing.flap_share(k);
            force+=wing.load(k,angle,0.).drag;
        }
        const double model=force/area,formula=(wing.data().flap.slots?.9:1.7)*std::pow(share,1.38)*std::pow(std::sin(angle),2);
        std::printf("  %s flap drag on the flapped area %.4f, formula %.4f\n",id,model,formula);
        require(std::abs(model/formula-1.)<.25,"flap drag far from measured flaps");
    }
}
// Every type: what each device does on its own.
void fleet(){
    int flapped=0;
    for(const auto id:airframe_ids()){
        const auto& a=airframe(id);
        const std::string name(id);
        const Structure body(a);
        const auto& wing=body.high_lift();
        // Without the lever the nose follows its own schedule.
        const auto crest=[&](double flaps,bool nose){
            double best=0.,alpha=0.;
            for(double x=0.;x<45.;x+=.25)
                if(const double c=wing.total(x,flaps,nose?-1.:wing.schedule(x,3000.,.2));c>best){best=c;alpha=x;}
            return std::pair(best,alpha);
        };
        // One station carries either a flap or an aileron.
        for(int k=0;k<400;++k){
            const double x=std::lerp(a.plan.ribs[0].span,a.plan.ribs[a.plan.count-1].span,(k+.5)/400.);
            const auto& set=body.ailerons();
            const int surface=set.at(x);
            if(a.elevons() || surface<0)continue;
            // Types with measured ailerons hold them against the lifting flap,
            // a few centimetres of reading allowed. The others meet at the seam.
            const auto& flap=wing.data().flap;
            const bool lifts=wing.flapped() && x>flap.inner && x<flap.outer && !(x>=flap.gap_inner-.03 && x<flap.gap_outer+.03);
            const auto* fit=ailerons(a.id);
            require(fit && fit->segment[surface].outer>0.?!lifts:!a.plan.flap_at(x),name+" flap and aileron overlap");
        }
        if(!wing.flapped()){require(std::abs(wing.total(8.,1.,0.)-wing.total(8.,0.,0.))<1.e-12,name+" has no flap");continue;}
        ++flapped;
        const auto still=crest(0.,false),flap=crest(1.,false),both=crest(1.,true);
        require(wing.total(6.,1.,0.)>wing.total(6.,0.,0.)+.02,name+" flap adds no lift");
        require(flap.first>still.first && both.first>=flap.first,name+" devices must raise the peak");
        // Each section stalls by the flow at its own nose, which the nose
        // device relieves. The flap loads it, but its downwash also takes
        // incidence away, so the peak of the whole wing may move either way.
        std::array<HighLiftWing::Setting,lift_strips> set;
        set.fill({wing.data().flap.angle,0.,0.,0.});
        const auto plain=wing.camber(set);
        set.fill({wing.data().flap.angle,wing.nose_stop(),0.,0.});
        const auto slatted=wing.camber(set);
        for(int k=0;k<lift_strips;++k){
            if(wing.nose_share(k)>.5)require(slatted[k].shift<plain[k].shift,name+" nose device must relieve its section");
        }
        double last=0.;
        for(double x=0.;x<=1.001;x+=.1){const double c=wing.total(6.,x,0.);require(c>=last,name+" lift must grow with the flap");last=c;}
    }
    std::printf("  %d types with flaps\n",flapped);
}
struct Air {double flap=0.,watts=0.,lift=0.,roll=0.,pitch=0.,drag=0.,work=0.,stored=0.;};
// One wing in a steady stream with the lever down.
Air blow(const char* id,double tas,double seconds,double supply=1.,double flaps=1.,int hz=240,double port=1.,double alpha=5.){
    set_physics_hz(hz);
    const auto& a=airframe(id);
    Structure body(a);
    FlightState f;f.static_air_c=15.;f.static_pressure_pa=101325.;f.tas_mps=f.cas_mps=tas;f.mach=tas/340.;
    f.qbar_pa=.5*1.225*tas*tas;f.alpha_deg=alpha;f.mass_kg=a.dry_mass;
    SystemsState sys;sys.hydraulic={supply,supply};
    Actuators c;Air out;
    if(port<1.)body.hit(WingL,{});
    for(int i=0;i<seconds*hz;++i){
        c={};c.flaps=flaps;
        body.aerodynamics(f,sys,{},c,{},0.);
        const auto& flap=body.wing_state(1).flap;
        out.watts=std::max(out.watts,flap.power);out.work+=flap.torque*flap.rate*fixed_dt;out.stored-=flap.moment*flap.rate*fixed_dt;
    }
    out.flap=body.wing_state(1).flap.angle/(a.plan.flap_angle*radians);
    out.lift=c.aero.lift_delta;out.roll=c.aero.roll_delta;out.pitch=c.aero.pitch_bias;out.drag=c.aero.drag;
    return out;
}
void table(){
    std::printf("%-14s %5s %5s %5s  %6s %6s %6s | %s\n","type","clean","alpha","full","alpha","Vs kt","VF kt","trimmed at 1.3 Vs, landing mass: clean then full flaps");
    for(const auto id:airframe_ids()){
        const auto& a=airframe(id);
        const Structure body(a);
        const auto& wing=body.high_lift();
        const auto at=[&](double flaps){double best=0.,alpha=0.;for(double x=0.;x<45.;x+=.25)if(const double c=wing.total(x,flaps);c>best){best=c;alpha=x;}return std::pair(best,alpha);};
        const auto [clean,a0]=at(0.);const auto [full,a1]=at(1.);
        const double fuel=.35,mass=a.dry_mass+fuel*a.fuel_capacity_kg;
        const double v=1.3*stall_mps(a,wing,mass,1.);
        std::printf("%-14s %5.2f %5.1f %5.2f %6.1f %6.1f %6.1f |",std::string(id).c_str(),clean,a0,full,a1,v/1.3/knot,wing.flap_limit_mps()/knot);
        for(const double flaps:{0.,1.}){
            const auto t=Dynamics::trim("data/fdm",approach(a,flaps>0.?v:1.35*stall_mps(a,wing,mass,0.),flaps,fuel,flaps>0.?-3.:0.),balanced_air);
            if(t)std::printf("  alpha %5.1f stick %6.3f power %4.2f",t->pitch_deg+(flaps>0.?std::asin(3./t->tas_mps)/radians:0.),t->elevator_bias,t->starting_power);
            else std::printf("  no balance                          ");
        }
        const auto up=blow(std::string(id).c_str(),v,8.,1.,0.),down=blow(std::string(id).c_str(),v,8.);
        std::printf("  at 5 deg dCL %5.2f dCm %6.3f dCD %.3f\n",down.lift-up.lift,down.pitch-up.pitch,down.drag-up.drag);
    }
}
// Full flaps at 1.3 times the stalling speed and 3 m/s down must balance with
// the travel the tail has.
void balance(){
    for(const auto id:airframe_ids()){
        const auto& a=airframe(id);
        const HighLiftWing wing(a);
        const std::string name(id);
        if(const auto tail=tail_trim(a);tail.power>0. && wing.flapped())
            require(std::abs(wing.pitch(6.,1.)-tail.power*tail.follow(1.))<.05,name+" tail does not hold the flaps");
        const double mass=a.dry_mass+.35*a.fuel_capacity_kg;
        const auto trim=Dynamics::trim("data/fdm",approach(a,1.3*stall_mps(a,wing,mass,1.),1.,.35,-3.),balanced_air);
        require(trim.has_value(),name+" has no balance with full flaps");
        require(std::abs(trim->elevator_bias)<.5,name+" approach takes too much of the elevator");
    }
}
// Figures from outside that no constant was fitted to.
void published(){
    const auto& a=airframe("A320-214");
    const HighLiftWing wing(a);
    // NTSB AAR-10/03: 118 knots, 1.07 m/s down, 11 degrees of pitch at 66 t.
    const auto ditching=Dynamics::trim("data/fdm",approach(a,118.*knot,1.,(66000.-a.dry_mass)/a.fuel_capacity_kg,-1.07),balanced_air);
    require(ditching.has_value(),"A320 ditching attitude has no balance");
    std::printf("  A320-214 at 66 t, 118 kt, 1.07 m/s down: pitch %.1f deg, certified 11\n",ditching->pitch_deg);
    require(std::abs(ditching->pitch_deg-11.)<1.5,"A320 ditching attitude");
    // Approach at 1.23 times the 1 g stall, 134 knots at 64.5 t (Jenkinson).
    const double model=stall_mps(a,wing,64500.,1.)/knot,real=134./1.23;
    std::printf("  A320-214 at 64.5 t: stall %.0f kt, from the approach speed %.0f kt\n",model,real);
    require(std::abs(model/real-1.)<.07,"A320 stalling speed");
    // T.O. 1F-15A-1 figure A8-1, flight test, 21 units of incidence with the
    // flaps up and down: 143 and 130.5 kt at 30,000 lb, 188 and 174.5 kt at
    // 50,000 lb. Equal incidence leaves the lift of the flaps.
    const auto& eagle=airframe("F-15C");
    const HighLiftWing plain(eagle);
    for(const auto& [pounds,up,down]:{std::array{30000.,143.,130.5},std::array{50000.,188.,174.5}}){
        const auto lift=[&](double kt){return 2.*pounds*.45359237*gravity/(1.225*eagle.area_m2*std::pow(kt*knot,2));};
        double alpha=0.;
        while(alpha<25. && plain.total(alpha,0.)<lift(up))alpha+=.05;
        const double gain=plain.total(alpha,1.)-plain.total(alpha,0.),flown=lift(down)-lift(up);
        std::printf("  F-15C at %.0f lb: flaps add %.3f at %.1f deg, flown %.3f\n",pounds,gain,alpha,flown);
        require(gain>0. && std::abs(gain-flown)<.06,"F-15C flap lift");
    }
}
// Incidence for a load factor at 1.8 times the stalling speed with full flaps.
double pull(const HighLiftWing& wing,double load){
    double most=0.,alpha=-10.;
    for(double x=0.;x<45.;x+=.25)most=std::max(most,wing.total(x,1.));
    while(alpha<20. && wing.total(alpha,1.)<load*most/3.24)alpha+=.25;
    return alpha;
}
// Each line changes one condition.
void loads(){
    for(const char* id:{"A320-214","C-130H","F-5E","MiG-23MLD","B-52H"}){
        const auto& a=airframe(id);
        const HighLiftWing wing(a);
        const double limit=wing.flap_limit_mps();
        const auto base=blow(id,limit/1.5,12.),up=blow(id,limit/1.5,12.,1.,0.),fast=blow(id,limit*2.,12.),empty=blow(id,limit/1.5,12.,.3),
            edge=blow(id,limit,12.,1.,1.,240,1.,pull(wing,1.)),hard=blow(id,limit,12.,1.,1.,240,1.,pull(wing,2.));
        std::printf("  %-10s flap %.2f at 1.2 Vs, %.2f at 1.8 Vs, %.2f there in a 2 g pull, %.2f at 3.6 Vs, %.2f with 30 %% pressure; dCL %.2f dCD %.3f dCm %.3f; drive %.1f kJ, against the air %.1f kJ\n",
            id,base.flap,edge.flap,hard.flap,fast.flap,empty.flap,base.lift-up.lift,base.drag-up.drag,base.pitch-up.pitch,base.work/1000.,base.stored/1000.);
        require(base.flap>.99 && edge.flap>.97 && hard.flap>.9,std::string(id)+" flap must reach its stop below the flap limit speed");
        require(fast.flap<.8,std::string(id)+" flap must blow back far above it");
        require(empty.flap<=base.flap+1.e-9,std::string(id)+" weak drive");
        require(base.lift>up.lift && base.drag>up.drag && base.pitch<up.pitch+.2,std::string(id)+" forces of the flap");
        require(std::abs(base.roll-up.roll)<1.e-6,std::string(id)+" even flaps roll nothing");
        // Work of the drive is what the air takes, the rest stays in friction.
        require(base.work>base.stored && base.stored>0.,std::string(id)+" work balance");
        double spread=0.;
        for(const int hz:{120,360,720}){const auto other=blow(id,limit/1.5,12.,1.,1.,hz);spread=std::max(spread,std::abs(other.lift/base.lift-1.));}
        require(spread<.003,std::string(id)+" lift depends on the step rate");
    }
    set_physics_hz(default_physics_hz);
}
} // namespace
int main(int argc,char** argv){
    std::filesystem::current_path(argc>1?argv[1]:".");
    if(argc>2 && std::string(argv[2])=="table"){table();return 0;}
    if(argc>2 && std::string(argv[2])=="polar"){std::fputs(polar().c_str(),stdout);return 0;}
    try{
        std::ifstream kept("data/high-lift-polar.json");
        const std::string text{std::istreambuf_iterator<char>(kept),{}};
        require(text==polar(),"data/high-lift-polar.json is out of date, write it with high_lift . polar and run tools/aircraft.py");
        sections();drag();fleet();balance();published();loads();
    }catch(const std::exception& e){std::printf("FAILED %s\n",e.what());return 1;}
    std::printf("High-lift devices hold\n");
    return 0;
}
