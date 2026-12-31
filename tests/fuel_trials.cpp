// SPDX-License-Identifier: GPL-3.0-or-later
// Fuel flow follows from the engine cycle. Published consumption is only
// compared with the result here, never fed back.
#include <aircombat/bench.hpp>
#include <aircombat/cycle.hpp>
#include <aircombat/rotor.hpp>
#include <cmath>
#include <filesystem>
#include <fstream>
#include <iomanip>
#include <iostream>
#include <set>
#include <sstream>
#include <string>
#include <vector>
using namespace aircombat;

static int failures=0;
static void check(bool good,const std::string& what){
    if(!good){++failures;std::cout<<"FAILED "<<what<<'\n';}
}
static double air_k(double metres){return metres<11000.?288.15-.0065*metres:216.65;}
constexpr double per_hour=3600.*9.80665; // kg/(N s) to lb/(lbf h)

int main(int argc,char** argv){
    if(argc<2)return 2;
    std::filesystem::current_path(argv[1]);
    std::ifstream file("data/fuel_checks.csv");
    std::string line;
    std::getline(file,line);
    struct Sum { double square=0.,sum=0.;int n=0; };
    Sum sums[4]; // dry at rest, part power, afterburner, in flight
    const char* names[]={"dry at rest","part power","afterburner","in flight"};
    std::cout<<std::fixed<<std::setprecision(3);
    while(std::getline(file,line)){
        std::stringstream in(line);
        std::vector<std::string> v;
        for(std::string s;std::getline(in,s,',');)v.push_back(s);
        const auto* map=cycle::map(v[0]);
        const auto* fit=rotor::fit(v[0]);
        if(!map || !fit){check(false,v[0]+" has no cycle");continue;}
        const double mach=std::stod(v[1]),height=std::stod(v[2]),power=std::stod(v[3]),published=std::stod(v[4]);
        const double full=fit->dry_n,dry=std::min(1.,power)*full,total=power>1.?fit->wet_n:dry;
        const double own=cycle::consumed(*map,mach,air_k(height),full,dry,total)/total*per_hour;
        const double off=std::log(own/published);
        const bool doubtful=line.find("doubtful")!=std::string::npos;
        auto& s=sums[mach>0.?3:power>1.?2:power<1.?1:0];
        if(!doubtful){s.square+=off*off;s.sum+=off;++s.n;}
        std::cout<<std::left<<std::setw(15)<<v[0]<<std::right<<" M"<<mach<<" power "<<power<<" published "<<published
                 <<" cycle "<<own<<' '<<std::showpos<<std::setprecision(0)<<100.*(own/published-1.)<<std::noshowpos
                 <<std::setprecision(3)<<" %"<<(doubtful?" (doubtful source)":"")<<'\n';
    }
    const double limit[]={.10,.14,.12,.08};
    for(int i=0;i<4;++i){
        const double rms=std::sqrt(sums[i].square/std::max(1,sums[i].n)),mean=sums[i].sum/std::max(1,sums[i].n);
        std::cout<<names[i]<<": rms "<<100.*rms<<" %, mean "<<100.*mean<<" %, "<<sums[i].n<<" points\n";
        check(sums[i].n>0 && rms<limit[i],std::string(names[i])+" consumption");
    }
    std::set<std::string_view> seen;
    std::cout<<"engine fan_pr dry_rest dry_M0.8_11km dry_M1.6_11km wet_rest jet_k air_ratio\n";
    for(const auto id:airframe_ids())for(int i=0;i<airframe(id).engine_count;++i){
        const auto& unit=airframe(id).units[i];
        if(unit.type!=PropulsionType::jet || !seen.insert(unit.id).second)continue;
        const std::string name(unit.id);
        const auto* fit=rotor::fit(unit.id);
        const auto* map=cycle::map(unit.id);
        if(!fit || !map){check(false,name+" has no cycle");continue;}
        const auto plant=map->plant();
        const auto rest=cycle::solve(plant,0.,288.15);
        const auto at=[&](double mach,double k,double part){
            return cycle::consumed(*map,mach,k,1.e4,1.e4*part,1.e4*part)/(1.e4*part)*per_hour;
        };
        const double still=at(0.,288.15,1.),cruise=at(.8,216.65,1.),fast=at(1.6,216.65,1.);
        const double wet=fit->augmented?cycle::consumed(*map,0.,288.15,fit->dry_n,fit->dry_n,fit->wet_n)/fit->wet_n*per_hour:0.;
        const double air=fit->air_kg_s>0.?fit->dry_n/rest.thrust*(1.+fit->bypass)/fit->air_kg_s:0.;
        std::cout<<name<<' '<<plant.fan<<' '<<still<<' '<<cruise<<' '<<fast<<' '<<wet<<' '<<rest.jet_k<<' '<<air<<'\n';
        // Energy: the jet and the inlet stream cannot carry more than the fuel.
        const double heat=rest.fuel*cycle::fuel_heat;
        const double kinetic=plant.mixed()?.5*(1.+plant.bypass)*rest.jet_mps*rest.jet_mps:
            .5*(rest.jet_mps*rest.jet_mps+plant.bypass*rest.fan_mps*rest.fan_mps);
        check(kinetic>.05*heat && kinetic<.55*heat,name+" thermal efficiency");
        check(cruise>still && fast>cruise,name+" burns no more per newton at speed");
        check(cruise/still<2.4,name+" cruise consumption");
        if(fit->augmented)check(wet>1.35*still,name+" afterburner consumption");
        // Consumption per newton rises at low power, total flow falls.
        double previous=0.;
        for(double part=.1;part<=1.001;part+=.05){
            const double flow=at(0.,288.15,part)*part;
            check(flow>=previous-1.e-9,name+" flow falls as thrust rises");
            previous=flow;
        }
        check(at(0.,288.15,.1)>1.1*still,name+" idle is too thrifty");
        check(cycle::consumed(*map,0.,288.15,1.e4,1.e4,1.e4,1.1)>1.09*cycle::consumed(*map,0.,288.15,1.e4,1.e4,1.e4),
              name+" ignores surplus fuel");
    }
    // Change one condition of the cycle at a time.
    auto base=rotor::fit("J79-GE-17")->plant();
    const auto sfc=[](cycle::Plant p){cycle::match(p);return cycle::solve(p,0.,288.15).consumption();};
    auto tight=base;tight.pressure_ratio*=1.4;
    auto hotter=base;hotter.turbine_k+=150.;
    auto fan=rotor::fit("CFM56-5B4")->plant(),wider=fan;wider.bypass*=1.3;
    check(sfc(tight)<sfc(base),"higher pressure ratio does not save fuel");
    check(sfc(hotter)>sfc(base),"hotter turbojet does not burn more per newton");
    check(sfc(wider)<sfc(fan),"wider bypass does not save fuel");
    // The installed engine burns what the cycle asks for, at rest, at speed,
    // with the afterburner and while the shafts speed up.
    for(const char* type:{"B737-800","F-15C","MiG-21bis","A-4E"}){
        EngineBench rig("data/fdm",type);
        const auto& unit=rig.type().units[0];
        const auto* map=cycle::map(unit.id);
        const auto* fit=rotor::fit(unit.id);
        BenchSetting s;
        for(double mach:{0.,.4,.8}){
            s.mach=mach;s.altitude_m=mach*10000.;
            for(double speed:{1.,.6}){
                s.speed=speed;
                for(int i=0;i<30;++i)rig.run(s,1.);
                const auto e=rig.engine();
                if(speed<1.)continue;
                const double asked=3600.*cycle::consumed(*map,mach,rig.air().static_air_c+273.15,e.thrust_n,e.thrust_n,e.thrust_n);
                std::cout<<type<<" M"<<mach<<" flow "<<e.fuel_kg_h<<" kg/h, cycle "<<asked<<", thrust "<<e.thrust_n<<" N\n";
                check(std::abs(e.fuel_kg_h/asked-1.)<.01,std::string(type)+" installed fuel flow");
            }
        }
        s={};s.speed=0.;
        for(int i=0;i<40;++i)rig.run(s,1.);
        const double idle=rig.engine().fuel_kg_h;
        s.speed=1.;
        rig.run(s,.2);
        const double burst=rig.engine().fuel_kg_h;
        std::cout<<type<<" idle "<<idle<<" kg/h, 0.2 s after the throttle "<<burst<<'\n';
        check(burst>1.1*idle,std::string(type)+" accelerates without extra fuel");
        if(!fit->augmented)continue;
        for(int i=0;i<30;++i)rig.run(s,1.);
        const auto dry=rig.engine();
        s.reheat=1.;
        for(int i=0;i<15;++i)rig.run(s,1.);
        const auto wet=rig.engine();
        const double asked=3600.*cycle::consumed(*map,0.,rig.air().static_air_c+273.15,dry.thrust_n,dry.thrust_n,wet.thrust_n);
        std::cout<<type<<" afterburner "<<wet.fuel_kg_h<<" kg/h, cycle "<<asked<<'\n';
        check(std::abs(wet.fuel_kg_h/asked-1.)<.02,std::string(type)+" installed afterburner flow");
    }
    std::cout<<(failures?"fuel trials failed\n":"fuel trials passed\n");
    return failures?1:0;
}
