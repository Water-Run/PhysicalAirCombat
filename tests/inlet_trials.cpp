// SPDX-License-Identifier: GPL-3.0-or-later
// Published intake measurements against the shared recovery solution, then the
// same solution inside the engine loop of the aircraft that use it.
#include <aircombat/atmosphere.hpp>
#include <aircombat/inlet.hpp>
#include <aircombat/systems.hpp>
#include <cstdlib>
#include <fstream>
#include <iomanip>
#include <iostream>
#include <map>
#include <sstream>
#include <string>
#include <vector>

using namespace aircombat;

namespace {
int faults=0;
void check(bool ok,const std::string& what){
    if(ok)return;
    ++faults;std::cerr<<"FAILED "<<what<<'\n';
}
struct Trial{std::string id,inlet,kind,use,figure;double mach,alpha,beta,cowl,ramp,flow,recovery;int stall;};
std::vector<Trial> read(const std::string& path){
    std::ifstream in(path);
    if(!in)throw std::runtime_error("Missing "+path);
    std::string line;std::getline(in,line);
    std::vector<Trial> out;
    while(std::getline(in,line)){
        std::vector<std::string> c;std::stringstream row(line);
        for(std::string v;std::getline(row,v,',');)c.push_back(v);
        if(c.size()<14)throw std::runtime_error("Short row "+line);
        const auto number=[&](int i){return c[i].empty()?-1.:std::stod(c[i]);};
        out.push_back({c[0],c[1],c[7],c[11],c[12],number(2),std::stod(c[3]),std::stod(c[4]),std::stod(c[5]),number(6),
                       number(8),number(9),c[10].empty()?-1:std::stoi(c[10])});
    }
    return out;
}
// Unit throat. Lip suction and attached angle come from the static and the
// incidence tests of each lip.
intake::Fit shape(const std::string& name){
    if(const auto* f=intake::fit(name))return *f;
    intake::Fit f{"",241.3,.4,0.,0.,0,{{{0.,1.},{1.,1.},{2.,1.},{3.,1.},{4.,1.},{5.,1.}}}};
    if(name=="nose-2")f.lip_suction=.17,f.attached_deg=4.;
    else if(name=="nose-3")f.lip_suction=.38,f.attached_deg=7.;
    else if(name=="nose-4")f.lip_suction=.65,f.attached_deg=10.;
    else if(name=="side-ramp"){
        // Throat over capture area from the choked points. Twelve degree ramp.
        f.lip_suction=.6;f.attached_deg=7.;f.turns=1;f.side_ramp=true;f.throat_m2.fill({0.,.555});
    }else if(name=="below-wing"){
        f.design_kg_s=65.3;f.lip_suction=.38;f.attached_deg=9.;f.sheltered=.5;f.throat_m2.fill({0.,.36});
    }else if(name.starts_with("doors-")){
        // P-inlet areas over capture area, by centre body position, figure 4.
        f.throat_m2={{{0.,.33},{.4,.385},{.8,.479},{1.2,.56},{1.57,.60},{2.,.60}}};
        f.lip_ratio=1.5;f.duct_m2=.75;f.design_kg_s=.81*241.3;
    }else if(name!="nose-1" && name!="sharp-side")throw std::runtime_error("Unknown intake "+name);
    // The rounded lips passed 4 % more than the sharp ones before choking.
    if(name=="nose-3" || name=="nose-4")for(auto& p:f.throat_m2)p.value=1.04;
    return f;
}
void trials(const std::string& root,bool list){
    struct Sum{double square=0.,most=0.;int n=0;};
    std::map<std::string,Sum> sums;
    int stalls=0,calm=0;
    for(const auto& t:read(root+"/data/inlet_trials.csv")){
        const auto fit=shape(t.inlet);
        double flow=t.flow*.01*fit.design_kg_s;
        if(t.kind=="capture")flow=intake::choked_flux*intake::detail::flux(t.mach)*t.flow/t.recovery;
        if(t.kind=="entrance")flow=intake::choked_flux*intake::detail::flux(t.flow)/t.recovery;
        const auto r=intake::recover(fit,{t.mach,t.alpha,t.beta,flow,t.cowl,t.ramp,
            t.inlet.starts_with("doors-")?.01*std::stod(t.inlet.substr(6)):0.});
        check(std::isfinite(r.total) && r.total>0. && r.total<=1.,"finite recovery "+t.id);
        if(t.recovery>0.){
            auto& s=sums[t.inlet+" "+t.use];
            const double error=r.total-t.recovery;
            s.square+=error*error;s.most=std::max(s.most,std::abs(error));++s.n;
            if(list)std::cout<<t.id<<' '<<t.inlet<<" M"<<t.mach<<" a"<<t.alpha<<" b"<<t.beta<<" ramp "<<t.ramp<<" flow "<<t.flow
                <<" measured "<<t.recovery<<" solved "<<r.total<<" error "<<error<<' '<<t.use<<'\n';
        }
        if(t.stall>=0){
            const bool stall=r.distortion>intake::lookup(intake::surge_line,t.flow);
            (t.stall?stalls:calm)+=stall==bool(t.stall);
            check(stall==bool(t.stall),"stall outcome of "+t.figure);
        }
    }
    const std::map<std::string,double> limit{{"sharp-side fit",.015},{"sharp-side check",.05},{"nose-1 check",.008},{"nose-2 check",.008},
        {"nose-2 fit",.008},{"nose-3 check",.012},{"nose-3 fit",.012},{"nose-4 fit",.012},{"F-15C check",.015},{"F-15C fit",.015},
        {"side-ramp check",.03},{"side-ramp fit",.03},{"below-wing check",.012},{"below-wing fit",.008},{"doors-0 check",.05},{"doors-20 check",.06},{"doors-40 check",.04}};
    for(const auto& [name,s]:sums){
        const double rms=std::sqrt(s.square/s.n);
        std::cout<<std::fixed<<std::setprecision(4)<<name<<" n "<<s.n<<" rms "<<rms<<" worst "<<s.most<<'\n';
        if(name=="side-ramp unsteady")continue; // the shock separates the ramp flow, which is not solved
        const auto it=limit.find(name);
        check(it!=limit.end() && rms<=it->second,"rms error of "+name);
    }
    std::cout<<"stalled as flown "<<stalls<<", steady as flown "<<calm<<'\n';
}

// Steady air on a running engine. Only the systems move.
struct Rig{
    Start start;
    FlightState f;
    Commands in;
    DamageEffects damage;
    Systems systems;
    bool burning=false;
    Rig(const char* id,double mach,double altitude,double qnh=1013.25,double sea_c=15.):start(begin(id,altitude)),systems(start){
        const auto air=air_column(altitude,qnh,sea_c,0.);
        f.altitude_m=altitude;f.agl_m=altitude;
        f.static_pressure_pa=air.pressure_pa;f.static_air_c=air.temperature_c;
        set_mach(mach);
        for(int i=0;i<airframe(id).engine_count;++i){
            auto& e=f.engines[i];e.running=true;e.n1=e.n2=100.;e.thrust_n=40000.;
        }
        f.tanks_kg={900.,900.,900.};f.fuel_kg=2700.;f.mass_kg=airframe(id).dry_mass+f.fuel_kg;
        in.battery=true;in.run.fill(true);in.gear_down=false;in.parking=false;in.stick.throttle=1.;
    }
    void set_mach(double mach){
        f.mach=mach;f.tas_mps=mach*std::sqrt(1.4*287.05*(f.static_air_c+273.15));
        f.qbar_pa=.7*f.static_pressure_pa*mach*mach;
    }
    static Start begin(const char* id,double altitude){
        Start s;s.aircraft=id;s.airborne=true;s.altitude_m=altitude;s.tas_mps=250.;s.starting_power=1.;return s;
    }
    const Actuators& run(double seconds){
        const Actuators* out=nullptr;
        for(int i=0,n=std::max(1,int(seconds*physics_hz));i<n;++i)out=&systems.update(f,in,damage);
        burning=!out->engines[0].cutoff;
        return *out;
    }
    const Inlet& duct(int i=0)const{return systems.state().intake[i];}
};
// Highest Mach number at which each type is tried.
double top_mach(std::string_view id){
    if(id=="J-12")return 1.4;
    if(id=="F-CK-1A")return 1.8;
    if(id=="F-20" || id=="J-7G" || id=="J-10A")return 2.;
    return id=="J-8I" || id=="Mirage-2000-5"?2.2:2.4;
}
// Conical flow against NACA Report 1135, charts 5 to 7.
void cones(){
    struct Chart{double mach,half,shock,surface;};
    for(const Chart c:{Chart{2.,20.,37.8,1.57},Chart{3.,20.,29.6,2.22},Chart{2.,10.,31.2,1.83}}){
        const auto s=intake::detail::cone_shock(c.half*radians,c.mach);
        intake::detail::ConeShock again;
        const double surface=intake::detail::behind_cone(c.mach,s.angle,again)/radians;
        std::cout<<"cone "<<c.half<<" deg at Mach "<<c.mach<<": shock "<<s.angle/radians<<" deg, recovery "<<s.recovery<<", lip Mach "<<s.mach<<'\n';
        check(s.attached && std::abs(s.angle/radians-c.shock)<.4 && std::abs(surface-c.half)<.05,"conical shock angle");
        check(s.mach>c.surface && s.mach<c.mach,"Mach number between shock and surface");
    }
    check(!intake::detail::cone_shock(30.*radians,1.1).attached,"detached cone shock");
}
// What the engine draws has to come through the throat and the doors, and
// beyond Mach 1 through the lip area. The three are solved apart here.
void ground(){
    // Full power on the runway, from a cold morning to a hot noon.
    for(const auto& fit:intake::fits)for(double sea_c:{-10.,5.,15.,38.})for(double mach:{0.,.12,.25}){
        Rig rig(fit.aircraft.data(),mach,0.,1013.25,sea_c);rig.f.alpha_deg=mach>.2?10.:0.;
        rig.run(4.);
        const auto& d=rig.duct();
        check(!d.stalled && d.surge==0. && d.margin>0.,std::string("ground run ")+fit.aircraft.data()+" at "+std::to_string(int(sea_c))
            +" C, Mach "+std::to_string(mach)+", margin "+std::to_string(d.margin));
    }
}
void continuity(){
    struct State{const char* name;double mach,altitude,alpha;};
    double worst=0.;
    std::cout<<"state,aircraft,demand kg/s,throat kg/s,doors kg/s,stream tube m2,lip m2,recovery,throat share\n";
    for(const auto& fit:intake::fits)for(const State at:{State{"rest",0.,0.,0.},State{"takeoff",.25,0.,8.},
            State{"transonic",.95,5000.,2.},State{"fast",top_mach(fit.aircraft),11000.,1.},State{"high incidence",.4,5000.,25.}}){
        Rig rig(fit.aircraft.data(),at.mach,at.altitude);rig.f.alpha_deg=at.alpha;
        rig.run(6.);
        const auto& d=rig.duct();
        if(d.surge>0.)continue; // no steady flow to balance
        const double head=rig.f.static_pressure_pa/intake::detail::static_ratio(at.mach);
        const double warm=(rig.f.static_air_c+273.15)*intake::detail::thermal(at.mach);
        const double unit=head/101325.*std::sqrt(288.15/warm); // kg/s for one corrected kg/s at full recovery
        const double corrected=fit.design_kg_s*intake::lookup(intake::flow_line,intake::corrected_speed(1.,at.mach,rig.f.static_air_c+273.15));
        const double demand=corrected*d.recovery*unit;
        const double stream=at.mach>0.?demand/(rig.f.static_pressure_pa/(287.05*(rig.f.static_air_c+273.15))*rig.f.tas_mps):0.;
        const double throat=d.throat_kg_s,side=d.door_kg_s;
        worst=std::max(worst,std::abs(throat+side-demand)/demand);
        std::cout<<at.name<<','<<fit.aircraft<<','<<demand<<','<<throat<<','<<side<<','<<stream<<','<<fit.capture_m2<<','<<d.recovery<<','<<d.filling<<'\n';
        check(std::abs(throat+side-demand)<1.e-3*demand,std::string("mass balance ")+at.name+' '+fit.aircraft.data());
        check(d.filling<=1.,std::string("choked throat ")+fit.aircraft.data());
        if(at.mach>1. && fit.capture_m2>0.)check(stream<=fit.capture_m2*1.0001,std::string("lip area ")+fit.aircraft.data());
    }
    std::cout<<"largest mass defect "<<std::scientific<<worst<<std::fixed<<" of the demand\n";
}
// Sideslip loads the two mouths of one engine unequally. Their flows settle
// where the pressures at the junction agree.
void joined(){
    for(const char* id:{"F-20","Mirage-2000-5"}){
        Rig level(id,.8,5000.),slip(id,.8,5000.);slip.f.beta_deg=14.;
        level.run(3.);slip.run(3.);
        check(std::abs(level.duct(0).share-.5)<1.e-9,std::string("level flow shares evenly ")+id);
        check(slip.duct(0).share<.499 && std::abs(slip.duct(0).share+slip.duct(1).share-1.)<1.e-12,std::string("lee mouth passes less ")+id);
        const double before=slip.duct(0).share;slip.run(1.);
        check(std::abs(slip.duct(0).share-before)<1.e-5,std::string("shares settle ")+id);
        std::cout<<id<<" with 14 degrees of sideslip: lee mouth takes "<<100.*before<<" % of the flow\n";
    }
    // One cone stays at its rear stop.
    Rig stuck("Mirage-2000-5",.9,11000.),free("Mirage-2000-5",.9,11000.);
    stuck.run(1.);free.run(1.);stuck.set_mach(2.);free.set_mach(2.);
    stuck.damage.hydro_health[1]=0.;stuck.damage.hydraulic_opening_m2[1]=1.e-3;
    stuck.run(8.);free.run(8.);
    check(free.duct(1).ramp>.8,"cone follows the Mach number");
    std::cout<<"Mirage cone positions with one dry circuit "<<stuck.duct(0).ramp<<" and "<<stuck.duct(1).ramp
        <<", recovery "<<stuck.duct().recovery<<" against "<<free.duct().recovery<<'\n';
    if(stuck.duct(1).ramp<free.duct(1).ramp-.2)check(stuck.duct().recovery<free.duct().recovery-.002,"cost of a cone left behind");
}
void nominal(){
    // The engine map keeps its value in straight flow on a standard day.
    double most=0.;
    int held=0;
    for(const auto& fit:intake::fits)for(double mach:{0.,.1,.3,.6,.9,1.2,1.6,2.,2.2,2.4})for(double altitude:{0.,5000.,11000.,15000.}){
        const auto* id=fit.aircraft.data();
        if(mach>top_mach(fit.aircraft))continue;
        if(mach<.25 && altitude>4000.)continue; // nothing flies there at full power
        Rig rig(id,mach,altitude);
        const double before=rig.duct().ramp;
        const auto& a=rig.run(8.); // the Su-15TM ramp is slow against a high ram pressure
        // Ramp jacks are sized for 1.4 times the air load at 800 kt, 104 kPa.
        // No type flies beyond that. A ramp asked down there has to stall.
        if(rig.f.qbar_pa>1.4*103700. && (fit.aircraft=="MiG-29A" || fit.aircraft=="Su-15TM" || fit.aircraft=="J-10A" || fit.aircraft=="Mirage-2000-5" ||
                (fit.aircraft=="J-7G" && mach>1.))){
            check(rig.duct().ramp==before,std::string("ramp jack beyond its thrust ")+id);
            ++held;
        }else most=std::max(most,std::abs(a.engines[0].inlet_factor-1.));
        const bool steady=rig.burning && !rig.duct().stalled && rig.duct().surge==0.;
        check(steady,std::string("steady nominal flow ")+id);
        if(!steady)std::cerr<<"  Mach "<<mach<<" at "<<altitude<<" m, margin "<<rig.duct().margin<<", filling "<<rig.duct().filling
            <<", recovery "<<rig.duct().recovery<<", distortion "<<rig.duct().distortion<<'\n';
    }
    std::cout<<"largest departure from the map in the nominal state "<<std::scientific<<most<<std::fixed<<'\n';
    check(most<1.e-9,"nominal factor");
    check(held>0,"no stalled ramp was tried");
}
void conditions(){
    const auto factor=[](Rig& rig,double seconds=4.){return rig.run(seconds).engines[0].inlet_factor;};
    for(const auto& fit:intake::fits){
        const auto* id=fit.aircraft.data();
        Rig straight(id,.6,3000.),tilted(id,.6,3000.),skewed(id,.6,3000.);
        // The strake in front of the MiG-29A mouth takes half of the incidence.
        tilted.f.alpha_deg=20./fit.sheltered;skewed.f.beta_deg=18.;
        const double base=factor(straight);
        check(factor(tilted)<base-.005 && factor(skewed)<base-.005,std::string("incidence costs thrust ")+id);
        Rig mirror(id,.6,3000.);mirror.f.beta_deg=-18.;factor(mirror);
        const int far=airframe(id).engine_count-1;
        check(std::abs(mirror.duct(far).recovery-skewed.duct(0).recovery)<1.e-9,std::string("mirrored sideslip ")+id);
        Rig hot(id,.3,0.,1013.25,35.),cold(id,.3,0.,1013.25,-5.),low(id,.3,0.,980.,15.);
        check(factor(hot)<.95 && factor(cold)>1.02,std::string("air temperature ")+id);
        check(std::abs(factor(low)-980./1013.25)<.004,std::string("air pressure ")+id);
        Rig off(id,.4,3000.);off.f.alpha_deg=60.;off.f.engines[0].running=false;off.f.engines[0].n1=off.f.engines[0].n2=10.;
        off.run(3.);
        check(!off.duct().stalled && off.duct().surge==0.,std::string("a windmilling engine cannot surge ")+id);
    }
    // The intake in the lee of the fuselage loses more. Both sides swap with the wind.
    Rig port("Su-15TM",1.74,11000.),starboard("Su-15TM",1.74,11000.);
    port.f.beta_deg=4.;starboard.f.beta_deg=-4.;
    port.run(5.);starboard.run(5.);
    check(port.duct(0).recovery<port.duct(1).recovery-.005 &&
          std::abs(port.duct(0).recovery-starboard.duct(1).recovery)<1.e-9,"lee side of a vertical ramp");
    // One ramp set stays behind without pressure, the other follows.
    Rig stuck("F-15C",1.2,11000.);
    stuck.run(4.);
    const double before=stuck.duct(0).angle[0];
    stuck.damage.engine_health[0]=0.;
    stuck.set_mach(2.2);
    const auto& a=stuck.run(6.);
    check(std::abs(stuck.duct(0).angle[0]-before)<1.e-9 && stuck.duct(1).angle[0]>before+.1,"stuck ramp");
    std::cout<<"ramp left at 10 degrees, Mach 2.2: recovery "<<stuck.duct(0).recovery<<" against "<<stuck.duct(1).recovery
        <<", thrust factor "<<a.engines[0].inlet_factor<<" against "<<a.engines[1].inlet_factor<<'\n';
    check(a.engines[0].inlet_factor<a.engines[1].inlet_factor-.03,"cost of the stuck ramp");
}
void doors(){
    // Pressure alone moves the doors: open at rest, shut in flight.
    for(const char* id:{"MiG-29A","Su-15TM"}){
        Rig rest(id,0.,0.),flight(id,.7,1000.),cold(id,0.,0.);
        for(auto& e:cold.f.engines)e.n1=e.n2=0.,e.running=false;
        rest.run(4.);flight.run(4.);cold.run(4.);
        check(rest.duct().angle[0]>.2 && flight.duct().angle[0]==0. && cold.duct().angle[0]==0.,std::string("doors ")+id);
        std::cout<<id<<" at rest: doors "<<rest.duct().angle[0]/radians<<" deg, duct "<<100.*rest.duct().depression<<" % below outside\n";
    }
    // Shutter down, the louvres carry all the air. Its cost is not written down.
    for(int hz:{120,480}){
        set_physics_hz(hz);
        Rig up("MiG-29A",.1,0.),down("MiG-29A",.1,0.);
        down.in.gear_down=true;down.f.wow=true;down.f.cas_mps=34.;
        const double free=up.run(12.).engines[0].inlet_factor;
        const double held=down.run(12.).engines[0].inlet_factor;
        check(down.duct().ramp>.99 && down.duct().angle[0]>up.duct().angle[0] && held<free-.1 && held>.5 && !down.duct().stalled,"shutter");
        double least=held,most=held;
        for(int i=0;i<hz;++i){const double v=down.run(1./hz).engines[0].inlet_factor;least=std::min(least,v);most=std::max(most,v);}
        check(most-least<1.e-3,"louvres settle");
        down.f.cas_mps=60.;
        const double opened=down.run(4.).engines[0].inlet_factor;
        check(opened>.99,"mouth opens above 200 km/h");
        std::cout<<hz<<" Hz, MiG-29A at Mach .1 and full power: mouth shut "<<held<<" with recovery "<<down.duct().nominal<<" in the nominal state\n";
    }
    set_physics_hz(480);
}
void stalls(){
    // No onset is written down. It follows from the flow and the loss.
    for(const auto& fit:intake::fits)for(double mach:{.3,.6,.9}){
        const auto* id=fit.aircraft.data();
        double onset=-1.,rate=0.;
        for(double alpha=0.;alpha<=70. && onset<0.;alpha+=1.){
            Rig rig(id,mach,9000.);rig.f.alpha_deg=alpha;
            rig.run(2.);
            int cycles=0;bool up=false;double least=1.;
            for(int i=0;i<2*physics_hz;++i){
                const auto& a=rig.run(1./physics_hz);
                const bool now=rig.duct().surge>.5;
                cycles+=now && !up;up=now;
                least=std::min(least,a.engines[0].inlet_factor);
            }
            if(!cycles)continue;
            onset=alpha;rate=cycles/2.;
            check(least<.5,std::string("thrust lost in the stall ")+id);
            check(rate>=.5 && rate<25.,std::string("stall cycle rate ")+id);
            rig.f.alpha_deg=0.;rig.run(3.);
            check(!rig.duct().stalled && rig.duct().surge<1.e-3,std::string("recovery from the stall ")+id);
        }
        std::cout<<id<<" Mach "<<std::setprecision(1)<<mach<<" at 9 km, full power: ";
        if(onset<0.)std::cout<<"no stall up to 70 degrees\n";
        else std::cout<<"stalls from "<<onset<<" degrees, "<<rate<<" per second\n";
    }
    Rig idle("F-15C",.3,9000.);idle.f.alpha_deg=45.;
    for(auto& e:idle.f.engines)e.n1=60.;
    idle.run(3.);
    check(idle.burning && !idle.duct().stalled,"less flow keeps the margin");
}

// One condition at a time, for tools/inlet_curves.py.
void curves(){
    std::cout<<"aircraft,curve,x,mach,altitude_m,factor,recovery,nominal,distortion,margin,stalls\n"<<std::setprecision(5);
    const auto row=[](const char* id,const char* curve,double x,Rig& rig,double settle=4.){
        rig.run(settle);
        double factor=0.,most=0.;const int n=physics_hz;
        for(int i=0;i<n;++i){factor+=rig.run(1./physics_hz).engines[0].inlet_factor/n;most=std::max(most,rig.duct().surge);}
        const auto& d=rig.duct();
        std::cout<<id<<','<<curve<<','<<x<<','<<rig.f.mach<<','<<rig.f.altitude_m<<','<<factor<<','<<d.recovery<<','<<d.nominal<<','
            <<d.distortion<<','<<d.margin<<','<<(most>.5)<<'\n';
    };
    for(const auto& fit:intake::fits){
        const auto* id=fit.aircraft.data();
        const double top=top_mach(fit.aircraft);
        for(double a=-10.;a<=40.;a+=2.){Rig r(id,.6,9000.);r.f.alpha_deg=a;row(id,"alpha",a,r);}
        for(double b=0.;b<=40.;b+=2.){Rig r(id,.6,9000.);r.f.beta_deg=b;row(id,"beta",b,r);}
        for(int i=0;i<=int(std::round(top*10.));++i){Rig r(id,i*.1,11000.);row(id,"mach",i*.1,r);}
        for(double n=50.;n<=100.;n+=5.){Rig r(id,.9,9000.);for(auto& e:r.f.engines)e.n1=n;row(id,"speed",n,r);}
        for(double t=-20.;t<=40.;t+=5.){Rig r(id,0.,0.,1013.25,t);row(id,"temperature",t,r);}
        for(double p=960.;p<=1040.;p+=20.){Rig r(id,0.,0.,p,15.);row(id,"pressure",p,r);}
        if(intake::door_set(id))for(double m=0.;m<=.5;m+=.025){
            Rig open(id,m,0.),ground(id,m,0.);
            row(id,"doors",m,open);
            std::cout<<id<<",angle,"<<m<<','<<m<<",0,"<<open.duct().angle[0]/radians<<",,,,,\n";
            ground.in.gear_down=true;ground.f.wow=true;ground.f.cas_mps=0.;
            if(m<.17)row(id,"ground",m,ground,12.);
        }
        // Thrust table cells, straight and tilted.
        for(double h:{0.,5000.,11000.})for(double m:{0.,.3,.6,.9,1.2,1.6,2.}){
            if(m>top || (h<1. && m>1.2))continue;
            for(double a:{0.,10.,20.,30.}){Rig r(id,m,h);r.f.alpha_deg=a;row(id,"table",a,r);}
        }
    }
    // The flown ramp sweep of CR-144866, figure 112.
    for(double ramp=8.;ramp<=27.6;ramp+=.7){
        const auto& fit=*intake::fit("F-15C");
        const auto r=intake::recover(fit,{.4,16.4,-.8,1.041*fit.design_kg_s,6.9,ramp});
        std::cout<<"F-15C,ramp,"<<ramp<<",0.4,,,"<<r.total<<",,"<<r.distortion<<",,\n";
    }
    for(int i=8;i<=25;++i){
        // Ramp and cowl stay where Mach 1.2 left them.
        for(const char* id:{"F-15C","MiG-29A","Su-15TM"}){
            if(i>23 && std::string(id)!="F-15C")continue;
            Rig r(id,1.2,11000.);r.run(4.);
            r.damage.engine_health[0]=0.;r.set_mach(i*.1);
            row(id,"stuck",i*.1,r);
        }
    }
}
}

int main(int argc,char** argv){
    const std::string root=argc>1?argv[1]:".";
    try{
        const std::string mode=argc>2?argv[2]:"";
        if(mode=="curves"){curves();return 0;}
        trials(root,mode=="list");
        cones();
        nominal();
        ground();
        continuity();
        joined();
        conditions();
        doors();
        stalls();
    }catch(const std::exception& e){
        std::cerr<<e.what()<<'\n';return 1;
    }
    if(!faults)std::cout<<"intake trials passed\n";
    return faults!=0;
}
