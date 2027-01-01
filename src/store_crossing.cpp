// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/store_body.hpp>
#include <algorithm>
#include <cmath>
#include <tuple>

namespace aircombat {
namespace {
bool live(const Effector& o){
    return !o.test_body && o.attached_to<0 && o.age>=0. && o.born_fraction<1.;
}
bool article(const Effector& o){
    return o.type!=Weapon::gun && live(o) && payload(o.type);
}
double sweep_radius(const Effector& o){
    if(o.type==Weapon::gun)return gun_type(o.gun).bore_mm*.0005;
    return Avionics::envelope(o.type).length()+std::abs(Avionics::axial_offset(o.type));
}

struct Proposal {
    size_t a=0,b=0;
    double time=2.;
    Geo a_pos{},b_pos{};
    FlightSurface face{};
    Crossing crossing{};
};

Geo along(const Effector& start,const Effector& end,double t){
    const auto span=1.-start.born_fraction;
    const auto fraction=saturate((t-start.born_fraction)/span);
    return (Vec::between(start.pos,end.pos)*fraction).added_to(start.pos);
}

bool shielded(World& w,const Effector& initial,Effector& end,double contact,
              std::vector<std::vector<SkinCell>>& posed){
    const auto birth=initial.born_fraction;
    const auto encounter=airframe_encounter(w,end,initial.pos,birth,posed);
    if(encounter.target && birth+(1.-birth)*encounter.first.fraction<=contact)return true;
    const auto path=Vec::between(initial.pos,along(initial,end,contact));
    return w.store_surface(encounter.tip.added_to(initial.pos),path,w.time()+birth*fixed_dt,
                           (contact-birth)*fixed_dt).part>=0;
}

bool close_pair(const Effector& a,const Effector& b,double size){
    // Conservative rejection only. One full exhaust-speed increment per
    // powered article bounds the entire dry/wet mass ratio of every fit.
    // This is also well beyond the admitted weather speeds. No velocity
    // or trajectory is clipped; surviving pairs get the actual step.
    const auto bound=[](const Effector& o){
        const auto external=o.type==Weapon::gun?std::max(o.vel.length(),store_exhaust_mps):
            o.vel.length()+store_exhaust_mps;
        return fixed_dt*(1.-o.born_fraction)*(external+gravity*fixed_dt);
    };
    const auto radius=size+bound(a)+bound(b);
    return std::abs(a.pos.alt-b.pos.alt)<=radius && Vec::between(a.pos,b.pos).squared()<=radius*radius;
}

// The game does not have a progression of authored failure events.
// Check the continuity of the actual links after each paid contact.
void disconnect(World& w,Effector& o,const StoreDamage& old,double t){
    if(o.age<0. || o.type==Weapon::gun)return;
    auto& source=w.at(o.owner);
    if(o.damage.broken()){
        split_store(w,store_motion(o),o.owner,-1,o.type,o.damage,t,(1.-t)*fixed_dt);
        w.history.back().article_serial=o.serial;
        o.age=-1.;
        return;
    }
    if(o.offline() && !old.disconnected() && o.fault!=1){
        o.target=-1;o.sample={};o.distracted=false;o.charge=0.;
        w.record("power_loss",source,-1,-1,o.age,o.type,o.pos,t);
        w.history.back().article_serial=o.serial;
    }
    if(o.stopped_motor() && old.loss[StoreDamage::motor]<1. && o.fault!=2){
        o.motor=o.thrust_n=o.plume=0.;
        w.record("motor_loss",source,-1,-1,o.age,o.type,o.pos,t);
        w.history.back().article_serial=o.serial;
    }
}

void release_slug(World& w,Effector& o,double t){
    const double remaining=(1.-t)*fixed_dt;
    Vec velocity=o.vel;
    const auto end=free_fall(o.pos,velocity,remaining);
    Debris d{o.owner,-1,end,velocity,{},{}};
    const double r=sweep_radius(o);
    d.mass=o.mass_kg();d.half={r,r,r};d.serial=++w.serial;d.age=remaining;
    w.debris.push_back(std::move(d));
    o.age=-1.;
}

SectionMaterial stock(const World& w,const Effector& shot){
    const auto& spec=w.slots.at(shot.owner)->spec;
    return section_material(spec,Pylon0+std::max(0,shot.rail));
}

StoreImpact body_contact(World& w,Effector& a,Effector& b,const Crossing& contact){
    StoreImpact result;
    Motion one=store_motion(a),two=store_motion(b);
    const auto before=one.kinetic_energy()+two.kinetic_energy();
    const auto first=stock(w,a),second=stock(w,b);
    const auto elastic=std::min(first.yield/(first.young*first.work_strain()),
                                second.yield/(second.young*second.work_strain()));
    result.impulse=exchange_impulse(one,two,contact,std::sqrt(saturate(.5*elastic)),0.);
    result.work_j=std::max(0.,before-one.kinetic_energy()-two.kinetic_energy());
    if(!(result.work_j>0.))return {};
    // Compliance distributes a single work debit between the two collars.
    const auto compliance_a=Avionics::body_radius(a.type)/first.young;
    const auto compliance_b=Avionics::body_radius(b.type)/second.young;
    const auto share=compliance_a/(compliance_a+compliance_b);
    auto pay=[](Effector& o,const Motion& m,Vec local,int interval,SectionMaterial mat,double work){
        o.vel=m.velocity;o.spin=m.omega;o.up=m.basis.up;o.free_axis=-m.basis.back;
        if(interval>0){o.damage.fin_j+=work;o.damage.work_j+=work;}
        else{
            const double u=(local.z-Avionics::axial_offset(o.type))/Avionics::envelope(o.type).z;
            const int band=u<store_stations[1]?0:u<store_stations[2]?1:2;
            o.damage.deform(o.type,mat,local,work,band);
        }
    };
    pay(a,one,contact.arm_a,contact.interval_a,first,result.work_j*share);
    pay(b,two,contact.arm_b,contact.interval_b,second,result.work_j*(1.-share));
    result.plate=contact.interval_b;
    result.incident_j=result.work_j/(1.-.5*elastic);
    result.residual_j=result.incident_j-result.work_j;
    return result;
}
}

void World::store_crossings(std::vector<std::vector<SkinCell>>& posed){
    if(objects.size()<2 || std::none_of(objects.begin(),objects.end(),article))return;
    // Only a very close pair pays for a trial step. Distant stores and
    // gun-only bursts never construct a second aircraft skin or a mesh.
    using Pair=std::pair<size_t,size_t>;
    std::vector<Pair> settled;
    for(;;){
        Proposal first;
        for(size_t j=0;j<objects.size();++j){
            const auto& b=objects[j];
            if(!article(b))continue;
            for(size_t i=0;i<objects.size();++i){
                auto& a=objects[i];
                const bool gun=a.type==Weapon::gun;
                if(!live(a) || (!gun && (a.serial>=b.serial || !article(a))))continue;
                const double size=sweep_radius(a)+sweep_radius(b);
                if(a.crossed_store==b.serial){
                    if(Vec::between(a.pos,b.pos).squared()<=size*size)continue;
                    a.crossed_store=-1;
                }
                const auto birth=std::max(a.born_fraction,b.born_fraction);
                if(birth>=first.time || !close_pair(a,b,size) ||
                   std::find(settled.begin(),settled.end(),Pair{i,j})!=settled.end())continue;
                auto end_a=a,end_b=b;
                fly_object(end_a,(1.-a.born_fraction)*fixed_dt,true);
                fly_object(end_b,(1.-b.born_fraction)*fixed_dt,true);
                const auto origin_a=along(a,end_a,birth),origin_b=along(b,end_b,birth);
                const auto start=Vec::between(origin_b,origin_a);
                const auto end=Vec::between(end_b.pos,end_a.pos);
                const Vec travel=end-start;
                const auto q=start+travel*saturate(-start.dot(travel)/std::max(1.e-14,travel.squared()));
                if(q.squared()>size*size)continue;
                Proposal hit;
                hit.a=i;hit.b=j;
                double fraction=2.;
                if(gun){
                    const auto old=store_frame(b).body(start),now=store_frame(end_b).body(end);
                    hit.face=sweep_skin(store_skin(b.type),old,now,sweep_radius(a));
                    if(hit.face.part<0)continue;
                    fraction=hit.face.fraction;
                }else{
                    auto lhs=store_motion(a),rhs=store_motion(b);
                    lhs.pos=origin_a;rhs.pos=origin_b;
                    const double dt=(1.-birth)*fixed_dt;
                    lhs.velocity=Vec::between(origin_a,end_a.pos)/dt;
                    rhs.velocity=Vec::between(origin_b,end_b.pos)/dt;
                    const auto contacts=manifold(lhs,store_skin(a.type),rhs,store_skin(b.type),dt);
                    if(contacts.empty())continue;
                    hit.crossing=contacts.front();
                    fraction=hit.crossing.fraction;
                }
                hit.time=birth+(1.-birth)*fraction;
                if(hit.time>1. || hit.time>first.time)continue;
                if(hit.time==first.time && std::tie(a.serial,b.serial)>=
                    std::tie(objects[first.a].serial,objects[first.b].serial))continue;
                if(shielded(*this,a,end_a,hit.time,posed) || shielded(*this,b,end_b,hit.time,posed))continue;
                hit.a_pos=along(a,end_a,hit.time);hit.b_pos=along(b,end_b,hit.time);
                first=hit;
            }
        }
        if(first.time>1.)break;
        // Re-evaluate candidates after a collision. New velocities can
        // invalidate a later crossing. Each unordered pair owns at most
        // one complete passage through the material in this interval.
        settled.emplace_back(first.a,first.b);
        auto& a=objects[first.a];
        auto& b=objects[first.b];
        auto move_to=[&](Effector& o,Geo position){
            const double dt=(first.time-o.born_fraction)*fixed_dt;
            if(dt>0.)fly_object(o,dt);
            o.born_fraction=first.time;
            o.pos=position;
        };
        move_to(a,first.a_pos);move_to(b,first.b_pos);
        const bool gun=a.type==Weapon::gun;
        const auto old_a=a.damage,old_b=b.damage;
        const auto frame=store_frame(b);
        const auto site=gun?first.face.surface:first.crossing.arm_b;
        const auto where=frame.world(site).added_to(b.pos);
        const auto velocity=b.vel;
        const auto direction=(a.vel-velocity).normalized();
        const double density=gun && a.round_kind()!=RoundKind::solid?
            air_at(mission,where,time()+fixed_dt*first.time,ground.surface(where.lat,where.lon)).density:0.;
        const auto impact=gun?cross_store(a,b,stock(*this,b),first.face,sweep_radius(a),density):
                               body_contact(*this,a,b,first.crossing);
        if(!(impact.work_j>0.))continue;
        a.crossed_store=b.serial;
        record("store_strike",at(a.owner),b.owner,-1,impact.work_j,a.type,where,first.time);
        auto& event=history.back();
        event.article_serial=b.serial;event.other_serial=a.serial;event.struck=b.type;
        event.store_plate=impact.plate;event.gun=a.gun;
        if(gun){
            event.ammunition=a.round_kind();
            event.feed=a.feed;event.barrel=a.barrel;
        }
        event.kinetic_j=impact.incident_j;event.remaining_j=impact.residual_j;
        event.effect_axis=impact.impulse.normalized();event.deposited=impact.work_j;
        if(gun){
            RoundContact pulse;
            pulse.normal=frame.world(first.face.normal);
            pulse.travel=direction;pulse.carrier=velocity;
            pulse.near_j=impact.work_j;
            pulse.shell_j=impact.shell_j;
            const auto& wave=impact.release;
            if(wave.reserve_j>0.){
                pulse.carry_j=impact.carry_j;
                pulse.recoil_j=wave.recoil_j;
                pulse.reserve_j=wave.reserve_j;
                pulse.thermal_j=wave.medium.thermal_j;
                pulse.heat_j=impact.heat_j;
                pulse.release=frame.world(impact.origin-site);
                pulse.release_s=impact.open_s;
                event.source_energy=wave.radial_j();
                event.cloud_kg=wave.medium.kg;
                event.to_surface=-pulse.release;
                event.air_j=impact.air_j;event.escaped_j=impact.escaped_j;
                event.propagation_s=impact.travel_s;
                event.transfer=impact.transfer;
                event.burst_work_j=impact.burst_j;
                event.deposited+=impact.burst_j;
            }
            pulse.air_j=a.drag_j;pulse.wind_j=a.wind_j;pulse.distance_m=a.path_m;
            event.metal=std::make_shared<const RoundContact>(pulse);
        }
        if(impact.release.reserve_j>0.)a.age=-1.;
        else if(impact.stopped)release_slug(*this,a,first.time);
        disconnect(*this,a,old_a,first.time);
        disconnect(*this,b,old_b,first.time);
    }
}
} // namespace aircombat
