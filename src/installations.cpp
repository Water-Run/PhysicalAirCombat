// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/structure.hpp>
#include <algorithm>
#include <cmath>
#include <random>

namespace aircombat {
namespace {
constexpr Installation catalog[]={
#include "aircraft/installations.inc"
};
}
const Installation* installation(std::string_view aircraft,std::string_view name){
    for(const auto& i:catalog)if(i.model==aircraft && i.key==name)return &i;
    return nullptr;
}

void Structure::outfit(){
    for(const auto& i:catalog)if(spec_.id==i.model)equipment_.push_back({&i});
}
void Structure::reliability(unsigned seed,int mode) {
    const double exposure_per_hour[]={0.,.000044,.92,24.};
    hazard_rate_=exposure_per_hour[std::clamp(mode,0,3)]/3600.;
    std::mt19937 gen(seed);
    for(auto& unit:equipment_){
        const double draw=(double(gen())+.5)/4294967296.;
        unit.threshold=-std::log(draw);
    }
}
void Structure::damage_equipment(int id,Vec hit,double radius,double work){
    if(work<1.)return;
    const auto& part=parts_[id];
    const auto matter=section_material(spec_,id);
    // Nearby installations share a bounded fraction of the local plastic
    // work. Their mass is included in their parent, not added a second time.
    double denominator=1.;
    auto weight=[&](const Installation& item){
        const auto d=hit-material_point(id,item.center);
        const Vec gap{std::max(0.,std::abs(d.x)-item.half.x),std::max(0.,std::abs(d.y)-item.half.y),
                      std::max(0.,std::abs(d.z)-item.half.z)};
        const double range=radius+std::min(.13,item.half.length()*.36);
        return 1./std::pow(1.+gap.squared()/(range*range),2.);
    };
    for(const auto& item:equipment_)if(item.fit->carrier==id)denominator+=weight(*item.fit);
    for(auto& item:equipment_)if(item.fit->carrier==id){
        const auto& fit=*item.fit;
        const auto h=fit.half;
        const double mass=std::max(.8,std::min(part.mass*.22,8.*h.x*h.y*h.z*485.));
        const double ductile=fit.key.starts_with("tank")?.24:fit.key.starts_with("hydraulic")?.63:.45;
        item.health=saturate(item.health-.28*work*weight(fit)/
            (denominator*mass*matter.specific_work()*ductile));
    }
}
void Structure::age_equipment(const FlightState& f) {
    for(auto& item:equipment_){
        const auto& mount=parts_[item.fit->carrier];
        if(mount.detached){item.health=0.;continue;}
        if(item.health<=0.)continue;
        const double stress=std::min(4.,mount.stress);
        const double over=std::max(0.,std::abs(f.nz)-spec_.limit_g);
        item.health=saturate(item.health-fixed_dt*(.064*mount.fire*mount.fire+
             .018*std::max(0.,stress-1.)+.004*over));
        if(hazard_rate_<=0.)continue;
        const double severity=1.+stress*stress+5.*mount.fatigue+12.*mount.fire+over*over;
        item.exposure+=fixed_dt*hazard_rate_*severity;
        if(item.exposure>=item.threshold)item.health=0.;
    }
}

void Structure::route_equipment(){
    for(const auto& unit:equipment_){
        const auto& fit=*unit.fit;
        const double h=terminal_||parts_[fit.carrier].detached?0.:unit.health;
        const auto name=fit.key;
        if(name=="radar")effects_.radar_health=h;
        else if(name=="irst")effects_.infrared_health=h;
        else if(name=="battery")effects_.battery_health=h;
        else if(name=="power")effects_.distribution=h;
        else if(name.starts_with("hydraulic"))effects_.hydro_health[name.back()-'1']*=h;
        else if(name.starts_with("generator"))effects_.generator_health[name.back()-'1']=h;
        else if(name.starts_with("tank")){
            const int tank=name.back()-'1';
            effects_.fuel_path[tank]=h;
            effects_.leak_kg_s[tank]+=4.15*(1.-h)*(1.-h);
        }
    }
}
} // namespace aircombat
