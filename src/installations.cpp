// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/structure.hpp>
#include <algorithm>
#include <cmath>
#include <random>
#include <numbers>
#include <stdexcept>
#include <string>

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

TankAperture wet_wall(Vec center,Vec half,int tank,const Structure::Opening& cut,unsigned walls=~0u){
    const auto d=cut.center-center;
    const double h[]{half.x,half.y,half.z};
    const double p[]{d.x,d.y,d.z};
    TankAperture result{tank,{},0.};
    // Project the local spherical opening onto each face. The same torn
    // material cannot be charged twice where faces meet at a corner.
    for(int i=0;i<3;++i){
        const double gap=std::abs(p[i])-h[i];
        if(std::abs(gap)>=cut.radius || !(walls>>(2*i+(p[i]>0.)) & 1u))continue;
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
#include "aircraft/tanks.inc"
}
std::span<const FuelCell> FuelTanks::cells() const {
    return {aircombat::cells+first,std::size_t(count)};
}
std::span<const FuelBay> FuelTanks::bays() const {
    return {aircombat::bays+first_bay,std::size_t(bay_count)};
}
std::array<double,3> FuelTanks::fill(double fraction) const {
    fraction=saturate(fraction);
    std::array<double,3> level{};
    double left=fraction;
    for(int order=3;order>0;--order){
        double room=0.;
        for(const auto& t:tank)if(t.order==order)room+=t.share;
        if(room<=0.)continue;
        const double used=std::min(left,room);
        for(int i=0;i<3;++i)if(tank[i].order==order && tank[i].share>0.)level[i]=saturate(used/room);
        left-=used;
    }
    return level;
}
const FuelTanks& fuel_tanks(const Airframe& spec){
    for(const auto& entry:layouts)if(entry.model==spec.id)return entry;
    throw std::invalid_argument("Missing fuel tanks: "+std::string(spec.id));
}
std::array<double,3> fuel_load(const Airframe& spec,double fuel_kg){
    const auto& tanks=fuel_tanks(spec);
    const auto& t=tanks.tank;
    const auto level=tanks.fill(fuel_kg/spec.fuel_capacity_kg);
    std::array<double,3> kg;
    for(int i=0;i<3;++i)kg[i]=level[i]*t[i].share*spec.fuel_capacity_kg;
    return kg;
}
double loaded_center(const Airframe& spec,double fuel_kg){
    const auto& tanks=fuel_tanks(spec);
    const auto kg=fuel_load(spec,fuel_kg);
    double moment=spec.dry_mass*spec.mass_x_m;
    for(int i=0;i<3;++i)moment+=kg[i]*tanks.tank[i].center.z;
    return moment/(spec.dry_mass+fuel_kg);
}
const Installation* installation(std::string_view aircraft,std::string_view name){
    for(const auto& i:catalog)if(i.model==aircraft && i.key==name)return &i;
    return nullptr;
}

void Structure::outfit(){
    for(const auto& i:catalog)if(spec_.id==i.model)equipment_.push_back({&i});
    fit_hydraulics();
}

// The aircraft data provides ribs, hinge travel and some valve positions,
// not survey data for the tubing. Fit two separated longitudinal runs,
// each feeding its own wing behind the box and ahead of the hinge. In
// motion each span still follows the same material map as the skin.
void Structure::fit_hydraulics(){
    const auto& plan=spec_.plan;
    if(plan.count<2 || plan.division<=0 || plan.division>=plan.count)return;
    const auto& keel=parts_[Keel];
    const auto& tail=parts_[Tail];
    const double root=plan.ribs[0].span,seam=plan.ribs[plan.division].span;
    const double tip=plan.ribs[plan.count-1].span;
    const double end=std::lerp(seam,plan.aileron_end_m>seam?std::min(tip,plan.aileron_end_m):tip,.58);
    // Constant design flow velocity, matching the installed pump scaling.
    const double bore=.0052*std::sqrt(hydraulic_scale(spec_));
    for(int side=0;side<2;++side){
        auto add=[&](int parent,Vec a,Vec b){
            if((b-a).squared()>1.e-10)
                hydraulic_runs_.push_back({side,parent,a,b,bore,.00042+.083*bore});
        };
        const auto aft=[&](double span){return plan.at(span).point(side,plan.hinge-.058,-.44);};
        const auto* valve=installation(spec_.id,side?"hydraulic2":"hydraulic1");
        const double sign=side?1.:-1.;
        const auto join=valve?valve->center:aft(root);
        const double x=sign*.46*std::min(root,keel.half.x);
        const Vec trunk{x,keel.center.y-.48*keel.half.y,join.z};
        const Vec joint{x,tail.center.y-.48*tail.half.y,tail.center.z-tail.half.z};
        const Vec boundary{sign*root,join.y,join.z};
        add(Keel,trunk,boundary);
        add(RootL+side,boundary,join);
        add(Keel,trunk,joint);
        add(Tail,joint,{x,tail.center.y-.41*tail.half.y,tail.center.z+.56*tail.half.z});
        double station=std::clamp(std::abs(join.x),root,seam);
        add(RootL+side,join,aft(station));
        // Split at both taper changes and the flex solver's stations.
        // A long line cannot cut across a bent wing as a rigid chord.
        for(int i=1;i<plan.count && station<end;++i){
            const double next=std::min(plan.ribs[i].span,end);
            if(next<=station)continue;
            const bool outer=next>seam;
            const int id=(outer?WingL:RootL)+side;
            for(int j=1;j<ring_count-1;++j){
                const auto x=std::lerp(outer?seam:root,outer?tip:seam,j/double(ring_count-1));
                if(x>station && x<next){add(id,aft(station),aft(x));station=x;}
            }
            add(id,aft(station),aft(next));
            station=next;
        }
    }
}

// A contact is a finite patch. Its centre can miss the tube axis yet
// tear a wall. Test the swept material position before sharing local work.
// A bend may hit two adjacent segments; count only one patch per circuit.
double Structure::damage_lines(int id,Vec hit,double radius,double work,double weights){
    if(id!=Keel && id!=Tail && (id<RootL || id>WingR))return weights;
    struct Patch {Vec point;double area{},share{},radius{},wall{};};
    std::array<Patch,2> patch{};
    constexpr auto pi=std::numbers::pi;
    const double contact=pi*radius*radius;
    for(const auto& run:hydraulic_runs_)if(run.carrier==id){
        const Vec a=material_point(id,run.start),v=material_point(id,run.end)-a;
        const double u=saturate((hit-a).dot(v)/std::max(1.e-12,v.squared()));
        const double distance=(hit-a-v*u).length();
        const double gap=distance-(run.radius+.5*run.wall);
        if(std::abs(gap)>=radius)continue;
        const double width=std::sqrt(radius*radius-gap*gap);
        const double overlap=std::min(pi*width*width,4.*width*(run.radius+run.wall));
        auto& p=patch[run.circuit];
        if(overlap>p.area)p={run.start+(run.end-run.start)*u,overlap,overlap/contact,run.radius,run.wall};
    }
    weights+=patch[0].share+patch[1].share;
    // Equivalent metallic line stock follows the fuselage alloy, even in
    // a composite wing. A parabolic work density across the contact has
    // twice the mean at its centre. Only the portion above fracture opens.
    const auto metal=section_material(spec_,Keel);
    for(int i=0;i<2;++i){
        const auto& p=patch[i];
        if(p.area<=0. || p.share<=0.)continue;
        const double assigned=.28*work*p.share/weights;
        const double cost=metal.specific_work()*metal.density*p.wall;
        const double area=p.area*saturate(1.-cost*p.area/(2.*assigned));
        if(area<=0.)continue;
        Opening next{p.point,std::min(p.radius,std::sqrt(area/pi))};
        auto& tears=line_tears_[i];
        const auto found=std::find_if(tears.begin(),tears.end(),[&](const Opening& old){
            const double reach=old.radius+next.radius;
            return (old.center-next.center).squared()<reach*reach;
        });
        // Re-contacting an open cut does not duplicate its area.
        if(found==tears.end())tears.push_back(next);
        else if(next.radius>found->radius)*found=next;
        double total=0.;
        for(const auto& tear:tears)total+=tear.radius*tear.radius;
        if(total>=p.radius*p.radius)tears.assign(1,{next.center,p.radius});
    }
    return weights;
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
    denominator=damage_lines(id,hit,radius,work,denominator);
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

// The body tank fills its cells in the hull and, on a wing with a centre
// tank, the root bays of the wing box. Each cell keeps its own level.
void Structure::route_body_tank(){
    const auto& tanks=fuel_tanks(spec_);
    for(const auto& bay:tanks.bays())if(bay.tank==2)for(int side=0;side<2;++side)
        if(!parts_[RootL+side].detached)route_wet_box(side,bay);
    for(const auto& cell:tanks.cells()){
        if(parts_[cell.carrier].detached)continue;
        for(const auto& cut:openings_[cell.carrier]){
            auto port=wet_wall(cell.center,cell.half,2,cut,cell.walls);
            if(port.area_m2<=0.)continue;
            port.bay_center=cell.center;
            port.bay_half=cell.half;
            port.connected=true;
            effects_.apertures.push_back(port);
        }
    }
}

void Structure::route_equipment(){
    if(!terminal_){
        // The pump sees a single equivalent feed section. A detached
        // carrier leaves an open end at its last connected neighbour.
        auto& area=effects_.hydraulic_opening_m2;
        for(int i=0;i<2;++i)for(const auto& cut:line_tears_[i])
            area[i]+=std::numbers::pi*cut.radius*cut.radius;
        for(const auto& run:hydraulic_runs_){
            auto& a=area[run.circuit];
            a=parts_[run.carrier].detached?run.section():std::min(a,run.section());
        }
    }
    for(const auto& unit:equipment_){
        const auto& fit=*unit.fit;
        const double h=terminal_||parts_[fit.carrier].detached?0.:unit.health;
        const auto name=fit.key;
        if(name=="radar")effects_.radar_health=h;
        else if(name=="irst")effects_.infrared_health=h;
        else if(name=="battery")effects_.battery_health=h;
        else if(name=="power")effects_.distribution=h;
        else if(name.starts_with("hydraulic"))effects_.hydro_health[name.back()-'1']*=h;
        else if(name.starts_with("generator")){
            for(int i=0;i<spec_.engine_count;++i)if(engine_part(i)==fit.carrier)
                effects_.generator_health[i]=h;
        }
        else if(name.starts_with("tank")){
            const int tank=name.back()-'1';
            effects_.fuel_path[tank]=h;
            // Feed hardware and an open wall fail independently. The
            // lumped structural leak is only for airframes without a fit.
            effects_.leak_kg_s[tank]=0.;
            if(terminal_)continue;
            if(tank==2){
                route_body_tank();
                continue;
            }
            if(parts_[fit.carrier].detached)continue;
            const auto old=effects_.apertures.size();
            for(const auto& bay:fuel_tanks(spec_).bays())if(bay.tank==0)route_wet_box(tank,bay);
            if(effects_.apertures.size()>old)continue;
            for(const auto& cut:openings_[fit.carrier]){
                auto port=wet_wall(fit.center,fit.half,tank,cut);
                if(port.area_m2>0.)effects_.apertures.push_back(port);
            }
        }
    }
}
} // namespace aircombat
