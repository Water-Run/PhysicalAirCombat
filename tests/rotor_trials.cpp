// SPDX-License-Identifier: GPL-3.0-or-later
// Shaft speeds come from power and inertia. Published times and speeds are
// only compared with the result here, never fed back.
#include <aircombat/bench.hpp>
#include <aircombat/rotor.hpp>
#include <cmath>
#include <filesystem>
#include <iomanip>
#include <iostream>
#include <set>
#include <string>
using namespace aircombat;

static int failures=0;
static void check(bool good,const std::string& what){
    if(!good){++failures;std::cout<<"FAILED "<<what<<'\n';}
}
static rotor::Air standard(double metres,double mach){
    const double k=metres<11000.?288.15-.0065*metres:216.65;
    const double pa=metres<11000.?101325.*std::pow(k/288.15,5.25588):22632.*std::exp(-(metres-11000.)/6341.6);
    return {pa,k,mach*std::sqrt(1.4*287.05*k),mach};
}
// Mach number at an indicated airspeed in knots, incompressible.
static double at_knots(double metres,double knots){
    const auto a=standard(metres,0.);
    return knots*.514444*std::sqrt(1.225/a.density())/std::sqrt(1.4*287.05*a.static_k);
}
// Share of dry thrust at a core speed, as the thrust map uses it.
static double thrust(const rotor::Design& d,double n2){
    const double x=(n2-d.fit.idle_n2)/(100.-d.fit.idle_n2);
    return .035+.965*x*x;
}
static double speed_for(const rotor::Design& d,double share){
    return d.fit.idle_n2+(100.-d.fit.idle_n2)*std::sqrt((share-.035)/.965);
}
static double run_up(const rotor::Design& d,const rotor::Air& a,double from,double dt=1./240.){
    rotor::State s{d.fit.idle_n1,std::max(d.fit.idle_n2,speed_for(d,from)),700.};
    double t=0.;
    while(thrust(d,s.n2)<.95 && t<120.){s=rotor::advance(d,s,a,{true,false,1.},dt);t+=dt;}
    return t;
}
static rotor::State windmill(const rotor::Design& d,const rotor::Air& a){
    rotor::State s{5.,5.,300.};
    for(int i=0;i<240*400;++i)s=rotor::advance(d,s,a,{},1./240.);
    return s;
}

int main(int argc,char** argv){
    if(argc<2)return 2;
    std::filesystem::current_path(argv[1]);
    std::set<std::string_view> seen;
    std::cout<<"engine air_kg_s energy_MJ egt_c from_idle_s up_s up_11km_s wind_n1 wind_n2 light_250kt_m start_s crank_n2 starter_kw\n"<<std::fixed;
    for(const auto id:airframe_ids())for(int i=0;i<airframe(id).engine_count;++i){
        const auto& unit=airframe(id).units[i];
        if(unit.type!=PropulsionType::jet || !seen.insert(unit.id).second)continue;
        const auto* d=rotor::design(unit.id);
        const std::string name(unit.id);
        if(!d){check(false,name+" has no shaft data");continue;}
        const auto sea=standard(0.,0.);
        rotor::State full{100.,100.,900.};
        for(int k=0;k<2400;++k)full=rotor::advance(*d,full,sea,{true,false,1.},1./240.);
        const double up=run_up(*d,sea,.15),high=run_up(*d,standard(11000.,.8),.15);
        const auto glide=windmill(*d,standard(0.,at_knots(0.,250.)));
        double top=0.;
        for(double h=0.;h<=16000.;h+=250.){
            const auto a=standard(h,at_knots(h,250.));
            if(rotor::lights(*d,a,windmill(*d,a).n2*.01))top=h;else break;
        }
        std::cout<<std::setprecision(1)<<name<<' '<<d->air<<' '<<.5e-6*d->inertia<<' '<<full.egt_k-273.15<<' '
                 <<std::setprecision(2)<<run_up(*d,sea,.035)<<' '<<up<<' '<<high<<' '<<std::setprecision(1)<<glide.n1<<' '<<glide.n2<<' '<<top;
        rotor::State cold{0.,0.,288.15};
        double start=0.,watts=0.;
        for(;cold.n2<d->fit.idle_n2-.05 && start<120.;start+=1./240.){
            const double n=cold.n2*.01;
            watts=std::max(watts,rotor::starter_torque*d->core*d->work*std::max(0.,1.-n/rotor::starter_cutout)*n);
            cold=rotor::advance(*d,cold,sea,{cold.n2>18.,true,0.},1./240.);
        }
        rotor::State crank{0.,0.,288.15};
        for(int k=0;k<240*90;++k)crank=rotor::advance(*d,crank,sea,{false,true,0.},1./240.);
        std::cout<<' '<<start<<' '<<crank.n2<<' '<<watts*.001<<'\n';
        check(crank.n2>18.5 && start<58.,name+" does not start");
        check(std::abs(full.n2-100.)<.05 && std::abs(full.n1-100.)<.3,name+" does not hold its rating");
        check(d->air>.5*unit.core.air_kg_s && d->fuel_air>.008 && d->fuel_air<.035 && d->drop+d->lp_drop<.62,name+" cycle point");
        check(high>1.4*up,name+" accelerates as fast in thin air");
        check(std::abs(run_up(*d,sea,.15,1./120.)-run_up(*d,sea,.15,1./960.))<.05,name+" depends on the step");
        auto heavy=*d;heavy.inertia*=2.;
        check(std::abs(run_up(heavy,sea,.15)/up-2.)<.1,name+" ignores its inertia");
        const auto still=windmill(*d,sea);
        check(still.n1<.5 && still.n2<.5,name+" turns without wind");
        check(windmill(*d,standard(0.,at_knots(0.,400.))).n2>glide.n2,name+" ignores airspeed");
    }
    // Published behaviour, for comparison only.
    // 14 CFR 33.73(b): 15 % to 95 % of rated thrust in at most 5 s.
    for(const char* id:{"CFM56-7B26","CFM56-5B4","CFM56-5C4","CF6-80C2","Trent-970B-84"})
        check(run_up(*rotor::design(id),standard(0.,0.),.15)<5.,std::string(id)+" misses 14 CFR 33.73");
    // Adour of the T-45: a windmill start needs 13 % core speed below
    // 25 000 ft, and 250 kt is recommended to have it (Navy flight training
    // guide P-1240). Cycle data fitted.
    const rotor::Design adour({"Adour",43.,11.,1430.,590.,2,.75,25000.,25000.,1972,30.,55.,false,false});
    const auto cruise=standard(7620.,at_knots(7620.,250.));
    const auto wind=windmill(adour,cruise);
    std::cout<<std::setprecision(2)<<"Adour at 25 000 ft and 250 kt: "<<wind.n2<<" % core speed, loading "
             <<rotor::loading(adour,cruise,wind.n2*.01)<<'\n';
    const auto low=windmill(adour,standard(0.,at_knots(0.,250.)));
    std::cout<<"Adour at sea level and 250 kt: "<<low.n2<<" %\n";
    check(low.n2>11. && low.n2<16. && wind.n2>13. && wind.n2<24. && rotor::lights(adour,cruise,wind.n2*.01),"Adour relight at 25 000 ft");
    const auto above=standard(11500.,at_knots(11500.,250.));
    check(!rotor::lights(adour,above,windmill(adour,above).n2*.01),"Adour relights far above its envelope");
    std::cout<<(failures?"rotor trials failed\n":"rotor trials passed\n");
    return failures?1:0;
}
