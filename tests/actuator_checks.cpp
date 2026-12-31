// SPDX-License-Identifier: GPL-3.0-or-later
// Landing gear and airbrake jacks: the times printed in handbooks are checked
// here and used nowhere in the solution. --curves writes the runs as CSV.
#include <aircombat/jack.hpp>
#include <aircombat/structure.hpp>
#include <aircombat/systems.hpp>
#include <iostream>
#include <string_view>
#include <vector>

using namespace aircombat;
namespace {
int faults=0;
void check(bool good,std::string_view text){
    if(!good){std::cout<<"FAULT "<<text<<"\n";++faults;}
}
double pressure_of(double knots){const double v=knots*.514444;return .5*1.225*v*v;}

struct Leg {Vec centre;double mass;LegJack ram;};
struct Rig {
    const Airframe& spec;
    std::vector<Leg> legs;
    explicit Rig(std::string_view id):spec(airframe(id)){
        const Structure body(spec);
        for(int i=0;i<spec.leg_count;++i){
            const auto& p=body.part(gear_part(i));
            legs.push_back({p.center,p.mass,leg_jack(spec,i,p.center,p.mass)});
        }
    }
    // Seconds until the last leg arrives, 60 if one never does.
    double run(bool down,double knots,double supply,double lift_g=1.,std::vector<double>* ends=nullptr)const{
        double last=0.;
        if(ends)ends->clear();
        for(int i=0;i<int(legs.size());++i){
            const auto& leg=legs[i];
            const double target=down?1.:0.,way=down?1.:-1.;
            double x=1.-target,time=0.,fluid=0.,lifted=0.;
            while(x!=target && time<60.){
                const double load=leg_load_j(spec,i,leg.centre,leg.mass,x,lift_g,pressure_of(knots))/leg.ram.stall_j;
                const double next=jack(x,target,leg.ram.free_rate,supply,way*(way*load+seal_friction));
                fluid+=std::abs(next-x)*supply;lifted+=(next-x)*load;
                x=next;time+=fixed_dt;
            }
            // Oil work covers the load. The rest is lost in the valve and seals.
            check(fluid>=lifted-1.e-9,"leg gained energy");
            last=std::max(last,time);
            if(ends)ends->push_back(x);
        }
        return last;
    }
};

void gear(){
    struct Book {std::string_view id;double knots,up_low,up_high,down_low,down_high;};
    // F-5E 6 s each way (T.O. 1F-5E-1), MiG-21bis 6 to 8 s up, MiG-29 9 to 10 s
    // up and 7 to 8 s down (GAF T.O. 1F-MIG29-1), F-14A 9 s, the calibration.
    for(const Book& b:{Book{"F-14B",180,9,9,9,9},Book{"F-5E",190,6,6,6,6},Book{"MiG-21bis",230,6,8,0,0},
                       Book{"MiG-29A",190,9,10,7,8},Book{"F-15C",180,0,0,0,0},Book{"B737-800",170,0,0,0,0},Book{"J-12",170,0,0,0,0}}){
        const Rig rig(b.id);
        double oil=0.;
        for(const auto& leg:rig.legs)oil+=leg.ram.litres();
        const double up=rig.run(false,b.knots,1.),down=rig.run(true,b.knots,1.);
        std::cout<<b.id<<" at "<<b.knots<<" kt: up "<<up<<" s, down "<<down<<" s, "<<oil<<" L";
        std::cout<<", unloaded legs";
        for(const auto& leg:rig.legs)std::cout<<' '<<1./leg.ram.free_rate;
        if(b.up_low>0.)std::cout<<" | book up "<<b.up_low<<"-"<<b.up_high;
        if(b.down_low>0.)std::cout<<" down "<<b.down_low<<"-"<<b.down_high;
        std::cout<<"\n";
        if(b.up_low>0.)check(up>.75*b.up_low && up<1.25*b.up_high,"retraction far from the handbook");
        if(b.down_low>0.)check(down>.75*b.down_low && down<1.25*b.down_high,"extension far from the handbook");
        // Less pressure, more load factor and more wind each cost time.
        check(rig.run(false,b.knots,.6)>1.1*up,"retraction ignored the supply");
        check(rig.run(false,b.knots,1.,2.)>up,"retraction ignored the load factor");
        check(rig.run(true,b.knots,1.,2.)<down,"weight did not help the extension");
        check(rig.run(false,b.knots,.03)>=60.,"retraction without useful pressure");
    }
    // MiG-21bis handbook: above 600 km/h the retraction takes longer and
    // may not be completed. The forward swinging nose leg does this.
    const Rig mig("MiG-21bis");
    std::vector<double> ends;
    const double limit=mig.run(false,324.,1.),beyond=mig.run(false,400.,1.);
    check(beyond>1.15*limit,"wind did not slow the MiG-21 gear");
    double stall=0.;
    for(double v=324.;v<700. && stall==0.;v+=5.)if(mig.run(false,v,1.,1.,&ends)>=60.)stall=v;
    std::cout<<"MiG-21bis up at 324 kt "<<limit<<" s, 400 kt "<<beyond<<" s, not completed above "<<stall<<" kt, legs";
    for(double x:ends)std::cout<<' '<<x;
    std::cout<<"\n";
    check(stall>0.,"MiG-21 gear retracts at any speed");
}

double panel_run(const Airframe& spec,double start,double demand,double knots,double supply,double seconds,double* settled=nullptr){
    const auto panel=airbrake_jack(spec);
    const double pump=rated_pump_l_s*hydraulic_scale(spec)*(spec.id=="MiG-29A"?1.:2.);
    double x=start,reached=seconds;
    for(double t=0.;t<seconds;t+=fixed_dt){
        x=open_jack(x,demand,panel.free_rate(pump),supply,panel.load(x,pressure_of(knots)));
        if(x==demand && reached==seconds)reached=t+fixed_dt;
    }
    if(settled)*settled=x;
    return reached;
}
void airbrake(){
    for(std::string_view id:{"MiG-29A","F-15C","B737-800","J-12"}){
        const auto& spec=airframe(id);
        double full=0.,fast=0.,dead=0.;
        const double still=panel_run(spec,0.,1.,0.,1.,20.),cruise=panel_run(spec,0.,1.,300.,1.,20.);
        panel_run(spec,0.,1.,310.,1.,20.,&full);
        panel_run(spec,1.,1.,650.,1.,20.,&fast);
        panel_run(spec,1.,1.,350.,0.,20.,&dead);
        std::cout<<id<<" airbrake "<<airbrake_jack(spec).litres()<<" L, opens in "<<still<<" s at rest, "<<cruise
                 <<" s at 300 kt; held "<<full<<" at 310 kt, "<<fast<<" at 650 kt, "<<dead<<" without pressure\n";
        check(cruise>still,"airbrake ignored the wind");
        check(full==1.,"airbrake blown back inside its limit");
        check(fast<.9,"airbrake held against any wind");
        check(dead<.02,"airbrake stayed out without pressure");
    }
    const auto& mig=airframe("MiG-29A");
    double below=0.,above=0.;
    panel_run(mig,0.,1.,535.,1.,20.,&below);panel_run(mig,1.,1.,560.,1.,20.,&above);
    check(panel_run(mig,0.,1.,400.,1.,20.)<3.,"MiG-29 airbrake slower than the 3 s of the handbook");
    check(below==1. && above<1.,"MiG-29 blow-back speed");
}
void curves(){
    std::cout<<"aircraft,item,direction,knots,supply,seconds\n";
    for(std::string_view id:{"F-15C","B737-800","J-12","MiG-29A","MiG-21bis","F-5E"}){
        const Rig rig(id);
        for(double supply:{1.,.7,.4})for(int v=0;v<=500;v+=25)for(int down=0;down<2;++down)
            std::cout<<id<<",gear,"<<(down?"down":"up")<<','<<v<<','<<supply<<','<<rig.run(down,v,supply)<<"\n";
        for(double supply:{1.,.7,.4})for(int v=0;v<=700;v+=25){
            double x=0.;
            panel_run(rig.spec,0.,1.,v,supply,20.,&x);
            std::cout<<id<<",airbrake,extension,"<<v<<','<<supply<<','<<x<<"\n";
        }
    }
}
}
int main(int count,char** args){
    if(count>1 && std::string_view(args[1])=="--curves"){curves();return 0;}
    gear();airbrake();
    std::cout<<faults<<" faults\n";
    return faults?1:0;
}
