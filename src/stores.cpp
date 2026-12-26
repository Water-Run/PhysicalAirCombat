// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/flight.hpp>
#include <algorithm>
#include <cmath>
#include <limits>

namespace aircombat {
namespace {
bool early(Weapon w){return w==Weapon::aim9b || w==Weapon::r3s || w==Weapon::pl2;}
bool infrared(Weapon type){
    return early(type) || type==Weapon::aim9l || type==Weapon::aim9m || type==Weapon::r60 || type==Weapon::r73;
}
bool radio(Weapon type){return type==Weapon::aim7 || type==Weapon::r27;}
double store_mass(Weapon w){
    switch(w){
    case Weapon::aim9b:return 70.;
    case Weapon::r3s:case Weapon::pl2:return 75.;
    case Weapon::aim9l: case Weapon::aim9m:return 86.;
    case Weapon::r60:return 45.;
    case Weapon::r73:return 102.;
    case Weapon::aim7:return 222.;
    case Weapon::r27:return 249.;
    case Weapon::pod:return 146.;
    case Weapon::practice:return 215.;
    default:return 0;
    }
}
double towards(double value,double target,double rate){
    return value+std::clamp(target-value,-rate*fixed_dt,rate*fixed_dt);
}
} // namespace

Weapon Avionics::selected_weapon() const {
    if(rack<0)return Weapon::gun;
    if (rack>=int(mounts.size()) || mounts[rack].state==Rack::empty || mounts[rack].state==Rack::damaged)
        return Weapon::none;
    return mounts[rack].store;
}
const Contact* Avionics::target() const {
    for(const auto& c:contacts)if(c.id==selected)return &c;
    return nullptr;
}
void Avionics::cycle_weapon(){
    for(int i=0;i<=max_stations;++i){
        if(++rack>=max_stations)rack=-1;
        if(rack<0 || mounts[rack].state==Rack::loaded)break;
    }
    seek_time=cooling=0;
    seeker=Seeker::standby;
}
void Avionics::cycle_track(){
    int first=-1;
    bool found=false;
    for(const auto& c:contacts) {
        if(c.friendly)continue;
        if(first<0)first=c.id;
        if(found){first=c.id;break;}
        if(c.id==selected)found=true;
    }
    selected=first;
    lock_request=first>=0;
    locked=false;quality=0;
}
double Avionics::weight_of(Weapon w){return store_mass(w);}
// Reproducible training lots: condition and the selected reliability mode
// govern the exercise. Variants have separate sample streams, without an
// invented country multiplier or an assertion about real production quality.
int exercise_fault(const Mission& m,int serial,Weapon type,double condition){
    if(!m.reliability || type==Weapon::none || type==Weapon::gun)return 0;
    unsigned state=m.seed*1664525u+unsigned(serial)*1103515245u+unsigned(type)*2246822519u;
    auto draw=[&](){state=state*1664525u+1013904223u;return double(state>>8)/16777216.;};
    const double lot=.62+draw()*.76;
    const double mode[]={0.,.022,.145,.57};
    const double risk=saturate(mode[std::clamp(m.reliability,0,3)]*lot*(early(type)?1.8:.54)*(2.-saturate(condition)));
    if(draw()>risk)return 0;
    if(type==Weapon::practice)return 3;
    return 1+int(3.*draw());
}
bool Avionics::accepts(const Airframe& a,int k,Weapon w){
    if(k<0 || k>=max_stations)return false;
    if(w==Weapon::none)return true;
    // Only game components with a matching rail are offered. Index order
    // remains compatible with old four-station scenarios and telemetry.
    const bool mig=a.id=="MiG-29A";
    if(a.id=="F-5A")return (k==2||k==3)&&w==Weapon::aim9b;
    if(a.id=="MiG-21bis")return k<2 && w==Weapon::r3s;
    if(a.id=="J-8I")return k<2 && w==Weapon::pl2;
    const bool tiger=a.id=="F-20" || a.id=="F-5E";
    const bool eagle=a.id=="F-15C";
    if(!mig&&!tiger&&!eagle)return false;
    const bool center=k<2;
    if(w==Weapon::practice || w==Weapon::pod)return center&&!eagle;
    if(mig)return w==Weapon::r73 || w==Weapon::r60 || (center && w==Weapon::r27);
    if(eagle && k>=4)return w==Weapon::aim7;
    return w==Weapon::aim9m || w==Weapon::aim9l || (center && w==Weapon::aim7 && a.id!="F-5E");
}
void Avionics::set_loadout(const Mission& m,const Airframe& a){
    const bool mig=a.id=="MiG-29A";
    const bool preset_ground=(m.scenario==Scenario::range && m.loadout==0) || m.loadout==2;
    rack=-1;
    for(int k=0;k<max_stations;++k){
        Station& slot=mounts[k];
        slot={};
        slot.side=k%2;
        slot.location=a.stations[k];
        Weapon w=Weapon::none;
        if(m.fit && a.id==m.aircraft)w=(*m.fit)[k];
        else if(m.loadout!=3){
            if(a.id=="F-5A")w=Weapon::aim9b;
            else if(a.id=="MiG-21bis")w=Weapon::r3s;
            else if(a.id=="J-8I")w=Weapon::pl2;
            else if(k<2){
                if(preset_ground)w=k==0?Weapon::practice:Weapon::pod;
                else if(m.loadout==1 || a.id=="F-5E")w=mig?Weapon::r60:Weapon::aim9l;
                else w=mig?Weapon::r27:Weapon::aim7;
            }else if(k<4 || (mig&&!preset_ground))w=mig?Weapon::r73:Weapon::aim9m;
            else if(a.id=="F-15C"&&m.loadout==0)w=Weapon::aim7;
        }
        if(w==Weapon::none || !accepts(a,k,w))continue;
        slot.store=w;
        slot.state=Rack::loaded;
        slot.weight_kg=weight_of(w);
        if(rack<0)rack=k;
    }
    gun_rounds=mig?150:450;
}
std::array<double,2> Avionics::weight() const {
    std::array<double,2> mass{};
    for(const auto& slot:mounts)if(slot.state==Rack::loaded || slot.state==Rack::opening)
        mass[slot.side]+=slot.weight_kg;
    return mass;
}
std::array<double,max_stations> Avionics::suspended()const{
    std::array<double,max_stations> result{};
    for(unsigned i=0;i<mounts.size();++i){
        const auto& m=mounts[i];
        if(m.state==Rack::loaded || m.state==Rack::opening)result[i]=m.weight_kg;
    }
    return result;
}
void Avionics::power_down(bool clear_visual){
    radar=locked=lock_request=trigger=armed=false;
    seeker=Seeker::safe;
    selected=track=-1;
    quality=seek_time=heat_signal=0;
    if(clear_visual){contacts.clear();return;}
    for(auto& c:contacts){c.signal=0.;c.infrared=false;c.heat=0.;c.shared=false;}
    std::erase_if(contacts,[](const Contact& c){return !c.visual;});
}

FlightSurface sweep_surface(const Structure& structure,Vec start,Vec end,double pad) {
    const Vec path=end-start;
    FlightSurface hit;
    for(int id=0;id<part_count;++id){
        const auto& p=structure.part(id);
        if(!p.active || p.detached || (id>=NoseGear && id<=GearR))continue;
        Vec center=p.center;
        if(p.bent)for(Vec v:p.delta)center+=v*.125;
        const auto q=start-center;
        double begin=0,stop=1;
        auto axis=[&](double x,double dx,double h){
            h+=pad;
            if(std::abs(dx)<1.e-9)return std::abs(x)<=h;
            auto t1=(-h-x)/dx, t2=(h-x)/dx;
            if(t1>t2)std::swap(t1,t2);
            begin=std::max(t1,begin);stop=std::min(t2,stop);
            return stop>=begin;
        };
        if(axis(q.x,path.x,p.half.x) && axis(q.y,path.y,p.half.y) &&
           axis(q.z,path.z,p.half.z) && begin<hit.fraction)hit={id,begin,start+path*begin};
    }
    return hit;
}

void World::avionics(AircraftSlot& a) {
    auto& v=a.avionics;
    const bool bus=a.systems.state().powered;
    if(!bus){v.power_down(false);return;}
    v.scan=std::sin(a.life*2.126)*58.;
    v.gun_heat=std::max(0.,v.gun_heat-fixed_dt*.145);
    v.release_wait=std::max(0.,v.release_wait-fixed_dt);
    if(!v.target() && (v.lock_request || v.mode==Mode::vertical || v.mode==Mode::boresight ||
                       v.mode==Mode::helmet || v.mode==Mode::seeker)) v.cycle_track();
    const auto* contact=v.target();
    if(v.selected!=v.track){
        v.quality=0;v.track=v.selected;v.locked=false;
    }
    const Weapon w=v.selected_weapon();
    double az=0,el=0;
    if(v.mode==Mode::helmet){az=v.sight_azimuth;el=v.sight_elevation;}
    double cue=0.;
    if(contact && !contact->friendly && !contact->shared) {
        const auto d=relative(a.geo(),contact->position);
        double bearing=signed_deg(d.bearing_deg()-a.flight.heading_deg);
        const double elevation=std::atan2(d.up,d.horizontal())/radians-a.flight.pitch_deg;
        const double angle=std::hypot(signed_deg(az-bearing),el-elevation);
        const bool radar=v.radar && contact->signal>0;
        const bool visual=contact->visual;
        if(visual||radar){az=bearing;el=elevation;}
        const double sky=mission.hour>6 && mission.hour<19?.153:.062;
        const double background=elevation<0 ? .17 : sky;
        // Dimensionless contrast curves for the game's thermal display.
        // These are relative play profiles, not measured detector data.
        const double contrast=saturate(contact->heat-background);
        // First-generation exhibition profiles share a low contrast
        // sensitivity in the game's synthetic temperature display.
        const double heat=early(w)?saturate(contrast-.15)*.68:w==Weapon::r60?contrast*.81:w==Weapon::aim9l?contrast*.92:contrast;
        v.heat_signal=towards(v.heat_signal,heat,1.92);
        const double look=v.mode==Mode::boresight?20.:v.mode==Mode::vertical?27.:v.mode==Mode::helmet?63.:58.;
        const double ray=saturate(1.-angle/(look*1.3));
        const bool fresh=contact->age<.41;
        if(fresh && v.lock_request && angle<look) {
            if(infrared(w) && visual) cue=saturate(v.heat_signal*2.45)*(.7+.3*ray);
            if(radio(w) && radar) cue=1.;
            if(w==Weapon::gun && (visual||radar))cue=.92;
        }
    } else v.heat_signal=towards(v.heat_signal,0.,1.7);
    if(!v.armed)v.cooling=std::max(0.,v.cooling-fixed_dt*.094);
    else v.cooling=std::min(1.,v.cooling+fixed_dt*(infrared(w)?.436:1.65));
    v.seeker_azimuth=towards(v.seeker_azimuth,std::clamp(az,-78.,78.),116.);
    v.seeker_elevation=towards(v.seeker_elevation,std::clamp(el,-55.,55.),101.);
    v.quality=towards(v.quality,cue,cue>v.quality?.82:1.39);
    const bool previous=v.locked;
    v.locked=v.lock_request && v.quality>(v.locked?.295:.621);
    if(v.locked!=previous)record(v.locked?"track":"lost",a,v.selected,-1,v.quality,w);
    if(!v.armed)v.seeker=Seeker::safe;
    else if(w==Weapon::none)v.seeker=Seeker::standby;
    else if(v.cooling<1)v.seeker=Seeker::preparing;
    else if(v.locked || w==Weapon::gun || w==Weapon::practice || w==Weapon::pod) {
        v.seeker=Seeker::tracking;v.seek_time=.91;
    } else if(v.seek_time>0) {v.seek_time-=fixed_dt;v.seeker=Seeker::lost;}
    else v.seeker=v.quality>.04?Seeker::acquiring:Seeker::searching;
    if(v.cannon && v.release_wait<=0 && v.armed && !a.flight.wow && v.mode!=Mode::navigation){
        // The separate trigger is momentary and never changes the selected store.
        const auto prior=v.rack;
        v.rack=-1;
        fire(a);
        v.rack=prior;
    }
    if(v.trigger && v.release_wait<=0 && v.armed && !a.flight.wow && v.seeker==Seeker::tracking)
        fire(a);
    for(int i=0;i<max_stations;++i){
        auto& station=v.mounts[i];
        if (station.state==Rack::opening) {
            if(!v.armed){station.phase=0;station.state=Rack::loaded;continue;}
            station.phase+=fixed_dt*7.;
            if(station.phase>=1.){
                station.phase=0;station.state=Rack::departing;
                const auto type=station.store;
                const auto frame=a.frame();
                const auto pos=frame.world(station.location).added_to(a.geo());
                const Vec separation=type==Weapon::practice?Vec{0,-3.,0.}:Vec{0,-1.4,-6.};
                const int target=(type==Weapon::practice||type==Weapon::pod)?-1:v.selected;
                objects.push_back({++serial,a.id,target,type,pos,a.velocity()+frame.world(separation)});
                auto& token=objects.back();
                token.fault=exercise_fault(mission,token.serial,type,a.structure.section_health(Pylon0+i));
                if(token.fault==1){token.target=-1;token.charge=0.;}
                record("release",a,target,i,0.,type,pos);
                if(token.fault==1||token.fault==2)record(token.fault==1?"power_loss":"motor_loss",a,target,i,0.,type,pos);
                if(i==v.rack)v.cycle_weapon();
            }
        } else if(station.state==Rack::departing) {
            station.phase+=fixed_dt*4.;
            if(station.phase>=1.){station.phase=0;station.state=Rack::empty;}
        }
    }
}

void World::fire(AircraftSlot& a){
    auto& v=a.avionics;
    const Weapon type=v.selected_weapon();
    if(type==Weapon::gun) {
        if(v.gun_heat>.95 || v.gun_rounds<=0)return;
        const auto ori=a.frame();
        const auto start=ori.world({.193,.099,-a.spec.length_m*.396}).added_to(a.geo());
        objects.push_back({++serial,a.id,-1,type,start,a.velocity()-ori.back*641.});
        v.gun_rounds=std::max(0,v.gun_rounds-3);
        v.gun_heat+=.036;
        v.release_wait=.085;
        v.last_shot=time();
        record("gun",a,v.selected,-1,v.gun_heat,type,start);
        return;
    }
    if(v.rack<0 || v.rack>=max_stations || v.mounts[v.rack].state!=Rack::loaded)return;
    if ((radio(type)||infrared(type)) && (!v.target() || v.target()->friendly || v.target()->shared))return;
    v.mounts[v.rack].state=Rack::opening;
    v.release_wait=.62;
    v.last_shot=time();
    record("latch",a,v.selected,v.rack,0.,type);
}

void World::update_objects(){
    for(auto& d:decoys){
        d.age+=fixed_dt;
        d.vel*=1.-fixed_dt*(d.hot?.69:1.72);
        d.vel.y-=fixed_dt*gravity;
        d.pos=(d.vel*fixed_dt).added_to(d.pos);
    }
    std::erase_if(decoys,[](const Decoy& d){return d.age>(d.hot?3.1:5.5);});
    for(auto& shot:objects) {
        auto& source=at(shot.owner);
        if(shot.attached_to>=0){
            const auto& carrier=at(shot.attached_to);
            if(carrier.end==End::shattered || carrier.structure.part(shot.attachment).detached){
                shot.age=-1.;continue;
            }
            shot.pos=carrier.frame().world(carrier.structure.material_point(shot.attachment,shot.local)).added_to(carrier.geo());
            shot.vel=carrier.velocity();
            continue;
        }
        const Geo prior=shot.pos;
        const bool seek=infrared(shot.type)||radio(shot.type);
        shot.age+=fixed_dt;
        // Game projectiles use a stylized attraction to a visible marker;
        // they do not implement a real guidance or fuze control system.
        // Fictional exercise profiles: motor, coast and residual trail are
        // separate. Spent stores keep momentum but no permanent thrust.
        const double t=shot.age;
        if(seek||shot.type==Weapon::pod){
            const bool long_body=radio(shot.type);
            const double length=long_body?6.7:shot.type==Weapon::pod?1.12:3.28;
            const double fade=saturate((length-t)/.25);
            shot.motor=shot.fault==2?0.:fade*(long_body && t>2.2?.48:1.);
            shot.plume=shot.motor*(shot.type==Weapon::aim9m?.076:shot.type==Weapon::r73?.48:.87);
        }
        if(seek || shot.type==Weapon::pod){
            shot.reserve=saturate(shot.reserve-fixed_dt*shot.motor/(early(shot.type)?2.89:radio(shot.type)?5.94:3.22));
            shot.charge=saturate(shot.charge-fixed_dt*(early(shot.type)?.098:.027));
            if(shot.charge<=0.)shot.target=-1;
            if(shot.reserve<=0. || shot.fault==2)shot.plume=shot.motor=0.;
        }
        if(seek && shot.age>.19) {
            Vec line=shot.vel.normalized();
            if(shot.target>=0 && !shot.distracted) {
                auto& subject=at(shot.target);
                const Vec relative=Vec::between(shot.pos,subject.geo());
                const bool beam=radio(shot.type);
                const bool visible=beam ? source.avionics.locked && source.avionics.track==subject.id :
                  visibility(mission,shot.pos,subject.geo())>.11;
                if(!subject.alive() || !visible)shot.grace+=fixed_dt;
                else shot.grace=0;
                if(shot.grace>.7) {
                    record("break_lock",source,subject.id,-1,shot.age,shot.type,shot.pos);
                    shot.target=-1;
                } else if(visible) {
                    for(const auto& lure:decoys) {
                        if(lure.owner!=subject.id || lure.hot==beam || lure.age>1.32)continue;
                        const unsigned lottery=(unsigned(shot.serial)*37u+mission.seed*59u+
                           unsigned((time()-lure.age)*10+.5)*53u)%100;
                        const unsigned tolerance=shot.type==Weapon::r60?74u:shot.type==Weapon::aim9m?33u:48u;
                        if(lottery<tolerance) {
                            shot.distracted=true;
                            line=Vec::between(shot.pos,lure.pos).normalized();
                            record("decoy",source,subject.id,-1,shot.age,shot.type,lure.pos);
                            break;
                        }
                    }
                    if(!shot.distracted){
                        // Fixed arcade turn response for all training tokens.
                        // Interpolation shortens near the visible marker so a
                        // token cannot orbit an unmoving point indefinitely.
                        const double k=std::lerp(.049,.305,saturate(1.-relative.length()/310.));
                        line=(line+(relative.normalized()-line)*k).normalized();
                    }
                }
            }
            const double run=radio(shot.type)?840.:581.;
            const double drift=std::exp(-fixed_dt*(.036+.081*(1.-shot.motor)));
            shot.vel=line*std::lerp(shot.vel.length()*drift,run,fixed_dt*1.52*shot.motor);
            shot.vel.y-=fixed_dt*gravity*(1.-shot.motor);
        } else {
            shot.vel.y-=gravity*fixed_dt;
            if(shot.type==Weapon::pod && shot.fault!=2 && shot.age<1.12)shot.vel+=shot.vel.normalized()*(fixed_dt*318.);
        }
        shot.pos=(shot.vel*fixed_dt).added_to(shot.pos);
        bool resolved=false;
        for(auto& target:slots) {
            if(!target->alive() || target->team==source.team || target.get()==&source)continue;
            Vec to=Vec::between(target->geo(),shot.pos);
            if(to.squared()>std::pow(24.+target->spec.span_m*.8,2))continue;
            const Frame frame=target->frame();
            const Vec old=frame.body(Vec::between(target->geo(),prior)+target->velocity()*fixed_dt);
            const Vec now=frame.body(to);
            auto direct=sweep_surface(target->structure,old,now,0.);
            const bool close=direct.part<0 && seek && shot.age>.42 && shot.fault!=3;
            // A swept body collision takes precedence over a nearby game
            // event. The old broad phase removed the object the moment it
            // touched a padded box, one tick before an actual impact.
            if(close){
                auto near=sweep_surface(target->structure,old,now,2.11);
                if(near.part<0)continue;
                const auto& part=target->structure.part(near.part);
                if((now-old).dot(now-part.center)<0. && part.distance(now)<part.distance(old))continue;
                direct=near;
            }
            if(direct.part<0)continue;
            if(shot.fault==3){
                // An inert game object may remain attached to the struck
                // material. No area event and no score for a detonation.
                shot.attached_to=target->id;shot.attachment=direct.part;
                shot.axis=(now-old).normalized();
                shot.local=direct.local-shot.axis*.89;
                shot.vel=target->velocity();shot.plume=shot.motor=0.;
                target->structure.hit(direct.part,{direct.local,shot.axis,.227,false});
                record("inert_contact",source,target->id,direct.part,shot.age,shot.type,shot.pos);
                break;
            }
            if(close) target->structure.nearby(direct.local,.926);
            else {
                const double value=shot.type==Weapon::gun?.217:shot.type==Weapon::practice?.42:1.31;
                target->structure.hit(direct.part,{direct.local,now-old,value,direct.part==MotorL||direct.part==MotorR});
                if(seek)target->structure.nearby(direct.local,.718);
            }
            ++source.task.hits;
            source.task.score+=close?35:65;
            record(close?"proximity":"direct",source,target->id,direct.part,shot.age,shot.type,shot.pos);
            separate(*target);
            if(!target->alive()){++source.task.defeats;source.task.score+=200;}
            resolved=true;break;
        }
        if(shot.attached_to>=0)continue;
        if(!resolved && (shot.pos.alt<=ground.surface(shot.pos.lat,shot.pos.lon) || shot.pos.alt<0)){
            const double miss=relative(shot.pos,practice).horizontal();
            record("surface",source,-1,-1,miss,shot.type,shot.pos);
            if(mission.scenario==Scenario::range && miss<96.){
                practice_hit=true;source.task.score+=120;
            }
            resolved=true;
        }
        const double lifetime=shot.type==Weapon::gun?2.75:radio(shot.type)?52.:seek?17.:46.;
        if(!resolved && shot.age>lifetime) {
            if(seek)record("expired",source,shot.target,-1,shot.age,shot.type,shot.pos);
            resolved=true;
        }
        if(resolved)shot.age=-1;
    }
    std::erase_if(objects,[](const Effector& o){return o.age<0.;});
}
} // namespace aircombat
