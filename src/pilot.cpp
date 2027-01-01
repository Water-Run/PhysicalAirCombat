// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/flight.hpp>
#include <algorithm>
#include <cmath>
#include <limits>
#include <numbers>

namespace aircombat {
namespace {
double clamp_command(double v) {return std::clamp(v,-1.,1.);}
double exp_range(Geo source,Geo target) {
    return Vec::between(source,target).length();
}
double terrain_ahead(Terrain& ground,const AircraftSlot& a){
    double peak=a.flight.ground_m;
    for(double seconds : {2.,5.,9.,15.}) {
        Geo g=(a.velocity()*seconds).added_to(a.geo());
        peak=std::max(peak,ground.surface(g.lat,g.lon));
    }
    return peak;
}
struct Pull {double bank=0.,load=1.;};
// Bank and load factor that rotate the flight path at the given rate while
// carrying the weight. Beyond the available load the turn becomes wider and
// the vertical support is kept.
Pull manoeuvre(const Vec& velocity,const Vec& rate,double available){
    const double speed=std::max(1.,velocity.length());
    const Vec path=velocity*(1./speed);
    const Vec right=path.cross({0.,1.,0.}).normalized();
    const Vec up=right.cross(path);
    const Vec turn=rate.cross(velocity);
    const Vec weight=up*(gravity*up.y);
    const double a=turn.squared(),b=2.*turn.dot(weight);
    const double c=weight.squared()-std::pow(available*gravity,2.);
    const double share=a>1.e-6 && c<0.?std::min(1.,(-b+std::sqrt(b*b-4.*a*c))/(2.*a)):c<0.?1.:0.;
    const Vec force=turn*share+weight;
    return {std::atan2(force.dot(right),force.dot(up))/radians,force.length()/gravity};
}
bool airline(std::string_view id){
    return id.starts_with("B7") || id.starts_with("A3") || id.starts_with("Tu-144");
}
} // namespace

void World::sense(AircraftSlot& actor) {
    auto& v=actor.avionics;
    // A contact persists briefly, with its old position and timestamp. Never
    // refresh a masked track from the game entity's actual movement.
    for(auto& c:v.contacts)c.age+=.1;
    const auto& equipment=actor.structure.effects();
    const bool powered=actor.systems.state().powered && actor.structure.section_health(Nose)>.28;
    const bool radar=v.radar && powered && equipment.radar_health>.16;
    const auto* window=v.irst?installation(actor.model(),"irst"):nullptr;
    const bool thermal_eye=window && powered && v.sensor_cooling>.36 && equipment.infrared_health>.2;
    const Geo eye=actor.geo();
    for(const auto& object:slots) {
        const auto& other=*object;
        if(&actor==&other || !other.alive())continue;
        const Local delta=relative(eye,other.geo());
        const double range=delta.distance();
        if(range>51500.)continue;
        const double offset=std::abs(signed_deg(delta.bearing_deg()-actor.flight.heading_deg));
        const auto path=transmission(mission,eye,other.geo(),time());
        const double vis=path.visible;
        const double size=std::clamp(other.spec.span_m/10.,.51,3.3);
        const bool visual=range<(.55+.45*size)*vis*8550. && offset<138.;
        // Relative detection in a fictional training world. Angular response
        // and finish contribute independently; no absolute RCS signatures.
        const double aspect=signed_deg(other.flight.heading_deg-delta.bearing_deg())*radians;
        const double breadth=.44+.56*std::abs(std::sin(aspect));
        const double finish=other.model()=="F-117A"?.34:other.model()=="SR-71A"?.64:1.;
        const double profile=other.model()=="F-117A"?.48+.52*std::pow(std::abs(std::sin(3*aspect)),4):breadth;
        const double strength=std::sqrt(size*profile*finish);
        const double envelope=v.mode==Mode::vertical?17.:v.mode==Mode::boresight?12.:65.;
        const bool detected=radar && offset<envelope && range<47000.*strength*equipment.radar_health*path.radio;
        if(!visual && !detected && !thermal_eye)continue;
        double thermal=.035;
        for(int e=0;e<other.spec.engine_count;++e) {
            const auto& power=other.flight.engines[e];
            thermal+=.56*saturate((power.egt_c-30.)/585.)+
                     (power.afterburner?.61:0)+other.structure.part(engine_part(e)).fire;
        }
        const double aspectHeat=.35+.65*std::max(0.,std::cos(aspect));
        const double heat=std::min(1.5,thermal)*path.infrared*aspectHeat;
        // The fitted search window observes scene radiance separately from
        // the radar and the pilot. These are relative game display units.
        bool infrared=false;
        if(thermal_eye){
            const auto head=actor.frame().world(actor.structure.material_point(Nose,window->center)).added_to(eye);
            const Vec ray=actor.frame().body(Vec::between(head,other.geo()).normalized());
            const double radiance=heat*v.sensor_cooling*equipment.infrared_health*size/
                (1.+std::pow(range/6000.,2.));
            infrared=ray.z<-.61 && ray.y>-.18 && radiance>.129 && !terrain_masked(head,other.geo());
        }
        if(!infrared && (!(visual||detected) || terrain_masked(eye,other.geo())))continue;
        const Contact report{other.id,other.geo(),other.velocity(),actor.team==other.team,false,visual,
                           detected?strength:0.,heat,0.,infrared};
        auto track=std::find_if(v.contacts.begin(),v.contacts.end(),[&](const Contact& c){return c.id==other.id;});
        if (track==v.contacts.end())v.contacts.push_back(report);
        else *track=report;
    }
    // Delayed formation link: only first-hand detections, never an endless
    // echo of an old shared sighting. No weapon lock on datalink alone.
    if(tick%std::max(1,hz/2)==0 && actor.systems.state().powered) for(const auto& wing:slots) {
        if(wing->team!=actor.team || wing.get()==&actor || !wing->alive() ||
           !wing->systems.state().powered || exp_range(eye,wing->geo())>28000.)continue;
        for(auto c:wing->avionics.contacts) {
            if(c.friendly || c.shared || c.age>.21 || c.id==actor.id)continue;
            auto track=std::find_if(v.contacts.begin(),v.contacts.end(),[&](const Contact& d){return c.id==d.id;});
            if(track!=v.contacts.end() && track->age<.51) continue;
            c.age+=.5; c.shared=true;c.visual=false;c.infrared=false;c.heat=0;c.signal=0;
            if(track==v.contacts.end())v.contacts.push_back(c);else *track=c;
        }
    }
    std::erase_if(v.contacts,[](const Contact& c){return c.age>2.1;});
    if(!v.target())v.selected=-1;
}

void World::decide(AircraftSlot& a){
    auto& f=a.flight;
    auto& cmd=a.commands;
    auto& v=a.avionics;
    auto& task=a.task;
    const double now=time();
    const Geo pos=a.geo();
    const bool civilian=airline(a.model()) || a.spec.role==Role::transport;
    const Runway& field=runways()[mission.runway];
    const double dt=double(std::max(1,hz/20))/double(std::max(1,hz));
    task.time_in_state+=dt;
    bool gun_track=false, landing=false;
    double gun_az_deg=0., gun_el_deg=0.;
    if(now>=task.intent_until)task.assigned=Intent::automatic;
    const bool impaired=a.structure.effects().aero.lift<.87 || a.structure.effects().aero.tail<.81 ||
                        a.structure.effects().engine_health[0]<.35;
    const bool practice=air_encounter(mission.scenario);
    // Without a live bus or anything left to fire the encounter is over.
    const bool spent=v.gun_rounds<=0 && std::none_of(v.mounts.begin(),v.mounts.end(),
        [](const auto& mount){return mount.attached() && mount.selectable();});
    const bool needs_home=impaired || a.systems.state().low_fuel ||
                          (practice && !civilian && !f.wow && (spent || !a.systems.state().powered));
    double closest=std::numeric_limits<double>::infinity();
    const Contact* chosen=nullptr;
    // Choose only among pilot-observable tracks. Distributed assignments
    // avoid dogpiling one opponent in a training round.
    for(const auto& c:v.contacts){
        if(c.friendly || c.age>1.55)continue;
        double cost=exp_range(pos,c.position)*(1.+.3*c.age);
        if(a.task.leader>=0 && c.id%2==0)cost*=1.32;
        if(c.id==v.selected)cost*=.86;
        if(cost<closest){closest=cost;chosen=&c;}
    }

    // Losing sight in a pass does not end the encounter. The pilot turns
    // back towards where the last observed track leads, never towards the
    // actual aircraft, and gives up after half a minute.
    if(practice && chosen){task.sighting=*chosen;task.sighted=now-chosen->age;}
    const double unseen=now-task.sighted;
    if(task.sighting && unseen>30.)task.sighting.reset();
    const Geo expected=task.sighting?(task.sighting->velocity*std::min(unseen,8.)).added_to(task.sighting->position):pos;
    if(task.sighting && !chosen && unseen>8. && exp_range(pos,expected)<1500.)task.sighting.reset();
    const bool search=!chosen && task.sighting && task.leader<0;

    const double peak=terrain_ahead(ground,a);
    const bool avoid=peak+std::max(126.,-f.climb_mps*6.)>f.altitude_m && !f.wow;
    const bool slow=f.cas_mps<85. || f.alpha_deg>a.spec.critical_aoa_deg-3;
    Intent next=task.assigned;
    if(next==Intent::automatic) {
        if(needs_home) next=Intent::return_home;
        else if(avoid || slow)next=Intent::evade;
        else if(practice && !civilian && (chosen || search))next=Intent::observe;
        else next=task.leader>=0?Intent::follow:Intent::patrol;
    }
    if(next!=task.intent) {task.intent=next;task.time_in_state=0;}
    cmd.battery=true;
    if(f.wow && a.life<2)cmd.run=Systems::initial(a.initial).run;
    v.trigger=false;
    v.cannon=false;
    v.armed=false;
    double desired_height=std::max(peak+460.,a.initial.altitude_m);
    double desired_heading=a.initial.heading_deg, desired_speed=a.initial.tas_mps;
    double bank_limit=civilian?23.:44.;
    std::optional<Vec> path_rate;
    // Heading and climb angle are closed separately. The shortest rotation
    // onto an opponent behind leads over the top and spends the speed that
    // the turn needs.
    const auto steer=[&](const Vec& to){
        const Vec v=a.velocity();
        const Vec right=v.cross({0.,1.,0.}).normalized();
        double turn=std::remainder(std::atan2(to.x,-to.z)-std::atan2(v.x,-v.z),2.*std::numbers::pi);
        // Almost opposite: keep turning to the side already banked.
        if(std::abs(turn)>2.6 && std::abs(f.roll_deg)>15. && turn*f.roll_deg<0.)
            turn+=std::copysign(2.*std::numbers::pi,f.roll_deg);
        const double steepest=std::clamp(.6*(f.cas_mps-95.),0.,35.)*radians;
        const double climb=std::clamp(std::atan2(to.y,std::hypot(to.x,to.z)),-35.*radians,steepest);
        return Vec{0.,-turn,0.}+right*(climb-std::atan2(v.y,std::hypot(v.x,v.z)));
    };
    if(next==Intent::follow || next==Intent::join) {
        task.behavior="formation";
        const Contact* leader=nullptr;
        for(const auto& c:v.contacts) if(c.friendly && (c.id==task.leader || !leader)) leader=&c;
        if(leader) {
            const auto delta=Vec::between(pos,leader->position);
            Vec forward=leader->velocity;
            forward.y=0;
            forward=forward.normalized();
            Vec right=forward.cross({0,1,0});
            const auto& start=mission.airborne;
            const double side=a.id%2?1.:-1.;
            const auto station=task.formation_offset.value_or(Vec{
                side*(start?start->lateral:142.),side*(start?start->step:9.),start?start->trail:154.});
            const Vec error=delta-forward*station.z+right*station.x;
            const double cross=error.dot(right), along=error.dot(forward);
            desired_heading=std::atan2(forward.x,-forward.z)/radians+std::clamp(.093*cross,-32.,32.);
            desired_speed=std::clamp(leader->velocity.length()+along*.109,112.,
                                     start?std::max(268.,start->speed+18.):268.);
            desired_height=std::max(peak+370.,leader->position.alt+station.y);
            task.waypoint=leader->position;
        } else {
            task.behavior="rejoin";
            desired_heading=relative(pos,task.waypoint).bearing_deg();
        }
    } else if(next==Intent::observe && chosen && !civilian) {
        const auto rel=relative(pos,chosen->position);
        const Vec to_target=Vec::between(pos,chosen->position);
        const double range=to_target.length();
        const Vec los=range>1.e-3?to_target*(1./range):Vec{0,0,-1};
        const Vec rel_vel=chosen->velocity-a.velocity();
        const double closing=-los.dot(rel_vel);
        task.waypoint=chosen->position;
        task.behavior=chosen->shared?"shared":range>8300.?"bvr":"acm";
        v.selected=chosen->id;
        v.mode=range>8300.?Mode::search:Mode::boresight;
        v.radar=installation(a.model(),"radar")!=nullptr;v.lock_request=true;
        // Two-iteration ballistic lead solution using only the pilot-observable
        // contact position/velocity and the aircraft's own gun muzzle speed.
        double gun_muzzle_mps=gun_type(0).speed_mps;
        for(const auto& feed:v.feeds)if(feed.rounds>0){
            gun_muzzle_mps=gun_type(feed.type).speed_mps;
            break;
        }
        double tof=std::clamp(range/std::max(240.,gun_muzzle_mps+closing),.04,2.4);
        Vec lead=to_target+rel_vel*tof+Vec{0.,.5*gravity*tof*tof,0.};
        tof=std::clamp(lead.length()/gun_muzzle_mps,.04,2.4);
        lead=to_target+rel_vel*tof+Vec{0.,.5*gravity*tof*tof,0.};
        const double lead_dist=std::max(1.,lead.length());
        const Vec body_lead=a.frame().body(lead*(1./lead_dist));
        const double aim_az=std::atan2(body_lead.x,std::max(1.e-4,-body_lead.z))/radians;
        const double aim_el=std::atan2(body_lead.y,std::max(1.e-4,-body_lead.z))/radians;
        const double aim_err=std::hypot(aim_az,aim_el);
        const bool front_hemi=body_lead.z<-.5;
        desired_heading=range<2400. && !chosen->shared
            ? std::atan2(lead.x,-lead.z)/radians
            : rel.bearing_deg();
        const double turn_error=std::abs(signed_deg(rel.bearing_deg()-f.heading_deg));
        const bool stale=chosen->age>.42 || chosen->shared;
        desired_height=std::max(peak+320.,chosen->position.alt+(stale?175.:.0));
        // Speed for the turn is limited. In a tail chase the engine and the
        // drag set the limit, and the surplus grows with the gap to close.
        const double lead_speed=chosen->velocity.length();
        const double surplus=54.+(turn_error<30.?std::clamp((range-1500.)*.03,0.,75.):0.);
        desired_speed=std::clamp(lead_speed+surplus,170.,turn_error<30.?std::max(275.,lead_speed+surplus):275.);
        bank_limit=range>8300.?49.:std::min(78.,48.+.38*std::max(0.,f.cas_mps-85.));
        if(turn_error>64. && range<4300.){
            task.behavior="turn";
            desired_speed=std::max(176.,desired_speed-24.);
        }
        // A short-range sight should not permanently remove a radar
        // contact on the edge of the field of view.
        if(!chosen->visual || turn_error>14.)v.mode=Mode::search;
        if(v.selected_weapon()==Weapon::none || (v.selected_weapon()==Weapon::gun &&
                std::any_of(v.mounts.begin(),v.mounts.end(),[](const auto& mount){return mount.state==Rack::loaded && mount.selectable();})))
            v.cycle_weapon();
        v.armed=practice && !chosen->shared;
        const Weapon selected_w=v.selected_weapon();
        const bool missile_ready=selected_w!=Weapon::none && selected_w!=Weapon::gun &&
            selected_w!=Weapon::practice && selected_w!=Weapon::pod;
        const bool radar_missile=radio_store(selected_w);
        const bool early_ir=selected_w==Weapon::aim9b || selected_w==Weapon::pl2 || selected_w==Weapon::pl2b;
        const double min_launch=radar_missile?1200.:650.;
        const double max_launch=radar_missile?26000.:early_ir?4400.:9500.;
        const double max_boresight=radar_missile?38.:24.;
        const bool committed=std::any_of(objects.begin(),objects.end(),[&](const auto& o){
            const bool is_radar=radio_store(o.type);
            return o.owner==a.id && o.target==chosen->id && !o.distracted &&
                o.charge>0. && o.age<(is_radar?14.:8.);
        });
        if(v.armed && missile_ready && !stale && !committed && v.locked &&
           now-v.last_shot>4.8 && v.seeker==Seeker::tracking &&
           range>=min_launch && range<=max_launch && turn_error<max_boresight)
            v.trigger=true;
        // Close-in 3D ballistic gun tracking: match closing speed in the kill
        // zone and drive the boresight directly onto the 3D lead pipper.
        if(v.armed && chosen->visual && !stale && range<1650. && range>185. &&
           front_hemi && !avoid && !slow && v.gun_rounds>0){
            gun_track=true;
            gun_az_deg=aim_az;
            gun_el_deg=aim_el;
            task.behavior="guns";
            if(range<1050.)
                desired_speed=std::clamp(lead_speed+std::clamp((range-420.)*.085,-24.,42.),145.,std::max(265.,lead_speed+42.));
            if(range<1180. && aim_err<2.5 && v.gun_heat<.78 && std::fmod(task.time_in_state,.95)<.58)
                v.cannon=true;
        }
        // Inside visual range steer the flight path itself: turn the nose
        // or the velocity onto the aim line and follow its rotation.
        if(!chosen->shared && range<8300.){
            const Vec aim=range<2400.?lead.normalized():los;
            const Vec drift=los.cross(rel_vel)*(1./std::max(range,300.));
            const Vec nose=a.frame().world({0.,0.,-1.});
            path_rate=(gun_track?nose.cross(aim)*1.1:steer(aim)*.55)+drift;
        }
        // Closest approach if neither aircraft manoeuvres. A pass inside
        // 150 m is broken off while there is still time to move aside.
        const double until=std::clamp(-to_target.dot(rel_vel)/std::max(1.,rel_vel.squared()),0.,30.);
        const Vec miss=to_target+rel_vel*until;
        const bool conflict=closing>0. && until<3. && miss.length()<150.;
        if(!chosen->shared && (conflict || range<185.)){
            gun_track=false;
            task.behavior="separate";
            v.trigger=v.cannon=false;
            // Move away from the point of closest approach. With no clear
            // side both pilots give way to their own right.
            const Vec path=a.velocity().normalized();
            const Vec right=path.cross({0.,1.,0.}).normalized();
            const Vec across=miss-path*miss.dot(path);
            const Vec away=across.length()>30.?across.normalized()*-1.:right;
            const double needed=2.*std::max(20.,150.-miss.length())/std::pow(std::max(.6,until),2.);
            path_rate=path.cross(away)*(needed/std::max(1.,a.velocity().length()));
        }
    } else if(next==Intent::observe && search && !civilian) {
        task.behavior="search";
        task.waypoint=expected;
        v.mode=Mode::search;
        v.radar=installation(a.model(),"radar")!=nullptr;v.lock_request=true;
        const Vec line=Vec::between(pos,expected);
        desired_heading=relative(pos,expected).bearing_deg();
        desired_height=std::max(peak+320.,task.sighting->position.alt);
        desired_speed=std::clamp(task.sighting->velocity.length()+54.,170.,275.);
        bank_limit=std::min(78.,48.+.38*std::max(0.,f.cas_mps-85.));
        if(line.length()<8300.)
            path_rate=steer(line)*.55;
    } else if(next==Intent::return_home || next==Intent::land) {
        task.behavior="return";
        const Geo gate=field.point(-5780.,0,360.);
        const auto line=field.position(pos);
        bool aligned=std::abs(line.east)<660. && line.north<1250. && line.north>-6800.;
        if (next==Intent::land || aligned || f.wow){
            task.behavior="approach";
            desired_heading=field.heading_deg-std::clamp(.043*line.east,-23.,23.);
            desired_height=field.threshold.alt+std::max(1.,-line.north*.053+8.);
            desired_speed=97.;
            landing=true;
            cmd.gear_down=true;
            cmd.flaps=1;
            bank_limit=22.;
            if(f.wow){cmd.brake=1;desired_speed=0;task.behavior="rollout";}
        } else {
            desired_heading=relative(pos,gate).bearing_deg();
            desired_speed=150.;
            desired_height=std::max(peak+305.,gate.alt);
        }
        task.waypoint=field.point(0);
    } else if(next==Intent::evade || avoid || slow) {
        task.behavior="recover";
        desired_heading=f.heading_deg;
        desired_speed=223.;
        desired_height=std::max(peak+610.,f.altitude_m+(slow?-140.:200.));
    } else {
        task.behavior="patrol";
        if(exp_range(pos,task.waypoint)<2000.) {
            task.waypoint=field.point(task.waypoint_index%2?30000.:7000.,task.waypoint_index%2?-3000.:4000.,2400.);
            ++task.waypoint_index;
        }
        desired_heading=relative(pos,task.waypoint).bearing_deg();
    }
    if (avoid && !cmd.gear_down) {
        desired_height=std::max(desired_height,peak+500.);
        desired_speed=std::max(185.,desired_speed);
        bank_limit=12.;
    }
    const double turn=signed_deg(desired_heading-f.heading_deg);
    const double target_roll=gun_track
        ? std::clamp(2.1*turn,-bank_limit,bank_limit)
        : std::clamp(1.26*turn,-bank_limit,bank_limit);
    const double max_climb=std::max(4.,std::min(civilian?12.:58.,.51*(f.cas_mps-69.)));
    const double climb=std::clamp((desired_height-f.altitude_m)*.141,-31.,max_climb);
    const double bank_comp=std::max(0.,1./std::max(.3,std::cos(f.roll_deg*radians))-1.);
    const double speed_error=desired_speed-f.tas_mps;
    auto& axes=cmd.stick;
    axes.roll=std::clamp((gun_track?.022:.0165)*signed_deg(target_roll-f.roll_deg)-.21*f.p_rad_s,-.85,.85);
    if(gun_track){
        // Directly pull/push the gun boresight onto the 3D ballistic lead pipper
        // in body coordinates, using coordinated rudder for small azimuth trim.
        axes.pitch=std::clamp(.095*gun_el_deg+bank_comp/(a.spec.limit_g-1.)-.26*f.q_rad_s,-.55,.78);
        axes.yaw=clamp_command(.052*gun_az_deg-.55*f.r_rad_s);
    } else {
        axes.pitch=std::clamp((climb-f.climb_mps)*.0123+bank_comp/(a.spec.limit_g-1.)-.183*f.q_rad_s,-.51,.73);
        axes.yaw=clamp_command(.007*turn-.57*f.r_rad_s);
    }
    if(slow && !cmd.gear_down) axes.pitch=std::min(axes.pitch,-.086);
    if(f.wow) {
        axes.roll=0;axes.pitch=f.cas_mps>76 && !cmd.gear_down?.42:0;
        axes.yaw=clamp_command(.043*turn);
    }
    const double cruise=a.initial.starting_power*.84;
    if(path_rate && !avoid && !slow && !f.wow){
        // What the wing, the airframe and the pilot can hold now. The
        // square of the airspeed bounds the lift, the alpha margin keeps
        // the pull clear of the stall and of the recovery above.
        const double lift=.9*std::pow(f.cas_mps/85.,2.);
        const double held=std::min({.8*a.spec.limit_g,a.positive_g_limit,std::max(1.2,lift)});
        const double margin=saturate((a.spec.critical_aoa_deg-4.5-f.alpha_deg)/4.);
        const double available=1.+(std::max(1.2,held)-1.)*margin;
        const double floor=saturate((f.altitude_m-peak-300.+6.*std::min(0.,f.climb_mps))/600.);
        Vec turn_rate=*path_rate;
        const Vec pitching=turn_rate.cross(a.velocity());
        // Close to the ground give up the part of the turn that dives.
        if(pitching.y<0.){
            const Vec level=pitching-Vec{0.,pitching.y*(1.-floor),0.};
            turn_rate=a.velocity().cross(level)*(1./std::max(1.,a.velocity().squared()));
        }
        const auto pull=manoeuvre(a.velocity(),turn_rate,available);
        const double error=signed_deg(pull.bank-f.roll_deg);
        const double base=std::cos(f.pitch_deg*radians);
        axes.roll=std::clamp(.0165*error-.21*f.p_rad_s,-.95,.95);
        axes.pitch=std::clamp((base+(pull.load-base)*std::max(0.,std::cos(error*radians))-base)/
                              std::max(1.,a.spec.limit_g-base)-
                              .06*std::max(0.,f.alpha_deg-a.spec.critical_aoa_deg+4.5),-.51,.85);
        axes.yaw=gun_track?clamp_command(.052*gun_az_deg):0.;
    }
    const double demand=std::clamp(cruise+.014*speed_error+climb*.0085,.045,1.);
    axes.throttle+=std::clamp(demand-axes.throttle,-dt*.71,dt*.71);
    // Whatever slows the aircraft is put away again once it is not wanted.
    // On the ground the brakes follow the wheel brakes.
    if(f.wow)cmd.speed_brake=cmd.brake>.5?.72:0.;
    else if(speed_error< -25.)cmd.speed_brake=.72;
    else if(speed_error> -8.)cmd.speed_brake=0.;
    if(!landing && !f.wow && f.agl_m>120.){cmd.gear_down=false;cmd.flaps=0.;}
    if(f.wow && cmd.brake>.5)axes.throttle=0;
    if(a.structure.pilot().incapacitated || a.water_contact)v.trigger=v.cannon=false;
}

} // namespace aircombat
