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
    else if(name!="nose-1" && name!="sharp-side")throw std::runtime_error("Unknown intake "+name);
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
        const auto r=intake::recover(fit,{t.mach,t.alpha,t.beta,flow,t.cowl,t.ramp});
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
        {"nose-2 fit",.008},{"nose-3 check",.012},{"nose-3 fit",.012},{"nose-4 fit",.012},{"F-15C check",.015},{"F-15C fit",.015}};
    for(const auto& [name,s]:sums){
        const double rms=std::sqrt(s.square/s.n);
        std::cout<<std::fixed<<std::setprecision(4)<<name<<" n "<<s.n<<" rms "<<rms<<" worst "<<s.most<<'\n';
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
void nominal(){
    // The engine map keeps its value in straight flow on a standard day.
    double most=0.;
    for(const char* id:{"J-12","F-15C"})for(double mach:{0.,.3,.6,.9,1.2,1.6,2.,2.4})for(double altitude:{0.,5000.,11000.,15000.}){
        if(std::string(id)=="J-12" && mach>1.4)continue;
        Rig rig(id,mach,altitude);
        const auto& a=rig.run(4.);
        most=std::max(most,std::abs(a.engines[0].inlet_factor-1.));
        check(rig.burning && !rig.duct().stalled && rig.duct().surge==0.,std::string("steady nominal flow ")+id);
    }
    std::cout<<"largest departure from the map in the nominal state "<<std::scientific<<most<<std::fixed<<'\n';
    check(most<1.e-9,"nominal factor");
}
void conditions(){
    const auto factor=[](Rig& rig,double seconds=4.){return rig.run(seconds).engines[0].inlet_factor;};
    for(const char* id:{"J-12","F-15C"}){
        Rig straight(id,.6,3000.),tilted(id,.6,3000.),skewed(id,.6,3000.);
        tilted.f.alpha_deg=20.;skewed.f.beta_deg=18.;
        const double base=factor(straight);
        check(factor(tilted)<base-.005 && factor(skewed)<base-.005,std::string("incidence costs thrust ")+id);
        Rig mirror(id,.6,3000.);mirror.f.beta_deg=-18.;
        check(std::abs(factor(mirror)-factor(skewed))<1.e-9,std::string("mirrored sideslip ")+id);
        Rig hot(id,.3,0.,1013.25,35.),cold(id,.3,0.,1013.25,-5.),low(id,.3,0.,980.,15.);
        check(factor(hot)<.95 && factor(cold)>1.02,std::string("air temperature ")+id);
        check(std::abs(factor(low)-980./1013.25)<.004,std::string("air pressure ")+id);
        Rig off(id,.4,3000.);off.f.alpha_deg=60.;off.f.engines[0].running=false;off.f.engines[0].n1=off.f.engines[0].n2=10.;
        off.run(3.);
        check(!off.duct().stalled && off.duct().surge==0.,std::string("a windmilling engine cannot surge ")+id);
    }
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
void stalls(){
    // No onset is written down. It follows from the flow and the loss.
    for(const char* id:{"J-12","F-15C"})for(double mach:{.3,.6,.9}){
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
    for(const char* id:{"J-12","F-15C"}){
        const bool fast=std::string(id)=="F-15C";
        for(double a=-10.;a<=40.;a+=2.){Rig r(id,.6,9000.);r.f.alpha_deg=a;row(id,"alpha",a,r);}
        for(double b=0.;b<=40.;b+=2.){Rig r(id,.6,9000.);r.f.beta_deg=b;row(id,"beta",b,r);}
        for(int i=0;i<=(fast?25:14);++i){Rig r(id,i*.1,11000.);row(id,"mach",i*.1,r);}
        for(double n=50.;n<=100.;n+=5.){Rig r(id,.9,9000.);for(auto& e:r.f.engines)e.n1=n;row(id,"speed",n,r);}
        for(double t=-20.;t<=40.;t+=5.){Rig r(id,0.,0.,1013.25,t);row(id,"temperature",t,r);}
        for(double p=960.;p<=1040.;p+=20.){Rig r(id,0.,0.,p,15.);row(id,"pressure",p,r);}
        // Thrust table cells, straight and tilted.
        for(double h:{0.,5000.,11000.})for(double m:{0.,.3,.6,.9,1.2,1.6,2.}){
            if((!fast && m>1.2) || (h<1. && m>1.2))continue;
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
        Rig r("F-15C",1.2,11000.);r.run(4.);
        r.damage.engine_health[0]=0.;r.set_mach(i*.1);
        row("F-15C","stuck",i*.1,r);
    }
}
}

int main(int argc,char** argv){
    const std::string root=argc>1?argv[1]:".";
    try{
        const std::string mode=argc>2?argv[2]:"";
        if(mode=="curves"){curves();return 0;}
        trials(root,mode=="list");
        nominal();
        conditions();
        stalls();
    }catch(const std::exception& e){
        std::cerr<<e.what()<<'\n';return 1;
    }
    if(!faults)std::cout<<"intake trials passed\n";
    return faults!=0;
}
