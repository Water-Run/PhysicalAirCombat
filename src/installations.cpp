// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/structure.hpp>
#include <algorithm>
#include <cmath>
#include <random>
#include <numbers>

namespace aircombat {
namespace {
// Integral of a circular tear clipped by a rectangular wall. This is a
// shared portion of the removed sheet, not an additional work or mass sink.
double quadrant(double x,double y,double radius){
    const double a=std::min(radius,std::abs(x));
    const double b=std::min(radius,std::abs(y));
    const double r2=radius*radius;
    const double flat=std::min(a,std::sqrt(std::max(0.,r2-b*b)));
    const auto area=[&](double p){
        return .5*(p*std::sqrt(std::max(0.,r2-p*p))+r2*std::asin(p/radius));
    };
    return std::copysign(flat*b+area(a)-area(flat),x*y);
}

TankAperture wet_wall(const Installation& fit,int tank,const Structure::Opening& cut){
    const auto d=cut.center-fit.center;
    const auto half=fit.half;
    const double h[]{half.x,half.y,half.z};
    const double p[]{d.x,d.y,d.z};
    TankAperture result{tank,{},0.};
    // Project the local spherical opening onto each face. The same torn
    // material cannot be charged twice where faces meet at a corner.
    for(int i=0;i<3;++i){
        const double gap=std::abs(p[i])-h[i];
        if(std::abs(gap)>=cut.radius)continue;
        const double r=std::sqrt(cut.radius*cut.radius-gap*gap);
        const int j=(i+1)%3,k=(i+2)%3;
        if(std::abs(p[j])>=h[j]+r || std::abs(p[k])>=h[k]+r)continue;
        const double x0=-h[j]-p[j],x1=h[j]-p[j],y0=-h[k]-p[k],y1=h[k]-p[k];
        const double area=quadrant(x1,y1,r)-quadrant(x1,y0,r)-quadrant(x0,y1,r)+quadrant(x0,y0,r);
        if(area<=result.area_m2 || area<1.e-10)continue;
        // The pressure head is sampled at the centre of the clipped bounds.
        double point[3]{};
        point[i]=std::copysign(h[i],p[i]);
        for(int axis:{j,k})point[axis]=.5*(std::max(-h[axis],p[axis]-r)+std::min(h[axis],p[axis]+r));
        result.offset={point[0],point[1],point[2]};
        result.area_m2=std::min(area,std::numbers::pi*r*r);
    }
    return result;
}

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
void Structure::age_equipment(const FlightState&) {
    for(auto& item:equipment_){
        const auto& mount=parts_[item.fit->carrier];
        if(mount.detached){item.health=0.;continue;}
        if(item.health<=0.)continue;
        const double stress=std::min(4.,mount.stress);
        const double over=std::max(0.,mount.load_factor-1.);
        item.health=saturate(item.health-fixed_dt*(.064*mount.fire*mount.fire+
             .018*std::max(0.,stress-1.)));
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
            // Feed hardware and an open wall fail independently. The
            // lumped structural leak is only for airframes without a fit.
            effects_.leak_kg_s[tank]=0.;
            if(terminal_ || parts_[fit.carrier].detached)continue;
            if(tank<2 && spec_.plan.wet.outer>0.){
                const auto old=effects_.apertures.size();
                route_wet_box(tank);
                if(effects_.apertures.size()>old)continue;
            }
            for(const auto& cut:openings_[fit.carrier]){
                auto port=wet_wall(fit,tank,cut);
                if(port.area_m2>0.)effects_.apertures.push_back(port);
            }
        }
    }
}
} // namespace aircombat
