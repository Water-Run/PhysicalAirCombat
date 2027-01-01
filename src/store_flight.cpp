// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/store_body.hpp>
#include <aircombat/shell.hpp>
#include <algorithm>
#include <cmath>
#include <numbers>
#include <stdexcept>

namespace aircombat {
namespace {
#include "aircraft/guns.inc"
}
int gun_type_count(){return int(std::size(gun_models));}
const GunType& gun_type(int id){
    if(id<0 || id>=gun_type_count())throw std::invalid_argument("Unknown trial gun");
    return gun_models[id];
}
double GunFeed::level()const{
    const auto n=gun_type(type).barrels;
    return (n==1?heat_j:*std::max_element(retained.begin(),retained.begin()+n))/scale_j;
}

void GunFeed::cool(double density,double speed,double dt){
    // Shared game heat-transfer fit. Only the excess above the ambient
    // bath is tracked; the feed cools after release of the trigger or bus.
    cooling_rate=.025+.12*std::sqrt(std::max(0.,density*speed)/(1.225*160.));
    if(heat_j<=0. || dt<=0.)return;
    const auto fraction=-std::expm1(-cooling_rate*dt);
    const double lost=heat_j*fraction;
    heat_j-=lost;released_j+=lost;
    for(int i=0;i<gun_type(type).barrels;++i)retained[i]*=1.-fraction;
}

double GunFeed::ready_time(double dt)const{
    if(!connected || !rounds || !type)return dt;
    const auto active=active_heat();
    if(!active)return cycling_s;
    // Cooling has already advanced to the end of this interval. Determine
    // when a hot feed first falls back below the common exercise limit.
    const double limit=.95*scale_j;
    if(active>=limit)return dt;
    if(cooling_rate<=0.)return cycling_s;
    // 1-x is a conservative lower bound on exp(-x).
    if(active<=limit*(1.-cooling_rate*dt))return cycling_s;
    return std::max(cycling_s,dt+std::log(active/limit)/cooling_rate);
}

void GunFeed::cycle(double offset_to_end){
    const auto& cartridge=gun_type(type);
    const double supplied=.06*.5*cartridge.projectile_kg*cartridge.speed_mps*cartridge.speed_mps;
    const double left=supplied*std::exp(-cooling_rate*offset_to_end);
    input_j+=supplied;released_j+=supplied-left;heat_j+=left;
    retained[barrel]+=left;
}

void GunFeed::discharge(double dt,double at){
    --rounds;
    cycle(dt-at);
    const auto& gun=gun_type(type);
    barrel=(barrel+1)%gun.barrels;
    cycling_s=at+60./gun.rpm;
}

FeedEvent next_feed(const std::array<GunFeed,4>& feeds,double dt){
    FeedEvent next{-1,dt};
    for(int i=0;i<int(feeds.size());++i){
        const auto& feed=feeds[i];
        if(!feed.type)continue;
        const double when=feed.ready_time(dt);
        if(when+1.e-10<next.time)next={i,when};
    }
    return next;
}
void advance_feeds(std::array<GunFeed,4>& feeds,double dt){
    for(auto& feed:feeds)if(feed.type)feed.cycling_s=std::max(0.,feed.cycling_s-dt);
}

const GunMount& gun_mount(std::string_view id){
    static constexpr GunMount empty{};
    for(const auto& mount:fixed_guns)if(mount.aircraft==id)return mount;
    return empty;
}

namespace {
MotorFit two_phase(double inventory,double initial_s,double sustained_s,double smoke,double area){
    // The historical exercise had independent velocity and fuel clocks.
    // Their cumulative shares disagree at the transition. Fit one common
    // split to the mean of the two, conserving the durations of the two
    // virtual bench phases. No real motor constants enter this curve.
    constexpr double early=.74,late=1.-early;
    return {inventory,early/initial_s,late,late/sustained_s,smoke,area};
}
}

MotorFit motor_fit(Weapon w){
    // Fitted for the game's existing light and heavy exercise bodies.
    // The inventories, normalised curves and drag areas are gameplay
    // approximations. They are not manufacturer or test-stand figures.
    switch(w){
    case Weapon::aim9b:case Weapon::r3s:case Weapon::pl2:case Weapon::pl2b:return {.22,.35,0.,0.,.87,.006};
    case Weapon::r60:return {.23,.39,0.,0.,.65,.004};
    case Weapon::aim9l:return {.25,.31,0.,0.,.76,.006};
    case Weapon::aim9x:return {.25,.31,0.,0.,.076,.004};
    case Weapon::aim9m:return {.25,.31,0.,0.,.076,.006};
    case Weapon::aim9p4:return {.24,.32,0.,0.,.48,.006};
    case Weapon::r73:return {.26,.30,0.,0.,.48,.008};
    case Weapon::pl5e:case Weapon::tc1:return {.25,.31,0.,0.,.55,.006};
    case Weapon::pl8:case Weapon::magic2:return {.26,.32,0.,0.,.68,.008};
    case Weapon::aim7f:case Weapon::aim7:return two_phase(.32,2.286,4.727,.84,.016);
    case Weapon::r27:case Weapon::r27t:return two_phase(.34,2.286,4.727,.84,.018);
    case Weapon::aim120:case Weapon::aim120b:return two_phase(.31,2.174,4.545,.42,.011);
    case Weapon::aim120c5:return two_phase(.33,2.174,4.545,.42,.010);
    case Weapon::pl12:return two_phase(.32,2.364,4.000,.49,.013);
    case Weapon::tc2:return two_phase(.32,2.217,4.083,.46,.012);
    case Weapon::mica:case Weapon::mica_ir:return two_phase(.29,2.375,3.308,.45,.008);
    case Weapon::pod:return {.15,.89,0.,0.,.87,.025};
    default:return {};
    }
}

double MotorFit::duration() const {
    return initial_rate>0.?(1.-tail_share)/initial_rate+(tail_share>0.?tail_share/tail_rate:0.):0.;
}

namespace {
// Exact integral of a smooth rate transition. The ramps are exhibition
// fits, expressed relative to the old exercise phase lengths. Correct the
// plateau areas so there is no phantom last impulse at coarse step rates.
double ramp_area(double t,double width){
    if(t<=0.)return 0.;
    if(t>=width)return t-.5*width;
    const double u=t/width;
    return width*u*u*u*(1.-.5*u);
}
constexpr double start_fraction=.045,cutoff_fraction=.076;
}

double MotorFit::peak_rate()const{
    return initial_rate/(1.-.5*(start_fraction+(tail_share>0.?0.:cutoff_fraction)));
}

double MotorFit::consumption(double t)const{
    if(!(initial_rate>0.) || t<=0.)return 0.;
    const double end=duration();
    if(t>=end)return 1.;
    const double first=transition();
    const double rise=first*start_fraction;
    const double last=(tail_share>0.?end-first:end)*cutoff_fraction;
    const double peak=peak_rate();
    double consumed=peak*ramp_area(t,rise);
    if(tail_share>0.){
        const double sustain=tail_rate/(1.-.5*cutoff_fraction);
        const double blend=.095*std::min(first,end-first);
        consumed-=(peak-sustain)*ramp_area(t-first+.5*blend,blend);
        consumed-=sustain*ramp_area(t-end+last,last);
    }else consumed-=peak*ramp_area(t-end+last,last);
    return saturate(consumed);
}

double StoreMotor::capacity(Weapon type){
    const double dry=Avionics::weight_of(type)*(1.-motor_fit(type).fraction);
    // Fitted hot casing mass and a common teaching material.
    return std::max(1.,dry*.16*500.);
}
double StoreMotor::temperature(Weapon type)const{return 15.+wall_j/capacity(type);}

namespace {
void wall_heat(Effector& body,const Air& air,double dt,double kg){
    auto& drive=body.drive;
    if(kg<=0. && drive.supplied_j==0.)return;
    const auto type=body.type;
    const double capacity=StoreMotor::capacity(type);
    const double area=2.*std::numbers::pi*Avionics::body_radius(type)*(.6*Avionics::envelope(type).z);
    // The simulation's source includes a bounded heat share in addition
    // to the exhaust kinetic energy. No real propellant properties enter.
    constexpr double hot_fraction=.048;
    const double supplied=.5*kg*store_exhaust_mps*store_exhaust_mps*hot_fraction/(1.-hot_fraction);
    const double warm=drive.temperature(type)+.5*supplied/capacity;
    const double t=std::max(1.,warm+273.15),sky=std::max(1.,air.temperature_c+273.15);
    const double radiation=.78*5.670374419e-8*(t+sky)*(t*t+sky*sky);
    const double density=std::max(0.,air.density);
    const double convection=6.*density+8.*std::sqrt(density*(body.vel-air.wind).length());
    const double exchange=-std::expm1(-dt*area*(radiation+convection)/capacity);
    const double lost=(warm-air.temperature_c)*capacity*exchange;
    drive.wall_j+=supplied-lost;
    drive.supplied_j+=supplied;
    drive.shed_j+=lost;
}
}

double Effector::mass_kg() const {
    if(type==Weapon::gun)return gun_type(gun).projectile_kg;
    if(attached_to>=0 && retained_kg>0.)return retained_kg;
    return Avionics::weight_of(type)*(1.-motor_fit(type).fraction*(1.-saturate(reserve)));
}

void advance_motor(Effector& body,const Air& air,double dt){
    const auto fit=motor_fit(body.type);
    body.thrust_n=body.motor=body.plume=0.;
    if(dt<=0. || !fit.fraction || body.test_body || body.attached_to>=0)return;
    const double initial=body.mass_kg();
    if(!body.stopped_motor() && body.reserve>0.){
        auto& drive=body.drive;
        const double next=std::min(drive.elapsed+dt,fit.duration());
        const double used=next>=fit.duration()?body.reserve:
            std::clamp(fit.consumption(next)-fit.consumption(drive.elapsed),0.,body.reserve);
        body.reserve-=used;
        drive.elapsed=next;
        body.motor=saturate(used/(dt*fit.peak_rate()));
        body.plume=body.motor*fit.smoke;
    }
    const double final=body.mass_kg();
    // One shared game scale fitted to the legacy no-target trials.
    // See store_flight::legacy_bench. No contact time enters this fit.
    body.thrust_n=store_exhaust_mps*(initial-final)/dt;
    body.drive.impulse_ns+=body.thrust_n*dt;
    wall_heat(body,air,dt,initial-final);
    const Vec axis=body.forward();
    body.vel+=axis*(store_exhaust_mps*std::log(initial/final));
    // Integrate quadratic drag in the moving air mass. The analytic
    // factor cannot reverse the relative velocity on a coarse step.
    const Vec relative=body.vel-air.wind;
    const double drag=.5*std::max(0.,air.density)*fit.drag_m2*relative.length()*dt/final;
    body.vel-=relative*(drag/(1.+drag));
}

namespace {
// One smooth compressibility shoulder for the simulator's generic metal
// rounds. This is a display fit shared by all feeds, not a firing table.
double exercise_drag(double mach){
    const double d=(mach-1.)/.285;
    return .225+.169/(1.+d*d);
}
}
GunTravel gun_travel(const GunType& type,Vec velocity,const Air& air,double dt){
    if(!(dt>0.) || !std::isfinite(dt))return {{},velocity};
    const Vec gravity_step{0.,-gravity*dt,0.};
    const auto u=velocity+gravity_step*.5-air.wind;
    const double speed=u.length();
    const double radius=type.bore_mm*.0005;
    const double mass=type.projectile_kg;
    const double factor=.5*std::max(0.,air.density)*std::numbers::pi*radius*radius*speed*dt/mass;
    const double mach=speed/std::max(1.,air.sound_mps);
    const double midpoint=mach/(1.+.5*factor*exercise_drag(mach));
    const double drag=factor*exercise_drag(midpoint);
    // Exact quadratic decay at this density and midpoint form factor.
    // Half gravity kicks and trapezoidal travel give one work identity,
    // including a following wind, even in the last fractional step.
    const auto loss=u*(drag/(1.+drag));
    const auto exit=velocity+gravity_step-loss;
    const auto mean=(velocity+exit)*.5;
    return {mean*dt,exit,mass*loss.dot(mean-air.wind),-mass*loss.dot(air.wind)};
}

void travel_round(Effector& o,const Mission& m,Terrain& terrain,double time,double dt){
    if(!(dt>0.))return;
    if(o.test_body && !m.test.gun_air){
        o.path_m+=(o.vel-Vec{0.,.5*gravity*dt,0.}).length()*dt;
        o.pos=free_fall(o.pos,o.vel,dt);
        return;
    }
    const auto air=air_at(m,o.pos,time,terrain.surface(o.pos.lat,o.pos.lon));
    const auto step=gun_travel(gun_type(o.gun),o.vel,air,dt);
    o.pos=step.delta.added_to(o.pos);
    o.vel=step.exit;
    o.drag_j+=step.drag_j;
    o.wind_j+=step.wind_j;
    o.path_m+=step.delta.length();
}

SightAngles sight_angles(Vec local,double yaw,double pitch){
    if(local.squared()<1.e-12)return {0.,0.,180.};
    const auto d=local.normalized();
    const auto sight=-Frame{yaw,pitch,0.}.back;
    const double angle=std::atan2(d.cross(sight).length(),std::clamp(d.dot(sight),-1.,1.));
    return {std::atan2(d.x,-d.z)/radians,std::atan2(d.y,std::hypot(d.x,d.z))/radians,angle/radians};
}

const char* StoreSignal::cause() const {
    switch(gap){
    case SignalGap::power:return "power";
    case SignalGap::cue:return "reference";
    case SignalGap::illumination:return "illumination";
    case SignalGap::view:return "view";
    case SignalGap::terrain:return "terrain";
    case SignalGap::contrast:return "contrast";
    case SignalGap::aperture:return "aperture";
    default:return "";
    }
}

const char* StoreSignal::name() const {
    switch(source){
    case SignalSource::external:return "illumination";
    case SignalSource::echo:return "active";
    case SignalSource::heat:return "infrared";
    case SignalSource::imager:return "imaging";
    case SignalSource::link:return "carrier";
    case SignalSource::decoy:return "decoy";
    default:return "none";
    }
}

namespace {
// A projection into the same unit disc as the handbook. The sight only
// sees light and airborne reports. It never receives a fallback position
// from an undetected aircraft.
struct View {
    DetectorField field;
    struct Emitter {SignalSource source; Vec velocity; double range;};
    std::array<Emitter,DetectorField::max_points> emitters{};
    StoreSignal report{};
    Vec forward{},right{},down{};
    double brightness=0.;
    static constexpr double edge=receiver_edge;
    static constexpr double scale2=receiver_scale2;
    explicit View(const Effector& article){
        report.gap=SignalGap::cue;
        forward=article.forward();
        const Vec vertical=article.up.squared()>.5?article.up:
            std::abs(forward.y)<.95?Vec{0.,1.,0.}:Vec{1.,0.,0.};
        right=forward.cross(vertical).normalized();
        down=forward.cross(right);
    }
    double visibility(Vec ray)const{
        return saturate((forward.dot(ray.normalized())-edge)/(1.-edge));
    }
    void add(SignalSource source,Vec offset,Vec velocity,double flux){
        if(!(flux>0.) || field.count==field.points.size())return;
        const double range=offset.length();
        if(range<1.e-6)return;
        const Vec direction=offset/(range*std::sqrt(scale2));
        const size_t i=field.count;
        field.add(direction.dot(right),direction.dot(down),flux);
        if(field.count>i){
            emitters[i]={source,velocity,range};
            brightness+=flux;
        }
    }
    StoreSignal measured(const DetectorReading& read,double response,const ReceivedLight& received)const{
        // After the pupil closes, the electrical output may still decay.
        // A residual voltage alone is not a fresh spatial observation.
        if(!(brightness>.045))return report;
        auto dark=report;
        if(dark.source==SignalSource::none)dark.gap=SignalGap::aperture;
        if(!(read.response>0.) || !(response>0.))return dark;
        double lit=0.,total=0.,distance=0.,peak=0.;
        Vec motion{};
        SignalSource source=SignalSource::none;
        for(size_t i=0;i<field.count;++i){
            const double strength=received[i];
            if(!(strength>1.e-12))continue;
            const auto& emitter=emitters[i];
            lit+=field.points[i].intensity;
            total+=strength;
            distance+=emitter.range*strength;
            motion+=emitter.velocity*strength;
            if(strength>peak){peak=strength;source=emitter.source;}
        }
        if(!(lit>.045) || !(total>0.))return dark;
        const Vec transverse=(right*read.x+down*read.y)*std::sqrt(scale2);
        const Vec ray=forward*std::sqrt(std::max(0.,1.-transverse.squared()))+transverse;
        return {source,ray*(distance/total),motion/total,response};
    }
};

// Broad-band thermal contrast referred to a virtual hot source. Temperatures
// are in kelvin inside this relative radiation measurement. Gas composition,
// spectral response and optical transmission are intentionally approximate.
double radiance(double celsius,double ambient){
    const auto fourth=[](double t){const auto t2=t*t;return t2*t2;};
    const double background=fourth(std::clamp(ambient+273.15,160.,340.));
    const double source=fourth(std::clamp(celsius+273.15,160.,1600.));
    return saturate((source-background)/(fourth(890.)-background));
}

View view_from(const World& world,const Effector& body,const AircraftSlot& carrier,
               const AircraftSlot& subject){
    View scene(body);
    const auto kind=receiver(body.type);
    if(kind==Receiver::none || !subject.alive() || body.test_body || body.attached_to>=0 ||
       body.offline() || body.charge<=0. || body.target!=subject.id)return scene;
    const auto& v=carrier.avionics;
    const auto* track=v.target();
    const bool radio=radio_store(body.type);
    const bool assisted=radio && carrier.alive() && carrier.scanner_drive(false)>0. &&
        ((v.locked && radio_store(v.selected_weapon())) || (v.lock_request && v.supported==subject.id)) &&
        v.track==subject.id &&
        track && track->id==subject.id && !track->shared &&
        !track->friendly && track->signal>0. && track->age<.41;
    if(kind==Receiver::reflected && !assisted){
        scene.report.gap=SignalGap::illumination;
        return scene;
    }
    scene.report.gap=SignalGap::view;
    const Vec delta=Vec::between(body.pos,subject.geo());
    const auto basis=subject.frame();
    const auto look=basis.body(-delta.normalized());
    const auto motion=Motion::flight(subject.flight);
    if(radio){
        // Project the present airframe, keeping the actual intact areas
        // and their first moment. The external path and the return path
        // can be obscured independently.
        Vec moment{};
        double sum=0.;
        for(int i=Keel;i<Pylon0;++i){
            const auto& part=subject.structure.part(i);
            if(!part.active || part.detached || part.internal_engine || gear_part_id(i))continue;
            const auto h=part.half;
            const double projected=4.*(std::abs(look.x)*h.y*h.z+std::abs(look.y)*h.x*h.z+
                                          std::abs(look.z)*h.x*h.y);
            const double area=std::max(0.,projected-part.opened_m2);
            moment+=subject.structure.material_point(i,part.center)*area;
            sum+=area;
        }
        if(sum>0.){
            const auto center=moment/sum;
            const auto offset=delta+basis.world(center);
            const double visible=scene.visibility(offset);
            const auto point=offset.added_to(body.pos);
            if(visible>0.)scene.report.gap=SignalGap::terrain;
            if(visible>0. && !world.terrain_masked(body.pos,point) &&
               (kind==Receiver::active || !world.terrain_masked(carrier.geo(),point))){
                const auto path=transmission(world.mission,body.pos,point,world.time());
                scene.report.gap=SignalGap::contrast;
                const auto incident=kind==Receiver::active ? path.radio :
                    transmission(world.mission,carrier.geo(),point,world.time()).radio;
                const double intensity=visible*(sum/(sum+6.))*incident*path.radio/(1.+offset.squared()/36.e6);
                scene.add(kind==Receiver::active?SignalSource::echo:SignalSource::external,offset,
                          motion.point_velocity(center),intensity);
            }
        }
        if(kind==Receiver::active && assisted && scene.brightness<=.045){
            const auto offset=Vec::between(body.pos,track->position)+track->velocity*track->age;
            if(scene.forward.dot(offset)>0. && !world.terrain_masked(carrier.geo(),body.pos))
                scene.report={SignalSource::link,offset,track->velocity,saturate(track->signal)};
        }
    }else{
        // Each visible hot component projects its own optical spot. A
        // mountain may obscure one engine while another remains exposed.
        const auto channel=kind==Receiver::imaging?SignalSource::imager:SignalSource::heat;
        const double sky=world.mission.hour>6 && world.mission.hour<19?.153:.062;
        const double facing=.35+.65*std::max(0.,look.z);
        bool lit=false;
        auto emit=[&](Vec local,double strength){
            if(!(strength>0.))return;
            lit=true;
            const auto offset=delta+basis.world(local);
            const double visible=scene.visibility(offset);
            if(!(visible>0.))return;
            const auto point=offset.added_to(body.pos);
            if(world.terrain_masked(body.pos,point)){
                if(scene.report.gap==SignalGap::view)scene.report.gap=SignalGap::terrain;
                return;
            }
            scene.report.gap=SignalGap::contrast;
            const auto path=transmission(world.mission,body.pos,point,world.time());
            const double contrast=saturate(strength*path.infrared-(offset.y<0.?.17:sky));
            scene.add(channel,offset,motion.point_velocity(local),visible*contrast/(1.+offset.squared()/36.e6));
        };
        for(int i=0;i<subject.spec.engine_count;++i){
            const int id=engine_part(i);
            const auto& part=subject.structure.part(id);
            if(!part.active || part.detached)continue;
            const auto& engine=subject.flight.engines[i];
            const double glow=.56*radiance(engine.egt_c,subject.flight.static_air_c)+(engine.afterburner?.61:0.);
            emit(subject.structure.material_point(id,part.center+Vec{0.,0.,.8*part.half.z}),glow*facing);
        }
        for(int i=Keel;i<Pylon0;++i){
            const auto& part=subject.structure.part(i);
            if(!part.active || part.detached || part.fire<=0. || gear_part_id(i))continue;
            emit(part.breached?part.breach:subject.structure.material_point(i,part.center),part.fire);
        }
        if(!lit)scene.report.gap=SignalGap::contrast;
    }
    // Emissions in the same band share the optical field. A brighter
    // transient can shift the displayed centre without replacing a target
    // with a truth reference to a decoy.
    for(const auto& lure:world.decoys){
        if(lure.owner!=subject.id || lure.hot==radio)continue;
        const Vec offset=Vec::between(body.pos,lure.pos);
        const double visible=scene.visibility(offset);
        if(visible<=0. || world.terrain_masked(body.pos,lure.pos))continue;
        const auto path=transmission(world.mission,body.pos,lure.pos,world.time());
        const double light=std::exp(-lure.age)*(radio?path.radio*path.radio:path.infrared);
        const double value=visible*light/(1.+offset.squared()/36.e6);
        if(value>.045)scene.add(SignalSource::decoy,offset,lure.vel,value);
    }
    return scene;
}
}

StoreSignal observe_store(const World& world,const Effector& body,const AircraftSlot& carrier,
                          const AircraftSlot& subject){
    const auto scene=view_from(world,body,carrier,subject);
    ReceivedLight received{};
    const auto reading=body.detector.expose(receiver_layout(body.type),scene.field,nullptr,&received);
    return scene.measured(reading,reading.response,received);
}

void sample_receiver(const World& world,Effector& article,const AircraftSlot& carrier,double ambient_c,double dt){
    auto& unit=article.detector;
    const auto& layout=receiver_layout(article.type);
    if(layout.pattern==ReceiverLayout::none || article.test_body)return;
    const bool on=!article.offline() && article.charge>0. && unit.energy>0.;
    if(!on){
        article.target=-1;article.charge=0.;article.sample={};article.sample.gap=SignalGap::power;
    }
    if(unit.pending_s+dt+1.e-11<DetectorState::step_s){
        unit.pending_s+=dt;
        return;
    }
    // A powered rail may hand over between exposures. Accept the first
    // free sample on the sensor clock. The safety interlock has its own
    // state and cannot blind the receiver while the two bodies separate.
    const bool acquiring=article.target>=0 && on;
    auto scene=acquiring?view_from(world,article,carrier,*world.slots.at(article.target)):View(article);
    scene.field.powered=on;
    scene.field.ambient=ambient_c;
    ReceivedLight received{};
    unit.advance(layout,scene.field,dt,acquiring?&received:nullptr);
    article.charge=on?saturate(unit.energy/DetectorState::capacity_j):0.;
    if(article.charge<=0.)article.target=-1;
    article.tracking_sample=acquiring;
    if(acquiring && article.target>=0)article.sample=scene.measured(unit.reading,unit.output,received);
    else{
        const auto gap=article.sample.gap;
        article.sample={};
        article.sample.gap=article.charge<=0.?SignalGap::power:gap==SignalGap::none?SignalGap::cue:gap;
    }
}

// One mechanical work allowance for the entire family of virtual test
// articles. This is a game scale. It is neither a charge weight nor a
// chemical yield. The historical mass includes the case and other hardware.
double BurstFit::energy_j()const{
    // Preserve the scale of the original heavy exercise article, but
    // interpolate continuously on the accounted inventory. No TNT data.
    constexpr double reference_j=1.76e8,reference_kg=40.;
    return reference_j*(inventory_kg/reference_kg);
}

BurstFit burst_fit(Weapon w){
    const auto* module=payload(w);
    if(!module)return {};
    // Unknown assemblies use a common fraction of the fitted dry load.
    // Do not back-fill the historical catalogue with this estimate.
    const double dry=Avionics::weight_of(w)*(1.-motor_fit(w).fraction);
    const double inventory=module->assembly_kg>0.?module->assembly_kg:dry*.12;
    switch(w){
    case Weapon::r60:case Weapon::r73:return {inventory,.35,Spread::rods};
    case Weapon::aim7f:case Weapon::r27:case Weapon::r27t:return {inventory,.58,Spread::continuous};
    case Weapon::aim7:case Weapon::aim9l:case Weapon::aim9m:case Weapon::aim9x:
        return {inventory,0.,Spread::annular};
    case Weapon::mica:case Weapon::mica_ir:return {inventory,0.,Spread::focused};
    default:return {inventory,0.};
    }
}

namespace {
// The outer drawings are fitted independently of the load-bearing
// frames and displaced volume. Cache the undeformed drawing only.
// Position, support, holes and missing cells are live on each visit.
constexpr int max_facing_strips=24;
struct FacingEdge { Vec bottom,above; };
using FacingRow=std::array<FacingEdge,max_facing_strips+1>;
template<int Strips,size_t N>
std::array<FacingRow,N> prepare_facing(const ShellProfile::Section (&rows)[N]){
    static_assert(Strips>0 && Strips<=max_facing_strips);
    std::array<FacingRow,N> result{};
    const auto profile=ShellProfile{rows};
    for(size_t k=0;k<N;++k){
        const auto& r=rows[k];
        for(int i=0;i<=Strips;++i){
            const double x=-std::cos(std::numbers::pi*i/Strips);
            const auto u=std::abs(x)<1.e-12?0.:std::copysign(std::pow(std::abs(x),r.power),x);
            const auto a=profile.point(r,u,-1.);
            result[k][i]={a,profile.point(r,u,1.)-a};
        }
    }
    return result;
}

struct FacingProfile {
    std::span<const FacingRow> rows{};
    size_t forward=0,rear=0;
    int strips=0;
};
FacingProfile facing_profile(std::string_view id){
#include "aircraft/store-barrels.inc"
    return {};
}

void facing_cells(std::vector<SkinCell>& cells,const Structure& body,int id,
                  std::span<const FacingRow> rows,int strips){
    const auto& part=body.part(id);
    if(!part.active || part.detached)return;
    const auto& damage=body.volume(id);
    const int layers=damage.lost?MaterialGrid::across:1;
    struct Corner { Vec rest,posed; };
    // Sample every second vertex of the visual ring. Each side
    // of a cell shares the transformed corners of its neighbours.
    constexpr int max_points=(max_facing_strips+1)*(MaterialGrid::across+1);
    std::array<Corner,max_points> rings[2];
    for(size_t k=0;k<rows.size();++k){
        auto& row=rings[k%2];
        for(int i=0;i<=strips;++i){
            const auto& edge=rows[k][i];
            for(int j=0;j<=layers;++j){
                const Vec p=edge.bottom+edge.above*(double(j)/layers);
                row[i*(layers+1)+j]={p,body.material_point(id,p)};
            }
        }
        if(!k)continue;
        for(int i=0;i<strips;++i)for(int j=0;j<layers;++j){
            SkinCell cell;
            Vec centre{};
            for(int bit=0;bit<8;++bit){
                const int at=(i+(bit&1))*(layers+1)+j+((bit>>1)&1);
                const auto& corner=rings[(k-1+(bit>>2))%2][at];
                cell.point[bit]=corner.posed;
                if(damage.lost)centre+=corner.rest*.125;
            }
            if(damage.lost){
                cell.bearing_cell=MaterialGrid::at(part,centre);
                if(damage.strain[cell.bearing_cell]>=1.f)continue;
            }
            cell.fit(id);
            cells.push_back(cell);
        }
    }
}
}

std::vector<SkinCell> receiver_skin(const Structure& body,const FlightState& state,double gear){
    auto cells=collision_skin(body,state,gear);
    const auto f=facing_profile(body.spec().id);
    if(f.rows.empty())return cells;
    // Replace the provisional barrel cells. Rails, engines, control
    // surfaces, wheels and wings retain their current posed geometry.
    std::erase_if(cells,[](const auto& cell){return cell.bounds.part>=Keel && cell.bounds.part<=Tail;});
    cells.reserve(cells.size()+(f.rows.size()-1)*f.strips);
    facing_cells(cells,body,Keel,f.rows.subspan(f.forward,f.rear-f.forward+1),f.strips);
    facing_cells(cells,body,Nose,f.rows.first(f.forward+1),f.strips);
    facing_cells(cells,body,Tail,f.rows.subspan(f.rear),f.strips);
    return cells;
}

StoreContact store_contact(const std::vector<SkinCell>& skin,Vec from,Vec to,Vec old_tip,Vec tip,
                           double armed_fraction,bool allow_proximity){
    StoreContact result{sweep_skin(skin,from+old_tip,to+tip)};
    if(!allow_proximity || armed_fraction>1.)return result;
    const double begin=std::max(0.,armed_fraction);
    // Exercise clearance from the visible nose. Both flight and the
    // handbook use this simplified swept shell, not a real fuze beam.
    const double clearance=store_clearance(tip.length());
    auto field=sweep_skin(skin,from+(to-from)*begin,to,clearance);
    if(field.part>=0){
        field.fraction=begin+(1.-begin)*field.fraction;
        if(field.fraction<result.surface.fraction)result={field,true};
    }
    return result;
}

ShellStock RoundLoad::stock(const GunType& type,const SectionMaterial& stock)const{
    if(type.resolve(kind)==RoundKind::solid)return {};
    // The exercise borrows the existing generic fitting alloy. Deforming
    // a hollow body spends real work even when it remains in one piece.
    return {stock.young,std::max(0.,type.projectile_kg*stock.specific_work()-spent_j)};
}

RoundRelease round_release(const GunType& gun,RoundKind kind,Vec axis,double carried_j,
                           double reduced_kg,double density){
    RoundRelease out;
    const auto mode=gun.resolve(kind);
    if(mode==RoundKind::solid)return out;
    // A deliberately synthetic common reserve per kg, referenced to
    // the legacy trial at rest in still air. No explosive equivalent,
    // cartridge composition, or historical fill is inferred.
    const double reference=gun_type(0).speed_mps;
    const double mass=gun.projectile_kg;
    const double radius=.0005*gun.bore_mm;
    out.reserve_j=.5*mass*reference*reference;
    // Use the residual *relative* momentum. The complementary share of
    // the two-body kinetic energy remains in the moving receiver.
    const double share=saturate(reduced_kg/mass);
    out.recoil_j=carried_j*(1.-share);
    const auto drift=axis.normalized()*std::sqrt(2.*carried_j*share/mass);
    out.medium={mass,4.*std::numbers::pi*radius*radius,std::max(0.,density),
                drift,true,mode==RoundKind::incendiary?.25*out.reserve_j:0.};
    return out;
}

StoreReaction receive_store(Structure& body,const FlightState& state,double gear,
                            const std::vector<SkinCell>& skin,const StoreContact& encounter,
                            Weapon model,int gun,Vec direction,Vec relative,double reduced_kg,bool active,const StoreDamage& wear,RoundLoad load){
    StoreReaction result;
    if(encounter.surface.part<0)return result;
    const Vec point=encounter.surface.surface;
    const auto outline=Avionics::envelope(model);
    if(!encounter.proximity){
        const double radius=model==Weapon::gun?.0005*gun_type(gun).bore_mm:Avionics::body_radius(model);
        const double length=2.*(body.spec().length_m+body.spec().span_m+outline.z);
        // A single traversal in the pose at first contact. Material travel
        // does not depend on the length of a simulation tick.
        result.kinetic_j=.5*reduced_kg*relative.squared();
        const auto stock=model==Weapon::gun?load.stock(gun_type(gun),section_material(body.spec(),Pylon0)):ShellStock{};
        result.contact=cross_sections(body,skin,point,point+relative.normalized()*length,
                                      radius,result.kinetic_j,reduced_kg,stock);
        if(result.contact.samples.empty())return result;
        if(model==Weapon::gun){
            if(!result.contact.fractured)return result;
            // Freeze the receiving pose during the short pass. The
            // column solver consults live openings and surviving cells.
            const Vec axis=relative.normalized();
            result.origin=point+axis*result.contact.last_m;
            result.round=round_release(gun_type(gun),load.kind,axis,result.contact.carried_j,
                                       reduced_kg,store_air_density(state));
            for(const auto& cell:skin)
                result.reach=std::max(result.reach,(cell.bounds.center-result.origin).length()+cell.bounds.half.length());
            result.source_j=result.round.radial_j();
            result.burst=body.burst(skin,result.origin,axis,result.reach,result.source_j,0.,
                                    {},Spread::uniform,result.round.medium);
            return result;
        }
    }
    if(!active)return result;
    const auto effect=burst_fit(model);
    const double inventory=effect.energy_j();
    if(!(inventory>0.))return result;
    // Contact is measured at the outside surface. The local work source
    // is the centre of the illustrated load, in both display and flight.
    const double position=module_station(model);
    const auto datum=encounter.proximity?encounter.surface.local:point-direction*Avionics::nose(model);
    result.origin=datum-direction*position;
    result.casing=wear;
    const auto metal=section_material(body.spec(),Pylon0);
    const double u=(position-Avionics::axial_offset(model))/outline.z;
    const int collar=u<store_stations[1]?0:u<store_stations[2]?1:2;
    const double stock=StoreDamage::capacity(model,metal,collar);
    const double elastic=.5*stock*metal.yield/(metal.young*metal.work_strain());
    result.case_j=std::min(inventory,stock*(1.-wear.strain[collar])+elastic);
    result.casing.deform(model,metal,{0.,0.,position},result.case_j,collar);
    result.source_j=inventory-result.case_j;
    if(!result.casing.broken() || !(result.source_j>0.))return result;
    // Trace up to the bounds of the actual receiver. This is a geometric
    // cut-off for the samples, not a type-specific damage radius.
    const auto refresh=result.contact.samples.empty()?std::vector<SkinCell>{}:receiver_skin(body,state,gear);
    const auto& current=result.contact.samples.empty()?skin:refresh;
    for(const auto& cell:current)
        result.reach=std::max(result.reach,(cell.bounds.center-result.origin).length()+cell.bounds.half.length());
    result.burst=body.burst(current,result.origin,direction,result.reach,result.source_j,
                            effect.ring,point-result.origin,effect.distribution,
                            burst_medium(model,store_air_density(state)));
    return result;
}
} // namespace aircombat
