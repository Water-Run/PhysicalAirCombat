// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/weapon_effects.hpp>
#include <aircombat/water.hpp>
#include <algorithm>
#include <cmath>
#include <numbers>

namespace aircombat {
namespace {
constexpr double pi=std::numbers::pi;
// A local exposed sheet including a small allowance for the substructure.
// All thermal coefficients, capture areas and visual scales here are fits.
double capacity_per_area(double density){return std::max(1.,density)*.0016*850.;}
}

double ExhaustPatch::rise(double density)const{
    return area>0.?stored_j/(area*capacity_per_area(density)):0.;
}
void ExhaustPatch::cool(double density,double speed,double air_density,double seconds){
    if(stored_j<=0. || seconds<=0.)return;
    const double k=288.+rise(density);
    const double radiation=.8*5.67e-8*(k+288.)*(k*k+288.*288.);
    const double films=38.+12.*std::sqrt(std::max(0.,speed*air_density));
    const double loss=stored_j*-std::expm1(-seconds*(films+radiation)/capacity_per_area(density));
    stored_j-=loss;lost_j+=loss;
}
void ExhaustPatch::absorb(Vec site,double footprint,double joules,double density){
    if(joules<=0. || footprint<=0.)return;
    if(area>0. && (center-site).squared()>4.*std::max(area,footprint)/pi){
        // A moving source cannot carry a hot patch across an unheated gap.
        lost_j+=stored_j;stored_j=area=char_m2=0.;
    }
    center+=(site-center)*(joules/(stored_j+joules));
    area=std::max(area,footprint);
    const auto capacity=area*capacity_per_area(density);
    // Limit coupling as the skin approaches plume temperature. The
    // unretained share leaves with the cooling stream and the substrate.
    const double retained=std::max(0.,capacity*1030.-stored_j)*-std::expm1(-joules/(capacity*1030.));
    received_j+=joules;stored_j+=retained;lost_j+=joules-retained;
    const double excess=std::max(0.,stored_j-180.*capacity);
    char_m2=std::max(char_m2,area*-std::expm1(-excess/(390000.*area)));
}
void Structure::cool_exhaust(double speed,double air_density,double seconds){
    for(int i=0;i<part_count;++i){
        auto& patch=parts_[i].exhaust;
        if(patch.stored_j>0.)patch.cool(section_material(spec_,i).density,speed,air_density,seconds);
    }
}
void Structure::exhaust_heat(int id,Vec point,double area,double joules){
    auto& p=parts_.at(id);
    if(!p.active || p.detached || joules<=0.)return;
    // Recover the rest position for the deformation texture.
    Vec site=point;
    for(int i=0;i<3;++i)site+=point-material_point(id,site);
    p.exhaust.absorb(site,area,joules,section_material(spec_,id).density);
}

void Systems::ingest(int engine,double joules){
    if(joules<=0.)return;
    auto& gas=state_.exhaust.at(engine);
    gas.pending_j+=joules;
    gas.received_j+=joules;
}
void InletHeat::advance(double flow,double ambient_k,double seconds){
    if(seconds<=0. || (pending_j<=0. && rise_k<=0. && uneven<=0.))return;
    // A well mixed inlet volume and a faster hot streak. Filter the
    // temperature step before evaluating the existing compressor margin.
    const double hot=flow>0.?pending_j/(1005.*flow*seconds):0.;
    pending_j=0.;
    const double inlet=1030.*-std::expm1(-hot/1030.);
    const double variation=std::abs(inlet-rise_k);
    rise_k+=(inlet-rise_k)*-std::expm1(-seconds/.045);
    uneven+=((2.3*variation+.46*rise_k)/ambient_k-uneven)*-std::expm1(-seconds/.018);
    if(rise_k<1.e-7 && uneven<1.e-7)rise_k=uneven=0.;
}

double tracer_light(const Effector& shot){
    if(!shot.tracer || shot.type!=Weapon::gun || shot.age<=0.)return 0.;
    // The insert is an independent display fit. An ordinary slug cannot
    // become luminous solely because it is moving fast.
    const double size=gun_type(shot.gun).bore_mm/20.;
    const double t=shot.age/std::sqrt(size);
    return -std::expm1(-t/.009)*saturate((1.52-t)/.32);
}

Jet exhaust_jet(const Effector& o,const Air& air){
    Jet jet;
    if(o.motor<=0. || o.thrust_n<=0. || o.stopped_motor() || o.attached_to>=0)return jet;
    const double expansion=std::clamp(std::pow(101325./std::max(1000.,air.pressure_pa),.22),.93,1.88);
    const double radius=Avionics::body_radius(o.type);
    const double flow=std::sqrt(o.thrust_n/12000.);
    const double soot=motor_fit(o.type).smoke;
    const Vec axis=o.forward();
    const Vec slip=air.wind-o.vel;
    const Vec cross=slip-axis*slip.dot(axis);
    jet.axis=(-axis-o.vane_deflection+cross*(.48/store_exhaust_mps)).normalized();
    jet.depth=(1.18*flow+14.*radius*std::sqrt(o.motor))*(.78+.38*soot)*std::sqrt(expansion);
    jet.width=radius*(5.6+1.4*soot)*expansion*std::sqrt(o.motor);
    jet.particles=o.plume;
    // Exhaust ice can remain visible even with a low particulate yield.
    jet.mist=o.motor*saturate((-air.temperature_c-28.)/24.)*saturate((ice_saturation(air.temperature_c,air.humidity)-.78)*3.);
    jet.watts=.5*o.thrust_n*store_exhaust_mps;
    return jet;
}

namespace {
struct ReceiverPose {
    Structure& hull;
    const std::vector<SkinCell>& skin;
    Vec start;
    Frame frame;
    Systems* systems;
    const FlightState* flight;
};
// The centreline and eight samples of the mixing layer share one budget.
// Compare all bodies before committing a sample. A panel shadows anything
// behind it, including an intake or a second airframe.
JetReceipt trace_jet(std::span<const ReceiverPose> receivers,const Jet& jet,double seconds){
    JetReceipt out;
    if(seconds<=0. || jet.watts<=0. || jet.depth<=0.)return out;
    out.incident=jet.watts*seconds;
    const double reach=4.8*jet.depth;
    const Vec x=jet.axis.cross(std::abs(jet.axis.y)>.9?Vec{1,0,0}:Vec{0,1,0}).normalized();
    const Vec y=jet.axis.cross(x);
    for(int j=0;j<9;++j){
        const auto angle=.25*pi*j;
        const Vec lateral=j?x*std::cos(angle)+y*std::sin(angle):Vec{};
        const auto dir=(jet.axis+lateral*(.42*jet.width/jet.depth)).normalized();
        const double share=out.incident*(j?.09375:.25);
        const ReceiverPose* receiver=nullptr;
        int duct=-1;
        double nearest=reach,draw=0.;
        FlightSurface face;
        for(const auto& r:receivers){
            const Vec start=r.start+r.frame.body(lateral)*(.12*jet.width);
            const Vec ray=r.frame.body(dir);
            const auto hit=sweep_skin(r.skin,start,start+ray*nearest);
            if(hit.part>=0){
                nearest*=hit.fraction;
                duct=-1;face=hit;receiver=&r;
            }
            if(!r.systems || !r.flight || ray.z<=0.)continue;
            const auto& spec=r.hull.spec();
            const auto* fit=intake::fit(spec.id);
            for(int k=0;k<spec.engine_count;++k){
                if(spec.units[k].type!=PropulsionType::jet || r.hull.part(engine_part(k)).detached)continue;
                const auto& state=r.systems->state();
                const double flow=fit?state.intake[k].throat_kg_s:
                    spec.units[k].core.air_kg_s*std::max(0.,r.flight->engines[k].n1*.01);
                if(flow<=0. || r.flight->engines[k].n1<=0.)continue;
                const int mouths=fit?fit->passages:1;
                const double area=fit?(fit->capture_m2>0.?fit->capture_m2:fit->lip_ratio*fit->throat_m2[0].value):
                    spec.units[k].core.air_kg_s/intake::choked_flux;
                const double radius=std::sqrt(area/(mouths*pi));
                for(int n=0;n<mouths;++n){
                    const auto lip=inlet_mouth(spec,r.hull,mouths==1?k:n);
                    const double along=(lip.z-start.z)/ray.z;
                    if(along<0. || along>=nearest)continue;
                    const auto delta=start+ray*along-lip;
                    if(delta.squared()>=radius*radius)continue;
                    const double demand=flow/(flow+.23*(fit?fit->design_kg_s:spec.units[k].core.air_kg_s));
                    draw=ray.z*demand*(1.-delta.squared()/(radius*radius));
                    nearest=along;duct=k;receiver=&r;
                }
            }
        }
        if(!receiver)continue;
        const double radius=std::max(.025,jet.width*(.14+.37*nearest/jet.depth));
        const double coupled=share/(1.+std::pow(nearest/jet.depth,2));
        if(duct>=0){
            const double gas=.54*coupled*draw;
            receiver->systems->ingest(duct,gas);
            out.ingested+=gas;
        }else{
            const double incidence=saturate(-receiver->frame.body(dir).dot(face.normal));
            const double heat=.037*coupled*incidence;
            receiver->hull.exhaust_heat(face.part,face.surface,pi*radius*radius,heat);
            out.skin+=heat;
        }
    }
    return out;
}
}
JetReceipt expose_jet(Structure& hull,const std::vector<SkinCell>& skin,const Jet& jet,Vec exit,double dt,
                      Systems* systems,const FlightState* flight){
    const ReceiverPose r{hull,skin,exit,Frame(0.,0.,0.),systems,flight};
    return trace_jet({&r,1},jet,dt);
}
void heat_nearby(World& world,Effector& shot,Geo origin,double fraction,double seconds,std::vector<std::vector<SkinCell>>& posed){
    if(seconds<=0. || shot.motor<=0.)return;
    const auto air=air_at(world.mission,origin,world.time()+fraction*fixed_dt,world.ground.surface(origin.lat,origin.lon));
    const auto jet=exhaust_jet(shot,air);
    if(jet.watts<=0.)return;
    const auto aft=Avionics::envelope(shot.type).z+Avionics::axial_offset(shot.type);
    const auto exit=(-shot.forward()*aft).added_to(origin);
    std::vector<ReceiverPose> nearby;
    for(const auto& plane:world.slots){
        if(!plane->alive())continue;
        const auto delta=Vec::between(plane->previous_position,exit)-
                         Vec::between(plane->previous_position,plane->geo())*fraction;
        const auto radius=.71*std::hypot(plane->spec.span_m,plane->spec.length_m);
        const auto along=std::clamp(-delta.dot(jet.axis),0.,jet.depth*4.8);
        if((delta+jet.axis*along).length()>radius+jet.width*2.4)continue;
        if(posed.empty())posed.resize(world.slots.size());
        auto& skin=posed.at(plane->id);
        if(skin.empty())skin=receiver_skin(plane->structure,plane->flight,plane->systems.state().controls.gear);
        const auto frame=plane->frame();
        nearby.push_back({plane->structure,skin,frame.body(delta),frame,&plane->systems,&plane->flight});
    }
    shot.drive.jet_j+=jet.watts*seconds;
    if(nearby.empty())return;
    const auto result=trace_jet(nearby,jet,seconds);
    shot.drive.on_skin_j+=result.skin;
    shot.drive.inlet_j+=result.ingested;
}

void open_casing(StoreReaction& result,Weapon model,const StoreDamage& wear,const SectionMaterial& metal){
    const double inventory=burst_fit(model).energy_j();
    if(!(inventory>0.) || wear.loss[StoreDamage::load]>=1.)return;
    result.casing=wear;
    const double position=module_station(model);
    const double u=(position-Avionics::axial_offset(model))/Avionics::envelope(model).z;
    const int collar=u<store_stations[1]?0:u<store_stations[2]?1:2;
    const double stock=StoreDamage::capacity(model,metal,collar);
    const double elastic=.5*stock*metal.yield/(metal.young*metal.work_strain());
    result.case_j=std::min(inventory,stock*(1.-wear.strain[collar])+elastic);
    result.casing.deform(model,metal,{0.,0.,position},result.case_j,collar);
    if(result.casing.broken())result.source_j=inventory-result.case_j;
}
FlightSurface World::store_surface(Geo start,Vec path,double at,double seconds){
    // Both the scenery sweep and the terrain solve use the visible tip.
    // A bridge is solid even when the atlas beneath it says water.
    auto first=scenery_.sweep(start,path,0.);
    const auto end=path.added_to(start);
    const double h=ground.surface(end.lat,end.lon);
    if(std::min(start.alt,end.alt)>h+20.+path.length())return first;
    auto gap=[&](double u){
        const auto p=(path*u).added_to(start);
        return p.alt-water_surface(mission,ground,p,at+seconds*u).elevation();
    };
    const double length=path.length();
    const int count=std::max(1,int(std::ceil(length/6.)));
    double lo=0.;
    double last=gap(0.);
    for(int k=1;k<=count && lo<first.fraction;++k){
        double hi=std::min(first.fraction,double(k)/count);
        const double next=gap(hi);
        if(last<=0. || next<=0.){
            if(last<=0.)hi=lo;
            else for(int i=0;i<16;++i){
                const double mid=.5*(lo+hi);
                if(gap(mid)>0.)lo=mid;
                else hi=mid;
            }
            if(hi>=first.fraction)break;
            const auto p=(path*hi).added_to(start);
            const auto wet=water_surface(mission,ground,p,at+seconds*hi);
            auto normal=wet.normal;
            if(!wet.water){
                auto height=[&](Vec d){const auto q=d.added_to(p);return ground.surface(q.lat,q.lon);};
                normal=Vec{height({-1.,0.,0.})-height({1.,0.,0.}),2.,
                           height({0.,0.,-1.})-height({0.,0.,1.})}.normalized();
            }
            return {wet.water?1:0,hi,path*hi,path*hi,normal};
        }
        last=next;lo=hi;
    }
    return first;
}

SurfaceStrike strike_at(const Mission& mission,Terrain& ground,const FlightSurface& hit,Geo p,double at,Vec velocity,double kg){
    SurfaceStrike out;
    out.normal=hit.normal;
    out.rain=air_at(mission,p,at,ground.surface(p.lat,p.lon)).weather.rain;
    if(hit.part==1){
        const auto water=water_surface(mission,ground,p,at);
        out.material="water";out.silt=water.body.silt;
        out.soil={0.,std::lerp(1025.,1000.,water.body.fresh),0.};
        velocity-=water.velocity;
    }else if(hit.part==0){
        const auto soil=ground.soil(p.lat,p.lon);
        out.soil=Subsoil::of(soil);
        if(soil==Soil::paved)out.material="concrete";
        else if(soil==Soil::built)out.material="paving";
        else if(soil==Soil::marsh)out.material="mud";
    }else{
        out.solid=hit.part;
        switch(SolidKind(hit.part)){
        case SolidKind::rail:case SolidKind::track:case SolidKind::light:case SolidKind::rail_post:
        case SolidKind::sign:case SolidKind::hangar:
            out.material="metal";out.soil={3100.,7800.,.002};break;
        case SolidKind::footprint:case SolidKind::infill:case SolidKind::tower:
            out.material="masonry";out.soil={1050.,1850.,.28};break;
        default:out.material="concrete";out.soil=Subsoil::of(Soil::paved);break;
        }
    }
    out.velocity=velocity;
    const auto closing=std::max(0.,-velocity.dot(hit.normal));
    out.normal_j=.5*kg*closing*closing;
    return out;
}
} // namespace aircombat
