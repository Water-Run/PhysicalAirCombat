// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/flight.hpp>
#include <algorithm>
#include <cmath>
#include <stdexcept>

namespace aircombat {
namespace {
constexpr double wind[]={0.,1.14,3.28,7.51};
double speed(const FlightState& f){return std::hypot(f.east_mps,f.north_mps);}
}

World::World(std::string root,Terrain& terrain,const Mission& config)
    : mission(config),ground(terrain),root_(std::move(root)) {
    if (mission.runway<0 || mission.runway>=int(runways().size()) ||
        mission.players<1 || mission.players>8 || mission.hour<0 || mission.hour>=24 ||
        mission.fuel<0 || mission.fuel>1 || unsigned(mission.weather)>3 || unsigned(mission.scenario)>8)
        throw std::invalid_argument("Invalid scenario");
    const auto& runway=runways()[mission.runway];
    const auto scenario=mission.scenario;
    const bool from_ground=scenario==Scenario::cold || scenario==Scenario::runway;
    auto add_slot=[&](const std::string& model,Control control,int team,double ahead,
                      double right,double alt,double course,double tas,bool approach=false) -> AircraftSlot& {
        const auto& spec=airframe(model);
        Start s;
        s.aircraft=model;
        const auto g=runway.point(ahead,right);
        s.latitude_deg=g.lat; s.longitude_deg=g.lon;
        s.ground_m=ground.surface(g.lat,g.lon);
        s.heading_deg=wrap_deg(course);
        s.airborne=alt>0; s.hot=scenario!=Scenario::cold || s.airborne;
        s.altitude_m=std::max(s.ground_m+320.,runway.threshold.alt+alt);
        if(approach)s.altitude_m=runway.threshold.alt+alt;
        s.fuel=mission.fuel;
        s.tas_mps=tas;
        const double breeze=wind[int(mission.weather)];
        s.wind_north_mps=-.741*breeze;s.wind_east_mps=.671*breeze;
        Avionics a;
        a.set_loadout(mission,spec);
        const auto weights=a.weight();
        s.store_kg=weights[0]+weights[1];
        if(s.airborne && s.fuel>.01){
            if(auto balanced=Dynamics::trim(root_,s))s=*balanced;
        }
        const int id=int(slots.size());
        auto obj=std::make_unique<AircraftSlot>(id,team,control,root_,s,mission);
        if (approach){
            obj->commands.gear_down=true;
            obj->commands.flaps=.5;
            obj->task.waypoint=runway.point(195.);
        } else {
            obj->task.waypoint=runway.point(ahead+34000.,4500.,2100.);
        }
        obj->avionics.radar=s.hot;
        if(scenario==Scenario::intercept || scenario==Scenario::duel)obj->command("mode",2.);
        if(scenario==Scenario::range)obj->command("mode",7.);
        slots.push_back(std::move(obj));
        return *slots.back();
    };
    for(int i=0;i<mission.players;++i) {
        const bool opposing=scenario==Scenario::duel && (i%2);
        const bool landing=scenario==Scenario::approach;
        const double ahead=from_ground ? 150.+i*62. : landing ? -6800.-i*1360. :
                             opposing ? 32100.+i*407. : 4600.-i*516.;
        const double right=from_ground||landing ? 0. : (i%2?1.:-1.)*i*171.;
        const double height=from_ground ? 0. : landing ? 365.+i*80. : 2410.+i*76.;
        add_slot(i%2?(mission.aircraft=="F-20"?"MiG-29A":"F-20"):mission.aircraft,
                 i?Control::remote:Control::pilot,opposing?1:0,ahead,right,height,
                 runway.heading_deg+(opposing?180:0),landing?115.:170.,landing);
    }
    practice=runway.point(12700.,-460.);
    practice.alt=ground.surface(practice.lat,practice.lon)+2.;
    if(scenario==Scenario::range) slots.front()->task.waypoint=practice;
    if(scenario==Scenario::formation || scenario==Scenario::intercept) {
        auto& wing=add_slot(mission.wingman,Control::computer,0,4450.,147.,2418.,runway.heading_deg,170.);
        wing.task.leader=0;
        if(scenario==Scenario::formation) {
            auto& wing2=add_slot(mission.opponent,Control::computer,0,4410.,-163.,2412.,runway.heading_deg,170.);
            wing2.task.leader=0;
        }
    }
    if(scenario==Scenario::intercept || (scenario==Scenario::duel && mission.players==1)) {
        auto& opponent=add_slot(mission.opponent,Control::computer,1,scenario==Scenario::duel?9625.:27100.,
             475.,2580.,runway.heading_deg+180.,175.);
        if(scenario==Scenario::intercept) {
            auto& two=add_slot(mission.wingman,Control::computer,1,27400.,-545.,2480.,runway.heading_deg+180.,175.);
            two.task.leader=opponent.id;
        }
    }
    record("spawn",*slots[0]);
    // This exercise begins with the residual energy of a local overload.
    // Its direction and the surviving load paths determine what fails.
    if(scenario==Scenario::damage)
        fault(0,(mission.seed&1)?RootL:RootR,.528+.012*(mission.seed%7));
}

AircraftSlot& World::at(int id){
    if(id<0 || id>=static_cast<int>(slots.size())) throw std::invalid_argument("Unknown seat");
    return *slots[id];
}
void World::record(std::string name,const AircraftSlot& actor,int target,int part,double value,
                   Weapon weapon,std::optional<Geo> point){
    if(history.size()>=1024)history.erase(history.begin(),history.begin()+256);
    history.push_back({tick,actor.id,target,part,std::move(name),value,point.value_or(actor.geo()),weapon});
}

void World::issue(int id,const InputFrame& input) {
    auto& a=at(id);
    if(a.control==Control::computer || !a.modes) throw std::invalid_argument("Seat has no manual control");
    a.input=input;
}
void World::set_control(int id,Control driver){
    auto& a=at(id);
    if(driver!=Control::computer && !a.modes)throw std::invalid_argument("AI-only aircraft");
    a.control=driver;
    a.input={}; a.input.touch.throttle=a.commands.stick.throttle;
    a.mobile=MobileControls{}; a.task.autopilot=false; a.avionics.trigger=false;
    record("ownership",a,-1,-1,int(driver));
}
void World::assign(int id,Intent intent,double seconds){
    auto& a=at(id);
    if (a.control!=Control::computer || int(intent)<0 || int(intent)>int(Intent::land))
        throw std::invalid_argument("Invalid aircraft intent");
    a.task.assigned=intent;
    a.task.intent_until=time()+std::clamp(seconds,.1,120.);
    record("order",a,-1,-1,static_cast<int>(intent));
}
void World::command(int id,std::string_view name,double value) {
    auto& a=at(id);
    if(!a.alive())return;
    if(name=="flare" || name=="chaff") {
        auto& v=a.avionics;
        if(time()-v.last_flare<.23 || a.flight.wow)return;
        const bool flare=name=="flare";
        int& count=flare?v.flares:v.chaff;
        if(count<1)return;
        --count;
        v.last_flare=time();
        decoys.push_back({id,flare,a.geo(),a.velocity()*.82+a.frame().world({count%2?8.:-8.,-8.,12.})});
    } else if (name=="home"){
        a.task.waypoint=runways()[mission.runway].point(0,0,25.);
        a.task.waypoint_index=-1;
        a.command("mode",1.);
    } else if (name=="waypoint"){
        const auto& site=runways()[mission.runway];
        a.task.waypoint_index=(a.task.waypoint_index+1)%4;
        constexpr double along[]={38600.,51300.,-8400.,175.},cross[]={4500.,22000.,0.,0.};
        int n=a.task.waypoint_index;
        a.task.waypoint=site.point(along[n],cross[n],n<2?2100.:n==2?465.:8.);
    } else if(name=="jettison"){
        if(a.flight.wow)return;
        for(auto& r:a.avionics.mounts) {
            if(r.state==Rack::loaded){
                r.state=Rack::empty;
                debris.push_back({a.id,-1,a.frame().world(r.location).added_to(a.geo()),
                                  a.velocity(),{0,0,0},{.4,.1,.2}});
            }
        }
        a.avionics.cycle_weapon();
    } else a.command(name,value);
    record(std::string(name),a,-1,-1,value);
}

void World::fault(int id,int part,double severity,bool fire){
    auto& a=at(id);
    if(part<0 || part>=part_count || !a.structure.part(part).active || !std::isfinite(severity))
        throw std::invalid_argument("Invalid airframe station");
    const auto& module=a.structure.part(part);
    a.structure.hit(part,{module.center+module.half*.45, {part%2?-.41:.41,-.74,.38},
                          std::clamp(severity,0.,2.),fire});
    record("failure",a,-1,part,severity);
    separate(a);
}
bool World::terrain_masked(Geo a,Geo b) const {
    const double length=Vec::between(a,b).length();
    const int steps=std::clamp(int(length/300.),3,160);
    for(int i=1;i<steps;++i) {
        const double t=double(i)/steps;
        const double altitude=std::lerp(a.alt,b.alt,t)-t*(1-t)*length*length/12742000.;
        if(altitude>4350.)continue;
        const double lat=std::lerp(a.lat,b.lat,t),lon=std::lerp(a.lon,b.lon,t);
        if(ground.overview(lat,lon)+520.<altitude)continue;
        if(ground.surface(lat,lon)>altitude)return true;
    }
    return false;
}

void World::separate(AircraftSlot& a) {
    const auto frame=a.frame();
    for(const auto& event:a.structure.take_detached()){
        auto& f=a.flight;
        const auto& part=a.structure.part(event.part);
        const int tank=event.part==RootL?0:event.part==RootR?1:-1;
        const double fuel=tank<0?0.:f.tanks_kg[tank];
        auto motion=Motion::flight(f);
        const auto kick=frame.world(event.impulse);
        const double mass=event.mass+fuel;
        Debris piece{a.id,event.part,frame.world(event.offset).added_to(a.geo()),
                     motion.point_velocity(event.offset)+kick,motion.attitude(),event.spin+motion.omega};
        piece.half=part.half;piece.mass=mass;piece.serial=++serial;piece.source_center=part.center;
        debris.push_back(piece);
        a.dynamics.shed(event.mass,part.center,part.half,tank);
        if(tank>=0){f.tanks_kg[tank]=0;f.fuel_kg=std::max(0.,f.fuel_kg-fuel);}
        f.mass_kg=std::max(1.,f.mass_kg-mass);
        // The relative velocity of a separated shard entails the equal and
        // opposite impulse on what remains of the connected airframe.
        const auto recoil=-kick*mass;
        if(a.alive())a.dynamics.impulse(event.offset,frame.body(recoil));
        motion.mass=f.mass_kg;
        motion.apply(event.offset,recoil);
        f.east_mps=motion.velocity.x;f.climb_mps=motion.velocity.y;f.north_mps=-motion.velocity.z;
        f.q_rad_s=motion.omega.x;f.r_rad_s=-motion.omega.y;f.p_rad_s=-motion.omega.z;
        if(event.part>=RootL && event.part<=WingR) {
            const int side=(event.part==RootL||event.part==WingL)?0:1;
            for(auto& r:a.avionics.mounts) if(r.side==side &&
                (event.part<=RootR||std::abs(r.location.x)>a.spec.span_m*.31)) r.state=Rack::damaged;
        }
        record("separation",a,-1,event.part);
    }
    if(a.structure.lost() && a.alive()){
        a.enter_wreck(End::wreck);
        record("structural_loss",a);
    }
}

void World::examine_ground(AircraftSlot& a,const FlightState& old){
    auto& f=a.flight;
    if(f.agl_m>std::max({18.,a.spec.span_m*.57,a.spec.length_m*.65})) {
        a.wheels=false;
        return;
    }
    const auto surface=Floor::sample(ground,a.geo());
    const double sink=std::max(0.,-old.climb_mps);
    if(f.wow && !a.wheels && !surface.water) {
        a.wheels=true; a.previous_sink=sink;
        record("touchdown",a,-1,-1,sink);
        // JSBSim computes spring, damping, friction and contact impulses.
        // The structural solver already receives each actual wheel force.
    }
    if(!f.wow && a.wheels && f.agl_m>a.spec.gear_height_m+.64){
        record("liftoff",a,-1,-1,speed(f));
        a.wheels=false;
    }
    Motion body=Motion::flight(f);
    double energy=0.,peak=0.;
    bool bearing=false;
    int first=-1;
    for(int part=0;part<part_count;++part){
        const auto& section=a.structure.part(part);
        if(!section.active || section.detached)continue;
        if(part>=NoseGear && part<=GearR &&
           (!surface.water || a.systems.state().controls.gear<.4))continue;
        Shape shape{section.center,section.half,part};
        if(f.agl_m>shape.center.length()+shape.half.length()+body.velocity.length()*fixed_dt+1.)
            continue;
        for(int k=0;k<8;++k){
            Vec arm=shape.corner(k)+section.delta[k];
            if(part>=RootL && part<=WingR){
                const auto& wing=a.elastic.state().wing[(part==RootL || part==WingL)?0:1];
                const double t=saturate(std::abs(arm.x)/(a.spec.span_m*.5));
                arm.y+=t*t*wing.bend_m;
            }
            const auto patch=strike_floor(body,surface,arm,.5*section.half.x*section.half.z,
                                          section.half.y,fixed_dt);
            const auto force=patch.impulse.length();
            if(force<1.e-4)continue;
            const Vec local=body.basis.body(patch.impulse);
            a.dynamics.impulse(arm,local);
            a.structure.strike(part,arm,local,.23+.085*section.half.length());
            energy+=.5*patch.speed*force;
            if(force>peak){peak=force;first=part;}
            bearing|=part==Keel || part==Nose || part==Tail || part==MotorL || part==MotorR;
        }
    }
    if(first<0)return;
    f.east_mps=body.velocity.x;f.climb_mps=body.velocity.y;f.north_mps=-body.velocity.z;
    f.q_rad_s=body.omega.x;f.r_rad_s=-body.omega.y;f.p_rad_s=-body.omega.z;
    a.contact_energy=energy;
    if(bearing || surface.water) {
        // A fuselage supported by skin rather than struts now needs the
        // multi-contact body integrator. No prescribed pitch, roll or bounce.
        a.water_contact=surface.water;
        a.enter_wreck(surface.water?End::water:End::wreck);
        record(surface.water?"water":"impact",a,-1,first,sink);
    }else if(tick-a.last_scrape>24) {
        record("scrape",a,-1,first,energy);a.last_scrape=tick;
    }
}

void World::advance_actor(AircraftSlot& a){
    if(!a.alive()){
        const bool on_surface=a.flight.wow;
        const double sink=-a.flight.climb_mps;
        a.advance_free_body(ground,mission);
        if(!on_surface && a.flight.wow && tick-a.last_scrape>32) {
            record(a.water_contact?"water":"impact",a,-1,-1,std::max(0.,sink));
            a.last_scrape=tick;
        }
        separate(a);
        return;
    }
    const FlightState previous=a.flight;
    a.commands.stores_kg=a.avionics.weight();
    try {
        a.steer(mission,ground);
    } catch(const std::exception&) {
        a.flight=previous;
        a.enter_wreck(End::invalid);
        record("flight_fault",a);
        return;
    }
    auto& f=a.flight;
    if(!ground.contains(f.latitude_deg,f.longitude_deg)) {
        a.enter_wreck(End::outside);
        record("outside",a);
        return;
    }
    examine_ground(a,previous);
    a.ground_time=f.wow?a.ground_time+fixed_dt:0;
    if(a.ground_time>1.7 && speed(f)<18. && !a.task.landed && tick>1200 && a.initial.airborne) {
        a.task.landed=true;
        record("landed",a);
    }
    for(int i=0;i<a.spec.engine_count;++i) {
        if(previous.engines[i].running!=f.engines[i].running)
            record(f.engines[i].running?"engine_on":"engine_off",a,-1,i);
    }
    separate(a);
}

void World::update_debris(){
    for(auto& d:debris){
        d.age+=fixed_dt;
        if(d.stopped)continue;
        if(!d.serial)d.serial=++serial;
        Motion body{d.pos,Frame(-d.attitude.y/radians,d.attitude.x/radians,-d.attitude.z/radians),
                    d.vel,d.spin,Motion::box_tensor(d.mass,d.half),d.mass};
        const Vec half=d.half;
        const auto& start=at(d.owner).initial;
        const auto gust=wind_at(mission,d.pos,time());
        const Vec wind{start.wind_east_mps+gust.east,gust.up,-start.wind_north_mps-gust.north};
        const Vec area{half.y*half.z*3.13,half.x*half.z*3.89,half.x*half.y*2.12};
        const double density=1.225*std::exp(-std::max(0.,d.pos.alt)/9200.);
        const double z=ground.surface(body.pos.lat,body.pos.lon);
        const bool close=body.pos.alt-z<half.length()+body.velocity.length()*fixed_dt+.75;
        const auto floor=close?Floor::sample(ground,body.pos):Floor{z,{0,1,0},false};
        const int steps=std::clamp(int(std::ceil((body.omega.length()*half.length()+body.velocity.length())
                                      *fixed_dt/.46)),1,16);
        const double h=fixed_dt/steps;
        bool contact=false;
        for(int sub=0;sub<steps;++sub) {
            body.velocity.y-=gravity*h;
            for(int j=0;j<8;++j){
                const auto local=Shape{{},half,d.part}.corner((j+sub)%8);
                airflow(body,local,area,wind,density,h/8.);
                if(close){
                    auto p=strike_floor(body,floor,local,half.x*half.z*.47,half.y*1.2,h);
                    contact|=p.impulse.squared()>0.;
                }
            }
            body.integrate(h);
        }
        d.pos=body.pos;d.vel=body.velocity;d.attitude=body.attitude();d.spin=body.omega;
        const double speed=d.vel.squared()+d.spin.squared()*half.squared();
        d.rest_time=contact && speed<.0625?d.rest_time+fixed_dt:0.;
        d.stopped=d.rest_time>.76 || (floor.water && d.pos.alt<z-12.);
    }
    // Bound resident debris on long sessions while retaining nearby wreckage.
    std::erase_if(debris,[&](const Debris& d){
        if(d.age<45.)return false;
        return std::none_of(slots.begin(),slots.end(),[&](const auto& a){
            return a->control!=Control::computer && Vec::between(a->geo(),d.pos).squared()<9.e6;
        });
    });
    if(debris.size()>384)debris.erase(debris.begin(),debris.begin()+int(debris.size()-384));
}

void World::contact(AircraftSlot& a,AircraftSlot& b) {
    if(!a.alive() && !b.alive())return;
    const auto gap=Vec::between(a.geo(),b.geo());
    const auto rate=(a.velocity()-b.velocity()).length();
    const double limit=std::hypot(a.spec.span_m,a.spec.length_m)*.67+
                       std::hypot(b.spec.span_m,b.spec.length_m)*.67+rate*fixed_dt;
    if(gap.squared()>limit*limit)return;
    auto body_a=Motion::flight(a.flight),body_b=Motion::flight(b.flight);
    auto included=[](const AircraftSlot& s,int i) {
        const auto& p=s.structure.part(i);
        return p.active && !p.detached &&
               (i<NoseGear || i>GearR || s.systems.state().controls.gear>.51);
    };
    Crossing first;
    for(int i=0;i<part_count;++i)if(included(a,i)) {
        const auto x=Shape::deformed(a.structure,i);
        for(int k=0;k<part_count;++k)if(included(b,k)) {
            auto pair=intersect(body_a,x,body_b,Shape::deformed(b.structure,k),fixed_dt);
            if(!pair || pair->fraction>first.fraction)continue;
            const Vec closing=body_a.point_velocity(pair->arm_a)-body_b.point_velocity(pair->arm_b);
            if(closing.dot(pair->normal)<=0.)continue;
            if(pair->fraction<first.fraction || pair->depth>first.depth)first=*pair;
        }
    }
    if(first.fraction>1.)return;
    const Vec impulse=exchange_impulse(body_a,body_b,first,.086,.358);
    if(impulse.squared()<1.e-7)return;
    const auto transfer=[&](AircraftSlot& actor,const Motion& body,int other,int id,Vec point,Vec j){
        const Vec momentum=body.basis.body(j);
        const auto& cell=actor.structure.part(id);
        const double relative=saturate(1.-cell.mass*body.inverse_mass(point,j.normalized()));
        actor.structure.strike(id,point,momentum*relative,.224+.14*cell.half.length());
        if(actor.alive())actor.dynamics.impulse(point,momentum);
        auto& f=actor.flight;
        f.east_mps=body.velocity.x;f.climb_mps=body.velocity.y;f.north_mps=-body.velocity.z;
        f.p_rad_s=-body.omega.z;f.r_rad_s=-body.omega.y;f.q_rad_s=body.omega.x;
        if(tick-actor.last_collision>18){
            record("collision",actor,other,id,rate,Weapon::none,
                   body.basis.world(point).added_to(actor.geo()));
            actor.last_collision=tick;
        }
    };
    transfer(a,body_a,b.id,first.id_a,first.arm_a,-impulse);
    transfer(b,body_b,a.id,first.id_b,first.arm_b,impulse);
}

void World::update_objectives() {
    const auto& p=*slots.front();
    if(objective!=0)return;
    if(!p.alive()){objective=-1;return;}
    switch(mission.scenario){
    case Scenario::cold: case Scenario::runway:
        if(!p.flight.wow && p.flight.agl_m>180. && p.systems.state().controls.gear<.01)objective=1;
        break;
    case Scenario::approach:
        if(p.task.landed)objective=1;
        break;
    case Scenario::formation:
        if (time()>60. && slots.size()>1 && Vec::between(p.geo(),slots[1]->geo()).length()<550.)objective=1;
        break;
    case Scenario::range: if(practice_hit)objective=1; break;
    case Scenario::intercept: case Scenario::duel:
        if(std::none_of(slots.begin(),slots.end(),[](const auto& obj){return obj->team==1 && obj->alive();}))objective=1;
        break;
    case Scenario::damage: if(p.task.landed)objective=1; break;
    default:break;
    }
    if(objective==1)record("complete",p);
}

void World::step(){
    if (tick%12==0)for(auto& a:slots) if(a->alive())sense(*a);
    if (tick%6==0)for(auto& a:slots)if(a->alive() && a->control==Control::computer)decide(*a);
    for(auto& a:slots)advance_actor(*a);
    for (unsigned i=0;i<slots.size();++i) {
        if(slots[i]->alive())avionics(*slots[i]);
        for(unsigned j=i+1;j<slots.size();++j)contact(*slots[i],*slots[j]);
    }
    update_objects();
    update_debris();
    update_objectives();
    ++tick;
}
void World::advance(unsigned steps){ for(unsigned i=0;i<steps;++i)step(); }
} // namespace aircombat
