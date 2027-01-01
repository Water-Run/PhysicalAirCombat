// SPDX-License-Identifier: GPL-3.0-or-later
// One tank definition for the flight model, the feed system, the drain walls
// and the wing bending. Every type holds its usable fuel in its wing box and
// body. tests/test_tank_tables.py and tools/tank_bays.py compare the volumes
// with the skin, the cabin, the engines and the wheel wells.
#include <aircombat/flex.hpp>
#include <aircombat/flight.hpp>
#include <aircombat/structure.hpp>

#include <algorithm>
#include <array>
#include <cmath>
#include <filesystem>
#include <iostream>
#include <stdexcept>
#include <string>
#include <utility>
#include <vector>

using namespace aircombat;
namespace {
constexpr double litre=.001;

void check(bool ok,const std::string& what){
    if(!ok)throw std::runtime_error(what);
}
double volume(Vec half){return 8.*half.x*half.y*half.z;}
struct Bay {double volume=0.;Vec center{};};
// Integral of the wing box between two spars on the right side.
Bay wing_bay(const Airframe& spec,const FuelBay& box){
    Bay out;
    constexpr int steps=2000;
    const double dx=(box.outer-box.inner)/steps;
    for(int i=0;i<steps;++i){
        const auto rib=spec.plan.at(box.inner+(i+.5)*dx);
        const double part=dx*(box.back-box.front)*rib.chord()*rib.depth*box.depth;
        out.volume+=part;
        out.center+=rib.point(1,.5*(box.front+box.back))*part;
    }
    out.center*=1./out.volume;
    return out;
}
bool in_wing(const Airframe& spec,const FuelBay& box,Vec p){
    const double x=std::abs(p.x);
    if(x<box.inner || x>box.outer)return false;
    const auto rib=spec.plan.at(x);
    const double u=(p.z-rib.leading)/rib.chord();
    return u>=box.front && u<=box.back && std::abs(p.y-rib.height)<=.5*rib.depth*box.depth+1.e-6;
}
bool in_cells(const FuelTanks& tanks,Vec p){
    return std::ranges::any_of(tanks.cells(),[&](const FuelCell& c){
        const auto d=p-c.center;
        return std::abs(d.x)<=c.half.x+1.e-6 && std::abs(d.y)<=c.half.y+1.e-6 && std::abs(d.z)<=c.half.z+1.e-6;
    });
}
bool in_tank(const Airframe& spec,const FuelTanks& tanks,int tank,Vec p){
    if(tank<2 && (p.x>0.)!=(tank==1))return false;
    if(tank==2 && in_cells(tanks,p))return true;
    return std::ranges::any_of(tanks.bays(),[&](const FuelBay& b){return b.tank==(tank==2?2:0) && in_wing(spec,b,p);});
}

void geometry(const Airframe& spec){
    const auto& tanks=fuel_tanks(spec);
    const std::string id(spec.id);
    check(std::abs(tanks.tank[0].share-tanks.tank[1].share)<1.e-9,id+" wing tanks differ");
    std::array<Bay,3> bay;
    const auto bays=tanks.bays();
    for(std::size_t i=0;i<bays.size();++i){
        const auto& box=bays[i];
        check(box.inner>=spec.plan.ribs[0].span-1.e-4 && box.outer<=spec.plan.ribs[spec.plan.count-1].span+1.e-4 &&
              box.front>0. && box.back<spec.plan.hinge && box.depth<=.92,id+" fuel outside the wing box");
        for(std::size_t j=0;j<i;++j)
            check(box.inner>=bays[j].outer-1.e-4 || box.outer<=bays[j].inner+1.e-4 ||
                  box.front>=bays[j].back-1.e-4 || box.back<=bays[j].front+1.e-4,id+" wing bays overlap");
        const auto part=wing_bay(spec,box);
        for(int side=0;side<2;++side){
            auto& b=bay[box.tank==2?2:side];
            b.volume+=part.volume;
            b.center+=Vec{side?part.center.x:-part.center.x,part.center.y,part.center.z}*part.volume;
        }
    }
    auto& body=bay[2];
    const auto cells=tanks.cells();
    for(std::size_t i=0;i<cells.size();++i){
        const auto& c=cells[i];
        body.volume+=volume(c.half);
        body.center+=c.center*volume(c.half);
        for(std::size_t j=0;j<i;++j){
            const auto d=cells[j].center-c.center;
            const auto h=cells[j].half+c.half;
            check(std::abs(d.x)>h.x-1.e-4 || std::abs(d.y)>h.y-1.e-4 || std::abs(d.z)>h.z-1.e-4,
                  id+" body cells overlap");
        }
    }
    for(auto& b:bay)if(b.volume>0.)b.center*=1./b.volume;
    double shares=0.,held=0.;
    for(int i=0;i<3;++i){
        const auto& t=tanks.tank[i];
        shares+=t.share;held+=bay[i].volume;
        const double needed=t.share*spec.fuel_capacity_kg/fuel_density_kg_m3;
        check((t.share>0.)==(bay[i].volume>0.),id+" tank "+std::to_string(i)+" has a share without a volume");
        // Midpoint quadrature here is independent of the piecewise exact integral in the generator.
        check(bay[i].volume+1.e-6*needed>=needed,id+" tank "+std::to_string(i)+" is smaller than its fuel");
        check(t.share==0. || (bay[i].center-t.center).length()<.005,id+" tank "+std::to_string(i)+" centre is not its volume");
        // The pump stands in the liquid it draws from.
        if(t.share==0.)continue;
        if(const auto* unit=installation(spec.id,"tank"+std::to_string(i+1)))
            check((unit->center-t.pump).length()<1.e-9 && (unit->half-t.bay).length()<1.e-9,id+" drawn pump bay differs");
        int inside=0,all=0;
        for(int x=-4;x<=4;++x)for(int y=-4;y<=4;++y)for(int z=-4;z<=4;++z){
            ++all;
            inside+=in_tank(spec,tanks,i,t.pump+Vec{x*.24*t.bay.x,y*.24*t.bay.y,z*.24*t.bay.z});
        }
        std::cout<<"  tank "<<i<<" "<<bay[i].volume/litre<<" l for "<<needed/litre<<" l of fuel, pump bay "
                 <<100*inside/all<<" % inside\n";
        check(inside>=.9*all,id+" pump bay "+std::to_string(i)+" is outside its tank");
    }
    check(std::abs(shares-1.)<1.e-9,id+" tank shares do not add to the rated fuel");
    check(held*fuel_density_kg_m3>=spec.fuel_capacity_kg*(1.-1.e-6),id+" usable fuel exceeds the tanks");
}

// Batteries, pumps and radios do not stand in the fuel.
void equipment(const Airframe& spec){
    const auto& tanks=fuel_tanks(spec);
    for(const char* key:{"radar","irst","battery","power","hydraulic1","hydraulic2",
                         "generator1","generator2","generator3","generator4"}){
        const auto* unit=installation(spec.id,key);
        if(!unit)continue;
        bool wet=false;
        for(int x=-2;x<=2;++x)for(int y=-2;y<=2;++y)for(int z=-2;z<=2;++z)for(int i=0;i<3;++i)
            wet|=in_tank(spec,tanks,i,unit->center+Vec{x*.48*unit->half.x,y*.48*unit->half.y,z*.48*unit->half.z});
        check(!wet,std::string(spec.id)+" "+key+" stands inside a tank");
    }
}

// Reconstruct how much of each irregular body lies under the plane used
// for both inspection and leakage. Fore-aft distances start at each frame.
void liquid(const Airframe& spec){
    const auto cells=fuel_tanks(spec).cells();
    if(cells.empty())return;
    for(Vec down:{Vec{0.,-1.,0.},Vec{0.,1.,0.},Vec{.6,-.8,0.},Vec{-.6,-.8,0.},Vec{.48,-.64,.6}}){
        for(double fraction:{.01,.25,.5,.75,.99}){
            const auto level=body_fuel_level(cells,down,fraction);
            double total=0.,held=0.;
            for(const auto& cell:cells){
                const double local=level-down.x*cell.center.x-down.y*cell.center.y;
                total+=volume(cell.half);
                held+=volume(cell.half)*tank_level_at(down,cell.half,down*local);
            }
            check(std::abs(held/total-fraction)<.0001,std::string(spec.id)+" body surface volume");
        }
    }
}

// Every reader has to see the same capacity and centre.
void readers(const Airframe& spec){
    set_physics_hz(120);
    const auto& tanks=fuel_tanks(spec);
    const std::string id(spec.id);
    Start start;
    start.aircraft=id;start.fuel=1.;start.altitude_m=4000.;start.tas_mps=spec.reference_speed;
    const Dynamics fdm("data/fdm",start);
    for(int i=0;i<3;++i){
        const auto& t=tanks.tank[i];
        const double kg=t.share*spec.fuel_capacity_kg;
        check(std::abs(fdm.state().tanks_kg[i]-kg)<=1.e-6*std::max(1.,kg),id+" flight model tank mass");
        if(t.share>0.)check((fdm.tank_position(i)-t.center).length()<1.e-6,id+" flight model tank position");
    }
    check(std::abs(ElasticAirframe::tank_arm(spec)-std::max(0.,tanks.tank[1].center.x-spec.plan.ribs[0].span))<1.e-9,
          id+" wing bending uses another tank arm");
    const auto cmd=Systems::initial(start);
    for(int i=0;i<3;++i)if(tanks.tank[i].share>0.){
        // A tank that rotates about the origin feels its own acceleration.
        auto turning=fdm.state();
        turning.p_rad_s=turning.q_rad_s=turning.r_rad_s=0.;
        turning.acceleration={};turning.wow=false;turning.nz=1.;
        turning.angular_accel={.8,0.,0.};
        Systems sys(start);
        for(int k=0;k<120*8;++k)sys.update(turning,cmd,{});
        const auto expected=-(Vec{0.,gravity,0.}+turning.angular_accel.cross(tanks.tank[i].center))*(1./gravity);
        check((sys.state().tanks[i].apparent-expected).length()<1.e-6,id+" feed system tank position");
        // With half the rated load the surface is level with the middle of a
        // bay. This holds only if the feed system divides by the same capacity.
        auto level=turning;
        level.angular_accel={};
        level.tanks_kg[i]=.5*tanks.tank[i].share*spec.fuel_capacity_kg;
        const auto flow=[&](double y){
            DamageEffects cut;
            cut.apertures.push_back({i,{0.,y,0.},1.e-4,tanks.tank[i].center,{.5,.2,.5}});
            Systems feed(start);
            for(int k=0;k<120*8;++k)feed.update(level,cmd,cut);
            return feed.state().tanks[i].outflow_kg_s;
        };
        check(flow(.002)==0. && flow(-.002)>0.,id+" feed system capacity");
    }
}

// Fuel leaves only through an engine or a hole.
void balance(const Airframe& spec){
    set_physics_hz(120);
    const auto& tanks=fuel_tanks(spec);
    const std::string id(spec.id);
    Start start;
    start.aircraft=id;start.fuel=1.;start.altitude_m=4000.;start.tas_mps=spec.reference_speed;
    Dynamics fdm("data/fdm",start);
    Systems sys(start);
    const auto cmd=Systems::initial(start);
    Structure hull(spec);
    const bool heavy=spec.role!=Role::fighter,wing=tanks.tank[0].share>0.;
    if(wing){
        const auto& box=*std::ranges::find(tanks.bays(),0,&FuelBay::tank);
        const double seam=spec.plan.ribs[spec.plan.division].span;
        const double x=box.inner<seam?.5*(box.inner+std::min(box.outer,seam)):.5*(box.inner+box.outer);
        const auto rib=spec.plan.at(x);
        for(int n=0;n<6;++n)
            hull.crush(box.inner<seam?RootL:WingL,rib.point(0,.5*(box.front+box.back),-1.),{0.,9.,0.},.3,heavy?4.e5:6.e4);
    }else{
        const auto& t=tanks.tank[2];
        for(int n=0;n<6;++n)hull.crush(Keel,t.pump-Vec{0.,t.bay.y,0.},{0.,9.,0.},.3,heavy?4.e5:6.e4);
    }
    hull.update(fdm.state(),{},{});
    const auto cut=hull.effects();
    check(!cut.apertures.empty(),id+" torn wall did not open a tank");
    for(const auto& hole:cut.apertures)
        check(in_tank(spec,tanks,hole.tank,hole.bay_center),id+" opening is away from its tank");
    const auto& s=fdm.state();
    const auto first=s.tanks_kg;
    const double rest=s.mass_kg-s.fuel_kg;
    double burned=0.,leaked=0.;
    std::array<double,3> drained{};
    for(int k=0;k<120*6;++k){
        const auto before=s.tanks_kg;
        const auto& control=sys.update(s,cmd,cut);
        for(int i=0;i<3;++i){
            const double kg=std::min(before[i],control.leak_kg_s[i]*fixed_dt);
            leaked+=kg;drained[i]+=kg;
        }
        fdm.step(control,0.);
        for(int e=0;e<spec.engine_count;++e)burned+=s.engines[e].fuel_kg_h/3600.*fixed_dt;
        check(std::abs(s.tanks_kg[0]+s.tanks_kg[1]+s.tanks_kg[2]-s.fuel_kg)<1.e-6*s.mass_kg,id+" tanks and total differ");
        check(std::abs(s.mass_kg-s.fuel_kg-rest)<1.e-6*s.mass_kg,id+" fuel mass left the aircraft mass");
    }
    const double gone=first[0]+first[1]+first[2]-s.fuel_kg;
    std::cout<<"  lost "<<gone<<" kg, holes "<<leaked<<" kg, engines "<<burned<<" kg\n";
    check(leaked>1. && drained[1]==0. && (!wing || drained[2]==0. || drained[0]>0.),id+" leak from the wrong tank");
    check(std::abs(gone-leaked-burned)<.02*burned+1.e-6*first[2],id+" fuel mass is not conserved");
}

// The mass centre follows the fuel from full to empty in the feed order.
void travel(const Airframe& spec){
    const auto& tanks=fuel_tanks(spec);
    const std::string id(spec.id);
    for(double part:{1.,.75,.4,.1,0.}){
        const auto level=tanks.fill(part);
        double sum=0.;
        for(int i=0;i<3;++i){
            check(level[i]>=0. && level[i]<=1.,id+" fill outside its range");
            sum+=level[i]*tanks.tank[i].share;
            for(int j=0;j<3;++j)if(tanks.tank[i].order<tanks.tank[j].order)
                check(level[i]==0. || level[j]>1.-1.e-9,id+" first tank holds fuel that the last tank needs");
        }
        check(std::abs(sum-part)<1.e-9,id+" part load does not add up");
        std::cout<<"  fuel "<<part<<": centre "<<loaded_center(spec,part*spec.fuel_capacity_kg)<<" m, nose share "
                 <<spec.nose_load(loaded_center(spec,part*spec.fuel_capacity_kg))<<"\n";
    }
}
}

int main(int argc,char** argv){
    try{
        if(argc>1)std::filesystem::current_path(argv[1]);
        std::vector<std::string> fleet;
        for(const auto& entry:std::filesystem::directory_iterator("data/fdm/aircraft"))
            if(entry.is_directory())fleet.push_back(entry.path().filename().string());
        std::ranges::sort(fleet);
        for(const auto& id:fleet){
            const auto& spec=airframe(id);
            std::cout<<id<<'\n';
            geometry(spec);equipment(spec);liquid(spec);travel(spec);readers(spec);
            // The tanks of a type without a mesh have no wall to open.
            if(installation(spec.id,"tank3") || installation(spec.id,"tank1"))balance(spec);
        }
        std::cout<<fleet.size()<<" checked\n";
    }catch(const std::exception& e){
        std::cerr<<"FAILED "<<e.what()<<'\n';
        return 1;
    }
}
