// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/bench.hpp>
#include <aircombat/engine_services.hpp>
#include <algorithm>
#include <cmath>
#include <filesystem>
#include <iostream>
#include <set>
#include <stdexcept>
#include <string>

using namespace aircombat;
namespace {
void require(bool good,const std::string& why){if(!good)throw std::runtime_error(why);}

void cooling(){
    const rotor::Air ambient{};
    const double gas=905.;
    const auto still=rotor::exchange(910.,75.,0.,gas,ambient);
    const auto flow=rotor::exchange(910.,75.,8.,gas,ambient);
    const auto heavy=rotor::exchange(1820.,75.,8.,gas,ambient);
    require(flow.gas_w_k>0. && flow.gas_w_k<=8.*rotor::cold && still.gas_w_k==0.,"unbounded heat transport");
    const double fast=flow.step(gas,ambient.static_k,.1);
    require(fast<still.step(gas,ambient.static_k,.1) && fast<heavy.step(gas,ambient.static_k,.1),
            "ventilation or heat capacity has no effect");
    double k=gas;
    for(int i=0;i<100;++i)k=flow.step(k,ambient.static_k,.001);
    const auto lost=flow.capacity_j_k*(gas-k);
    const double heat=(gas-ambient.static_k)*flow.capacity_j_k*
        (-std::expm1(-.1*(flow.case_w_k+flow.gas_w_k)/flow.capacity_j_k));
    require(std::abs(k-fast)<1.e-8 && std::abs(lost-heat)<1.e-6,"metal heat account");
    const auto warm=flow.step(188.,ambient.static_k,100.);
    require(warm>188. && warm<=ambient.static_k,"colder casing not warmed by intake");
    std::cout<<"0.1 s cooling: still "<<still.step(gas,ambient.static_k,.1)
             <<" K, ventilated "<<fast<<" K, removed "<<lost<<" J\n";
}

double oil(int hz,double speed,double air_k){
    rotor::Air air;
    air.static_k=air_k;
    rotor::Lubrication pump;
    const double dt=1./hz;
    double error=0.,peak=0.;
    pump.step(1140.,15500000.,0.,air_k,air,false,0.);
    require(pump.pressure_pa==0.,"dry pump produced pressure");
    for(int i=0;i<hz*5;++i){
        const double before=pump.pressure_pa;
        pump.step(1140.,15500000.,speed,800.,air,true,dt);
        peak=std::max(peak,pump.gauge_psi());
        error+=std::abs((pump.pressure_pa-before)*pump.compliance+pump.returned_m3-pump.pumped_m3);
    }
    require(error<1.e-11 && peak<70.,"oil delivery volume or relief");
    const auto reading=pump.gauge_psi();
    for(int i=0;i<5*hz;++i)pump.step(1140.,15500000.,0.,800.,air,false,dt);
    require(pump.gauge_psi()<.1,"trapped pressure after stop");
    return reading;
}

struct Ignition {double first,spent,hot,discarded;};
Ignition ignite(const rotor::Design& d,int hz,double pressure,double command){
    const auto* map=cycle::map(d.fit.id);
    const rotor::Air air{rotor::standard_pa*pressure,288.15,0.,0.};
    const auto dry=d.fit.dry_n*pressure;
    const auto added=(d.fit.wet_n-d.fit.dry_n)*pressure;
    rotor::Augmentor header;
    double lit=-1.,spent=0.,hot=0.,discarded=0.;
    for(int j=0;j<7*hz;++j){
        const double lever=j<hz*4?command:0.;
        const double before=header.stored_kg;
        const double open=header.valve_kg_s;
        header.step(d,*map,air,lever,dry,dry,added,1./hz);
        if(lever>0.){
            require(header.metered_kg_s+1.e-10>=open && header.valve_kg_s+1.e-10>=header.metered_kg_s,
                    "metered mass not integrated between valve states");
            if(!j && header.valve_kg_s>0.)
                require(header.metered_kg_s<header.valve_kg_s,"spool opened instantaneously");
        }else require(!header.valve_kg_s,"shutoff left pilot pressure");
        const double in=header.metered_kg_s/hz;
        const double burn=header.burned_kg_s/hz;
        const double purge=header.purged_kg_s/hz;
        require(std::abs(before+in-burn-purge-header.stored_kg)<1.e-9,"augmenter mass not closed");
        require(burn>=0. && purge>=0. && header.stored_kg>=0. && header.fraction>=0. &&
                header.fraction<=lever+1.e-9,"augmenter bounds");
        if(header.fraction>0. && lit<0.)lit=(j+1.)/hz;
        if(!lever)require(in==0. && burn==0. && header.fraction==0.,"flame persisted through isolation");
        hot+=burn;spent+=in;discarded+=purge;
    }
    require(std::abs(spent-hot-discarded-header.stored_kg)<1.e-7,"wet fuel counted twice");
    return {lit,spent,hot,discarded};
}

void fuel(){
    std::set<std::string_view> checked;
    int count=0;
    for(auto id:airframe_ids())for(int i=0;i<airframe(id).engine_count;++i){
        const auto& motor=airframe(id).units[i];
        if(!checked.insert(motor.id).second)continue;
        const auto* d=rotor::design(motor.id);
        if(!d)continue;
        const auto normal=ignite(*d,540,1.,1.);
        const auto starved=ignite(*d,120,1.,0.);
        require(starved.spent==0. && starved.first<0.,"dry ring burned fuel");
        if(!motor.augmented){
            require(normal.first<0. && normal.spent==0.,"reheat on dry engine");
            continue;
        }
        ++count;
        const auto thin=ignite(*d,540,.55,1.);
        const auto partial=ignite(*d,540,1.,.5);
        const auto vacuum=ignite(*d,540,.005,1.);
        std::cout<<motor.id<<" light-up sea "<<normal.first<<" s, thin "<<thin.first
                 <<" s, partial "<<partial.first<<" s, debit "<<normal.spent<<" kg burn "
                 <<normal.hot<<" kg purge "<<normal.discarded<<" kg\n";
        require(normal.first>0. && normal.hot>0.,std::string(motor.id)+" no reheat at design point");
        require(thin.first<0. || thin.first>normal.first,"header insensitive to metering rate");
        require(partial.first<0. || partial.first>normal.first,"partial demand lit earlier");
        require(vacuum.hot==0. && vacuum.first<0.,"flame held in near vacuum");
        for(int hz:{30,120,720}){
            const auto result=ignite(*d,hz,1.,1.);
            require(std::abs(result.first-normal.first)<2./hz &&
                    std::abs(result.spent-normal.spent)<1.e-6,"reheat depends on clock");
        }
    }
    require(count>0,"no augmenters checked");
    std::cout<<count<<" augmented engines, "<<checked.size()<<" designs checked\n";
}

double rundown(const std::string& id,int hz,double speed){
    set_physics_hz(hz);
    Start start;
    start.aircraft=id;start.hot=start.airborne=true;start.fuel=.75;
    start.starting_power=.89;start.tas_mps=144.;start.altitude_m=1400.;
    Dynamics rig("data/fdm",start);
    auto f=rig.state();
    Actuators cfg;
    cfg.engines[0].cutoff=true;
    const auto before=f.tanks_kg;
    const auto initial=f.engines[0];
    const double density=f.static_pressure_pa/(287.05*(273.15+f.static_air_c));
    for(int i=0;i<hz*4;++i){
        rig.residual_engine(0,f,cfg,{0.,0.,-speed},density);
        const auto& motor=f.engines[0];
        require(std::isfinite(motor.n2+motor.oil_psi+motor.egt_c) && motor.oil_psi>=0.,id+" unbounded coast");
        require(f.tanks_kg==before && motor.fuel_kg_h==0.,id+" isolated engine drew fuel");
    }
    const auto& e=f.engines[0];
    std::cout<<id<<" "<<hz<<" Hz "<<speed<<" m/s N2 "<<initial.n2<<" -> "<<e.n2
             <<" exhaust "<<initial.egt_c<<" -> "<<e.egt_c<<" C oil "<<e.oil_psi<<" psi\n";
    require(e.n2>=0. && e.egt_c<initial.egt_c && e.egt_c>f.static_air_c+1. && !e.afterburner,
            id+" exhaust did not cool towards inlet air from a hot casing");
    return e.n2;
}
}

int main(int argc,char** argv){
    try{
        if(argc>1)std::filesystem::current_path(argv[1]);
        cooling();
        const auto high=oil(540,.92,288.);
        const auto low=oil(540,.24,288.);
        const auto warm=oil(540,.24,315.);
        require(high>low && low>warm && warm>0.,"oil pressure insensitive to speed or viscosity");
        for(int hz:{30,120,720})require(std::abs(oil(hz,.24,315.)-warm)<.003,"gallery pressure timing");
        std::cout<<"oil driven "<<high<<" psi, partial "<<low<<" psi, warm "<<warm<<" psi\n";
        fuel();
        for(auto id:{"MiG-29A","J-7G","A340-313","An-22","C-130H","B-36J","Tu-95MS","SH-5"}){
            const double still=rundown(id,120,0.);
            const double wind=rundown(id,120,172.);
            const double fast=rundown(id,540,172.);
            if(!airframe(id).shafts())require(wind>still,id+std::string(" no windmill torque"));
            require(std::abs(fast-wind)<.8,"coast sensitive to step");
        }
    }catch(const std::exception& e){
        std::cerr<<e.what()<<'\n';
        return 1;
    }
}
