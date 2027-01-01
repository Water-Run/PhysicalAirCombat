// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/flight.hpp>
#include <aircombat/weather_kinds.hpp>
#include "aircraft/av90.inc"
#include "frame_jobs.hpp"
#include "participants.hpp"
#include "reservoir.hpp"
#include <algorithm>
#include <cmath>
#include <stdexcept>
#include <limits>
#include <numbers>
#include <aircombat/gear.hpp>

namespace aircombat {
namespace {
double speed(const FlightState& f){return std::hypot(f.east_mps,f.north_mps);}
AeroCondition strip_air(const Start& start,const FlightState& flight,bool bent){
    const auto& spec=airframe(start.aircraft);
    Systems systems(start);
    auto controls=systems.state().controls;
    controls.mounts_kg=start.mounts_kg;
    ElasticAirframe elastic(spec);
    auto shape=std::make_unique<Structure>(spec);
    if(bent)shape->settle_wings(flight,controls,elastic,0.);
    shape->initialize_trim(controls.pitch,systems.state().trim_incidence,controls.flaps);
    shape->aerodynamics(flight,systems.state(),elastic.state(),controls,{},0.);
    return controls.aero;
}

}

AeroCondition balanced_air(const Start& start,const FlightState& flight){
    return strip_air(start,flight,true);
}
AeroCondition sudden_air(const Start& start,const FlightState& flight){
    return strip_air(start,flight,false);
}

// A centred disk of parallel test particles. This is an editor layout,
// independent of the airframe, with one shared initial speed. Preserve
// the old single-body case exactly. Use the same offsets in the preview.
std::vector<Vec> TestConditions::pattern() const {
    if(kind!=Kind::cannon || rounds==1)return {Vec{}};
    if(rounds<1 || rounds>64 || !(rounds_per_m2>=.1 && rounds_per_m2<=100.))
        throw std::invalid_argument("Invalid trial pattern");
    const Frame body(0.,pitch,bank);
    const Frame plane(azimuth.value_or(direction==0?-90.:direction==1?90.:direction==2?0.:180.),azimuth?elevation:0.,0.);
    const double area=rounds/rounds_per_m2;
    std::vector<Vec> points(rounds);
    // Diametric pairs cancel the first moment without translating the
    // centre. An odd count also places one particle at the marker.
    for(int i=rounds%2;i<rounds;i+=2){
        const double radius=std::sqrt(area*(i+1)/(std::numbers::pi*rounds));
        const double a=(i/2)*std::numbers::pi*(3.-std::sqrt(5.));
        points[i]=body.world(plane.world({radius*std::cos(a),radius*std::sin(a),0.}));
        points[i+1]=points[i]*-1.;
    }
    return points;
}

TestConditions::Path TestConditions::path(const Airframe& own) const {
    if(crossing){
        if(!peer)return {{offset,vertical,along-speed*2.},{0.,0.,speed*2.},1.};
        const auto& b=*peer;
        const auto velocity=[](double tas,double sink,double course){
            const double h=std::sqrt(std::max(0.,tas*tas-sink*sink));
            return Frame(course,0.,0.).world({0.,-sink,-h});
        };
        const auto relative=velocity(b.speed,b.sink,b.heading)-velocity(speed,sink,0.);
        // Signed clearance perpendicular to the horizontal relative track.
        // A 90-degree crossing must allow changing the miss distance too.
        const auto normal=Vec{relative.z,0.,-relative.x}.normalized();
        const auto lateral=normal.squared()>0.?normal:Vec{1.,0.,0.};
        const auto gap=lateral*offset+Vec{0.,vertical,0.}+Vec{-lateral.z,0.,lateral.x}*along;
        return {gap-relative*b.lead,relative,b.lead};
    }
    if(kind<Kind::cannon)throw std::invalid_argument("No second trial object");
    const Vec directions[]={{1,0,0},{-1,0,0},{0,0,1},{0,0,-1}};
    const Frame body(0.,pitch,bank);
    const Frame bearing(azimuth.value_or(0.),elevation,0.);
    const Vec line=azimuth?bearing.back:directions[direction];
    const Vec shift=azimuth?bearing.world({offset,vertical,0.}):
        direction<2?Vec{0,vertical,offset}:Vec{offset,vertical,0};
    const auto family=kind==Kind::ring?PayloadKind::rod:PayloadKind::fragment;
    const auto type=kind==Kind::cannon?Weapon::gun:model!=Weapon::none?model:default_trial(family);
    if(kind!=Kind::cannon){
        const auto* article=payload(type);
        if(!article)throw std::invalid_argument("Invalid trial body");
        if(kind!=Kind::inert && article->kind!=family)
            throw std::invalid_argument("Trial and store payload do not match");
    }
    const double outside=std::max(distance,.5*std::max(own.length_m,own.span_m)+6.);
    return {body.world(shift+line*(along-outside)),body.world(line*relative_speed),outside/relative_speed,type};
}

// Use the same hanging bogies, tyre offsets and leg geometry as the
// contact solver. Body axes are right/up/aft. Roll changes which side
// is lowest, while pitch changes the limiting axle within each truck.
static double lowest_tyre(const Airframe& spec,const Frame& attitude,
                          Vec normal={0.,1.,0.},const AircraftSlot* aircraft=nullptr){
    double lowest=0.;
    for(int i=0;i<spec.leg_count;++i){
        if(aircraft && (aircraft->leg_travel[i]<=.99 || aircraft->structure.part(gear_part(i)).detached))continue;
        const auto* leg=gear_leg(spec.id,i);
        if(!leg || !leg->transverse_count){
            // Legacy tricycles use the uncompressed ground reactions
            // directly. They have no separately instrumented tyre rows.
            if(i>2)continue;
            const double offset=i==0?0.:i==1?-spec.main_y_m:spec.main_y_m;
            const Vec contact{offset,-spec.gear_height_m,i==0?spec.nose_x_m:spec.main_x_m};
            lowest=std::min(lowest,attitude.world(contact).dot(normal));
            continue;
        }
        const auto pose=gear_pose(spec,i,1.,0.);
        for(int axle=0;axle<leg->axles;++axle){
            const auto center=pose.axle(*leg,axle);
            for(int tyre=0;tyre<leg->transverse_count;++tyre){
                const auto contact=center+Vec{tyre_offset(*leg,tyre),-leg->radius,0.};
                lowest=std::min(lowest,attitude.world(contact).dot(normal));
            }
        }
    }
    return lowest;
}

static double touchdown_height(const Mission& m){
    const double lowest=lowest_tyre(airframe(m.aircraft),Frame(0.,m.test.pitch,m.test.bank));
    if(lowest>=0.)throw std::invalid_argument("Missing landing gear for touchdown");
    return .55-lowest;
}

Departure departure(const Mission& m,Terrain& ground,Scenery* scene){
    const auto& field=runways()[m.runway];
    const bool landing=m.scenario==Scenario::approach || m.test.on_final;
    const bool parked=m.scenario==Scenario::cold || m.scenario==Scenario::runway;
    const bool placed=m.airborne && m.airborne->location.has_value();
    if(m.test.kind!=TestConditions::Kind::off && !m.test.on_final && !m.test.touchdown){
        // In a trial the map supplies origin and bearing only. Preserve the
        // requested AGL, including the low entries that intentionally touch.
        Geo p=placed?*m.airborne->location:m.test.sea?Geo{24.,120.,0.}:field.point(240.);
        if(!ground.chart().contains(p.lat,p.lon))
            throw std::invalid_argument("Trial origin outside map");
        const double site=ground.surface(p.lat,p.lon);
        if(m.test.sea && site>0. && !ground.river(p.lat,p.lon))
            throw std::invalid_argument("Trial requires a water surface");
        p.alt=site+m.test.height;
        return {p,placed?m.airborne->heading:field.heading_deg,site,240.,p.alt,p.alt,0.};
    }
    const bool fixed=placed && m.airborne->fixed_altitude;
    const double along=m.test.touchdown?240.:parked?150.:landing?-m.final_distance_m:4600.;
    Geo p=placed?*m.airborne->location:field.point(along);
    const double site=ground.surface(p.lat,p.lon);
    const double heading=placed?m.airborne->heading:field.heading_deg;
    if(m.test.touchdown){
        p.alt=site+touchdown_height(m);
        return {p,heading,site,along,p.alt,p.alt,0.};
    }
    if(parked)return {p,heading,site,along};
    const double h=m.test.on_final?m.test.height:
        landing?15.+m.final_distance_m*(350./6800.):m.airborne?m.airborne->height:2410.;
    p.alt=(placed?(m.airborne->sea_level?0.:site):field.threshold.alt)+h;
    // Manual coordinates are a request to fly at a specific altitude.
    // Return the limiting altitude separately so a change in heading can
    // clear the warning without carrying an earlier automatic rise forward.
    const auto& spec=airframe(m.aircraft);
    double speed=m.airborne?m.airborne->speed:landing?115.:170.;
    if(fixed)speed=std::min(speed,spec.reference_speed*1.48);
    const double distance=landing?m.final_distance_m:std::max(3800.,speed*22.);
    Departure result{p,heading,site,field.position(p).north,p.alt,landing?p.alt:site+320.,distance};
    const double a=heading*radians;
    const double sn=std::sin(a),cs=std::cos(a);
    const int steps=int(std::ceil(distance/65.));
    auto require=[&](double altitude,double at,bool obstacle=false){
        result.required_m=std::max(result.required_m,altitude);
        if(fixed && altitude>p.alt+.0001 && (result.allowed() || at<result.first_hazard_m)){
            result.first_hazard_m=at;
            result.obstructed=obstacle;
        }
    };
    for(int j=0;j<=steps;++j){
        const double t=double(j)/steps,x=distance*t;
        const double radius=landing?36.*(1.-t):82.+x*.049;
        // Include both edges and the centre. Fill the gaps between them
        // for selected positions, including the far end of the fan.
        const int n=fixed?int(std::ceil(radius/60.)):1;
        for(int side=-n;side<=n;++side){
            const double y=radius*side/n;
            const auto q=offset(p,{sn*x+cs*y,cs*x-sn*y,0.});
            if(placed && !ground.chart().contains(q.lat,q.lon))
                throw std::invalid_argument("Initial flight path leaves map");
            const double msl=ground.surface(q.lat,q.lon);
            if(landing){
                // Require a clear descending corridor to the runway
                // entry. Keep the threshold crossing height fixed.
                const double end=field.threshold.alt+15.;
                const double margin=std::min(45.,(distance-x)*.033);
                if(t<.999 && msl+margin>end)
                    require(end+(msl+margin-end)/(1.-t),x);
            }else require(msl+320.,x);
        }
    }
    if(fixed && scene && p.alt<result.required_m+450.){
        // A high-rise can project through the terrain margin. Use the
        // actual contact hulls along the path. Bound each query to part
        // of the path so a long look-ahead never loads the entire city.
        const double radius=std::max(spec.span_m,spec.length_m)*.5+5.;
        // The query is as deep as it is wide, so from a low start it misses
        // the crown of a tower. Look again from each height that is asked
        // for, until nothing taller turns up.
        std::vector<SkinCell> solids;
        for(double level=p.alt,seen=-1.e9;level>seen;level=std::max(level,result.required_m)){
            seen=level;
            for(double first=0.;first<distance;first+=400.){
                const double half=.5*std::min(400.,distance-first);
                const double x=first+half;
                const Geo origin=offset(p,{sn*x,cs*x,level-p.alt});
                scene->nearby(origin,half+radius,solids);
                for(const auto& cell:solids){
                    // Conservative projection of this convex hull onto the
                    // flight-aligned plan. A cell may span several segments.
                    double near=1.e9,far=-1.e9,left=1.e9,right=-1.e9,top=-1.e9;
                    for(const auto& v:cell.point){
                        const double forward=v.x*sn-v.z*cs;
                        const double across=v.x*cs+v.z*sn;
                        near=std::min(near,forward);far=std::max(far,forward);
                        left=std::min(left,across);right=std::max(right,across);
                        top=std::max(top,v.y);
                    }
                    if(near>half+radius || far< -half-radius || left>radius || right< -radius)continue;
                    require(origin.alt+top+radius,std::max(0.,x+near-radius),true);
                }
            }
        }
    }
    if(!fixed)result.point.alt=std::max(p.alt,result.required_m);
    return result;
}

// Target of the bombing range. On some fields a house stands at the nominal
// place, so take the nearest open ground to either side of it.
static Geo range_target(const Runway& runway,Terrain& ground,Scenery& scene){
    std::vector<SkinCell> solids;
    for(int i=0;i<=60;++i){
        auto place=runway.point(12700.,-460.+(i%2?-10.:10.)*((i+1)/2)*2.);
        place.alt=ground.surface(place.lat,place.lon);
        scene.nearby(place,12.,solids);
        if(solids.empty())return place;
    }
    throw std::runtime_error("No open ground for the range target");
}

namespace {
Impact training_blow(const PartState& module,int part,double severity,bool fire){
    return {module.center+module.half*.45,{part%2?-.41:.41,-.74,.38},
            std::clamp(severity,0.,2.),fire,.71*module.half.length()};
}
}

World::World(std::string root,Terrain& terrain,const Mission& config)
    : mission(config),ground(terrain),
      fittings((terrain.city().empty()?root+"/../city/":terrain.city())+"../airfield-guide/"),
      root_(std::move(root)),
      scenery_(root_,std::clamp(config.runway,0,int(runways().size())-1),terrain.city()) {
    mission.validate_participants();
    if (mission.runway<0 || mission.runway>=int(runways().size()) ||
        mission.players<1 || mission.players>8 || mission.hour<0 || mission.hour>=24 ||
        mission.fuel<0 || mission.fuel>1 || std::size_t(mission.weather)>=weather_kinds.size() || unsigned(mission.scenario)>unsigned(Scenario::acm))
        throw std::invalid_argument("Invalid scenario");
    set_physics_hz(mission.physics_hz);
    hz=mission.physics_hz=physics_hz;
    step_dt=1.0/double(hz);
    if(mission.weather>=Weather::thunder)
        charge_=climate_grid(mission.weather,mission.weather_seed.value_or(mission.seed),mission.runway).cells;
    const auto& runway=runways()[mission.runway];
    const auto scenario=mission.scenario;
    const bool exercise=scenario==Scenario::bvr || scenario==Scenario::formation_bvr || scenario==Scenario::acm;
    const bool map_start=mission.airborne && mission.airborne->location.has_value();
    if(exercise && (mission.players!=1 || mission.test.kind!=TestConditions::Kind::off ||
                    (mission.airborne && !map_start)))
        throw std::invalid_argument("These air exercises require a local airborne start");
    const bool trial=mission.test.kind!=TestConditions::Kind::off;
    if(map_start && (mission.players!=1 || (trial && (mission.test.on_final || mission.test.touchdown)) ||
       scenario==Scenario::cold || scenario==Scenario::runway || scenario==Scenario::approach))
        throw std::invalid_argument("Incompatible map start");
    const bool from_ground=scenario==Scenario::cold || scenario==Scenario::runway;
    const bool runway_trial=mission.test.on_final || mission.test.touchdown;
    const auto first=departure(mission,ground,&scenery_);
    const double trial_along=runway_trial?first.along:240.;
    if(!first.allowed())throw std::invalid_argument("Insufficient clearance for selected flight path");
    const auto mapped=map_start && !trial && mission.participants.empty()?
        mapped_starts(mission,first,ground,scenery_):std::vector<ParticipantStart>{};
    auto add_slot=[&](const std::string& model,Control control,int team,double ahead,
                      double right,double alt,double course,double tas,bool approach=false,
                      const ParticipantStart* planned=nullptr) -> AircraftSlot& {
        const auto& spec=airframe(model);
        if(exercise && (spec.role==Role::liner || spec.role==Role::transport))
            throw std::invalid_argument("Passenger aircraft cannot occupy an air exercise slot");
        Start s;
        s.aircraft=model;
        const auto* pose=planned?planned:mapped.empty()?nullptr:&mapped.at(slots.size());
        const auto g=pose?pose->point:trial?first.point:runway.point(ahead,right);
        s.latitude_deg=g.lat; s.longitude_deg=g.lon;
        s.ground_m=ground.surface(g.lat,g.lon);
        s.heading_deg=wrap_deg(pose?pose->heading:course);
        s.airborne=alt>0; s.hot=scenario!=Scenario::cold || s.airborne;
        s.altitude_m=std::max(s.ground_m+320.,runway.threshold.alt+alt);
        if(approach)s.altitude_m=runway.threshold.alt+alt;
        if(pose)s.altitude_m=pose->point.alt;
        else if(slots.empty() && !from_ground){
            s.latitude_deg=first.point.lat;s.longitude_deg=first.point.lon;
            s.altitude_m=first.point.alt;s.ground_m=first.ground;
            s.heading_deg=wrap_deg(first.heading);
        }
        s.fuel=mission.fuel;
        s.tas_mps=mission.airborne?std::min(tas,spec.reference_speed*1.48):
                                      std::min(tas,spec.reference_speed*1.058);
        if(pose)s.tas_mps=pose->speed;
        const Vec breeze=prevailing_wind(mission);
        s.wind_north_mps=-breeze.z;
        s.wind_east_mps=breeze.x;
        s.observed_air=mission.measured;
        s.temperature_c=mission.temperature;
        s.pressure_hpa=mission.pressure_msl;
        Avionics a;
        auto aircraft_mission=mission;
        if(planned){
            const auto& member=mission.participants.at(slots.size());
            member.configure(aircraft_mission);
            s.fuel=member.fuel;
            s.tas_mps=planned->speed;
        }else if(!slots.empty()){
            // Trial targets, formation pilots and remote players retain
            // their own launch rules. The opposing AI uses its own fit.
            if(team==1 && control==Control::computer && air_encounter(scenario) &&
               mission.test.kind==TestConditions::Kind::off)
                aircraft_mission.loadout=mission.opponent_loadout;
            aircraft_mission.fit.reset();
            aircraft_mission.center_tank=Weapon::none;
            aircraft_mission.wing_tanks={};
            aircraft_mission.gun_belts={};
        }
        a.set_loadout(aircraft_mission,spec);
        const auto weights=a.weight();
        s.store_kg=weights[0]+weights[1];
        s.mounts_kg=a.suspended();
        s.stores_cd=a.drag(spec);
        if(approach && mission.test.kind==TestConditions::Kind::off){
            // Enter final in the commanded configuration. Setting the
            // controls only after trim left a level aircraft with gear up.
            s.gear_down=true;
            s.initial_flaps=.5;
            const double gradient=std::max(.0,s.altitude_m-runway.threshold.alt-15.)/
                                  std::max(1.,-ahead);
            s.climb_mps=-s.tas_mps*gradient/std::hypot(1.,gradient);
        }
        if(mission.test.kind!=TestConditions::Kind::off){
            s.altitude_m=(slots.empty()?(runway_trial?first.point.alt:s.ground_m+mission.test.height):
                          slots.front()->initial.altitude_m+mission.test.vertical);
            s.gear_down=mission.test.gear;
            s.initial_flaps=mission.test.flaps;
            s.starting_power=mission.test.power;
            s.hot=!mission.test.cold;
            s.tas_mps=mission.test.speed;
            s.climb_mps=-mission.test.sink;
            s.pitch_deg=mission.test.pitch;
            s.roll_deg=mission.test.bank;
            if(!slots.empty() && mission.test.crossing && team==1){
                // The trial editor gives a displacement in the lead
                // aircraft's tangent plane. Runway offsets use metres on
                // the ellipsoid, whereas the aircraft move at altitude.
                const auto& lead=slots.front()->initial;
                const Geo origin{lead.latitude_deg,lead.longitude_deg,lead.altitude_m};
                const auto delta=Frame(lead.heading_deg,0.,0.).world(mission.test.path(slots.front()->spec).start);
                const double phi=origin.lat*radians;
                constexpr double eccentricity_sq=.00669437999014;
                const double q=1.-eccentricity_sq*std::pow(std::sin(phi),2.);
                const double east=6378137./std::sqrt(q),north=east*(1.-eccentricity_sq)/q;
                const double height=origin.alt+.5*delta.y;
                const auto position=Vec{delta.x*east/(east+height),delta.y,
                                        delta.z*north/(north+height)}.added_to(origin);
                if(map_start && !ground.chart().contains(position.lat,position.lon))
                    throw std::invalid_argument("Trial peer outside map");
                s.latitude_deg=position.lat;s.longitude_deg=position.lon;
                s.altitude_m=position.alt;s.ground_m=ground.surface(position.lat,position.lon);
                s.heading_deg=wrap_deg(s.heading_deg+(position.lon-origin.lon)*std::sin(phi));
            }
            if(!slots.empty() && mission.test.crossing && mission.test.peer){
                const auto& peer=*mission.test.peer;
                s.gear_down=mission.test.peer_gear.value_or(mission.test.gear);
                s.initial_flaps=mission.test.peer_flaps.value_or(mission.test.flaps);
                s.starting_power=mission.test.peer_power.value_or(mission.test.power);
                if(mission.test.peer_fuel_kg){
                    const double kg=*mission.test.peer_fuel_kg;
                    if(!(kg>=0. && kg<=spec.fuel_capacity_kg) || spec.fuel_capacity_kg<=0.)
                        throw std::invalid_argument("Trial peer fuel outside usable capacity");
                    s.fuel=kg/spec.fuel_capacity_kg;
                }
                s.tas_mps=peer.speed;
                s.climb_mps=-peer.sink;
                s.pitch_deg=peer.pitch;
                s.roll_deg=peer.bank;
            }
        }else if(s.airborne && s.fuel>.01){
            if(auto balanced=Dynamics::trim(root_,s,balanced_air))s=*balanced;
        }
        const int id=int(slots.size());
        auto obj=std::make_unique<AircraftSlot>(id,team,control,root_,s,aircraft_mission);
        if(planned){
            obj->task.leader=planned->leader;
            if(planned->leader>=0)obj->task.formation_offset=planned->offset;
            obj->task.planned_loadout=aircraft_mission.loadout;
            obj->task.waypoint=Frame(planned->heading,0.,0.).world({0.,0.,-34000.}).added_to(g);
        }else if(approach){
            obj->commands.gear_down=true;
            obj->commands.flaps=.5;
            obj->task.waypoint=runway.point(195.);
        } else {
            obj->task.waypoint=runway.point(ahead+34000.,4500.,2100.);
            // The opposing side faces down the runway line. A patrol point
            // beyond its own start turned it away before the first sighting.
            if(team==1 && air_encounter(scenario))
                obj->task.waypoint=Frame(s.heading_deg,0.,0.).world({0.,0.,-34000.}).added_to(g);
            if(map_start && !(team==1 && air_encounter(scenario))){
                const double angle=first.heading*radians;
                obj->task.waypoint=offset(first.point,{34000.*std::sin(angle),34000.*std::cos(angle),0.});
            }
        }
        obj->avionics.radar=s.hot && installation(obj->spec.id,"radar")!=nullptr;
        if(air_encounter(scenario))obj->command("mode",2.);
        if(scenario==Scenario::range)obj->command("mode",7.);
        slots.push_back(std::move(obj));
        return *slots.back();
    };
    if(!mission.participants.empty()){
        const auto starts=participant_starts(mission,first,ground,scenery_);
        for(size_t i=0;i<starts.size();++i){
            const auto& slot=mission.participants[i];
            const auto& pose=starts[i];
            add_slot(slot.aircraft,slot.control,slot.team,0.,0.,pose.point.alt,
                     pose.heading,pose.speed,false,&pose);
        }
        check_spawn_clearance(slots);
        practice=range_target(runway,ground,scenery_);
        for(const auto& slot:slots)record("spawn",*slot);
        return;
    }
    for(int i=0;i<mission.players;++i) {
        const bool opposing=scenario==Scenario::duel && (i%2);
        const bool landing=scenario==Scenario::approach;
        const double ahead=mission.test.kind!=TestConditions::Kind::off?trial_along:from_ground ? 150.+i*62. : landing ? -mission.final_distance_m-i*1360. :
                             opposing ? 32100.+i*407. : 4600.-i*516.;
        const double right=from_ground||landing ? 0. : (i%2?1.:-1.)*i*171.;
        const double height=mission.airborne?mission.airborne->height:
                            from_ground ? 0. : landing ? 365.+i*80. : 2410.+i*76.;
        add_slot(i%2?(mission.aircraft=="F-20"?"MiG-29A":"F-20"):mission.aircraft,
                 mission.test.kind!=TestConditions::Kind::off && !airframe(mission.aircraft).player?
                    Control::computer:(i?Control::remote:Control::pilot),opposing?1:0,ahead,right,height,
                 runway.heading_deg+(opposing?180:0),mission.airborne?mission.airborne->speed:landing?115.:170.,landing);
    }
    // Paired trials differ only in their initial geometry. Both bodies
    // use the normal integrator with the manoeuvre controller disabled.
    if(mission.test.crossing){
        const auto& t=mission.test;
        const auto path=t.path(at(0).spec);
        add_slot(t.peer?t.peer->aircraft:mission.aircraft,Control::computer,1,trial_along-path.start.z,
                 path.start.x,t.height,first.heading+(t.peer?t.peer->heading:180.),t.speed);
    }
    if(trial){
        check_trial_clearance(slots,scenery_);
        check_trial_bodies(mission,slots.front()->geo(),slots.front()->initial.heading_deg,scenery_);
    }
    practice=range_target(runway,ground,scenery_);
    practice.alt+=2.;
    if(scenario==Scenario::range) slots.front()->task.waypoint=practice;
    if(scenario==Scenario::formation || paired_encounter(scenario)) {
        const auto& s=mission.airborne;
        const double speed=s?s->speed:170.;
        auto& wing=add_slot(mission.wingman,Control::computer,0,s?4600.-s->trail:4450.,
            s?s->lateral:147.,s?s->height+s->step:2418.,runway.heading_deg,speed);
        wing.task.leader=0;
        if(scenario==Scenario::formation) {
            auto& wing2=add_slot(mission.opponent,Control::computer,0,s?4600.-s->trail:4410.,
                s?-s->lateral:-163.,s?s->height-s->step:2412.,runway.heading_deg,speed);
            wing2.task.leader=0;
        }
    }
    if(air_encounter(scenario) && (scenario!=Scenario::duel || mission.players==1)) {
        // Along-track offsets in runway coordinates. The initial altitude
        // and lateral difference also contribute to displayed slant range.
        const auto& s=mission.airborne;
        double separation=22500.;
        if(scenario==Scenario::duel)separation=mission.original_duel?5025.:5750.;
        if(scenario==Scenario::acm)separation=1725.;
        if(scenario==Scenario::bvr || scenario==Scenario::formation_bvr)separation=32000.;
        const double lead=4600.+(s?s->separation:separation);
        auto& opponent=add_slot(mission.opponent,Control::computer,1,lead,
            s?s->offset:475.,s?s->height+170.:2580.,runway.heading_deg+180.,s?s->speed:175.);
        if(paired_encounter(scenario)) {
            const auto& type=mission.opposing_wingman.empty()?mission.wingman:mission.opposing_wingman;
            const bool pair=scenario==Scenario::formation_bvr;
            auto& two=add_slot(type,Control::computer,1,lead+(pair?150.:300.),
                pair?328.:-545.,pair?2588.:2480.,runway.heading_deg+180.,175.);
            two.task.leader=opponent.id;
        }
    }
    record("spawn",*slots[0]);
    if(mission.test.kind>=TestConditions::Kind::cannon){
        // A non-steering test body crosses a free aircraft. Missing the
        // aircraft is a valid result. No part is preselected or damaged.
        const auto& trial=mission.test;
        auto& owner=*slots[0];
        const auto path=trial.path(owner.spec);
        const Frame runway_frame(owner.initial.heading_deg,0.,0.);
        for(const auto& shift:trial.pattern()){
            const auto start=runway_frame.world(path.start+shift).added_to(owner.geo());
            Effector sample{++serial,owner.id,-1,path.model,start,owner.velocity()+runway_frame.world(path.velocity)};
            if(sample.type==Weapon::gun){
                sample.gun=trial.gun;
                sample.ammunition=gun_type(trial.gun).resolve(trial.round_kind);
                sample.tracer=objects.size()%5==0;
            }
            sample.fault=trial.kind==TestConditions::Kind::inert?3:0;
            sample.test_body=true;
            objects.push_back(sample);
        }
    }
    // This exercise begins after a local overload of one wing root. How hard a
    // root must be struck follows from its own section, so look for the blow
    // that leaves the wanted share of it bearing. What fails afterwards is
    // decided by its direction and the surviving load paths.
    if(scenario==Scenario::damage){
        const auto& a=at(0);
        const int root=(mission.seed&1)?RootL:RootR;
        const double wanted=.955-.006*(mission.seed%7);
        double light=.3,hard=1.6;
        for(int pass=0;pass<8;++pass){
            const double severity=.5*(light+hard);
            Structure sample=a.structure;
            sample.hit(root,training_blow(sample.part(root),root,severity,false));
            for(int k=0;k<24;++k)sample.update(a.flight,a.systems.state(),a.elastic.state());
            (sample.part(root).detached || sample.section_health(root)<wanted?hard:light)=severity;
        }
        fault(0,root,light);
    }
}

AircraftSlot& World::at(int id){
    if(id<0 || id>=static_cast<int>(slots.size())) throw std::invalid_argument("Unknown seat");
    return *slots[id];
}
void FlightEvent::account(int receiver_part,double joules,double opening,double direct_m,double heat_j){
    if(!(joules>0.))return;
    deposited+=joules;
    for(auto& receipt:received)if(receipt.part==receiver_part){
        receipt.work+=joules;
        receipt.opening+=opening;
        receipt.path_m+=direct_m;
        receipt.heat_j+=heat_j;
        if(direct_m>0.)receipt.direct_j+=joules;
        return;
    }
    received.push_back({receiver_part,joules,opening,direct_m>0.?joules:0.,direct_m,heat_j});
}

void World::record(std::string name,const AircraftSlot& actor,int target,int part,double value,
                   Weapon weapon,std::optional<Geo> point,double fraction){
    if(history.size()>=1024)history.erase(history.begin(),history.begin()+256);
    history.push_back({tick,actor.id,target,part,std::move(name),value,point.value_or(actor.geo()),weapon,++event_sequence,saturate(fraction)});
    if(!point || part<0)return;
    auto& event=history.back();
    const auto& key=event.name;
    const bool received=key=="direct" || key=="proximity" || key=="inert_contact" || key=="inert_exit" || key=="ricochet";
    const auto& body=received && target>=0 && target<int(slots.size())?*slots[target]:actor;
    const int section=key=="mount_lost"?Pylon0+part:part;
    if(section>=part_count)return;
    const auto& member=body.structure.part(section);
    if(member.active)event.resonator={section,member.half,
        body.frame().body(Vec::between(body.geo(),*point))-member.center,member.mass,member.plastic_loss};
}

void World::issue(int id,const InputFrame& input) {
    auto& a=at(id);
    if(a.control==Control::computer || !a.modes) throw std::invalid_argument("Seat has no manual control");
    a.input=input;
}
void World::set_control(int id,Control driver){
    auto& a=at(id);
    if(!mission.participants.empty() && driver!=Control::computer && (id || driver!=Control::pilot))
        throw std::invalid_argument("Only slot 0 can be a local pilot");
    if(driver!=Control::computer && !a.modes)throw std::invalid_argument("AI-only aircraft");
    a.control=driver;
    std::erase_if(buttons_,[&](const auto& b){return b.slot==id;});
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
void World::validate_button(int id,std::string_view key,double value){
    auto& a=at(id);
    if(!std::isfinite(value))throw std::invalid_argument("Invalid command value");
    if(key=="eject" || key=="eject_hold" || key=="flare" || key=="chaff" ||
       key=="home" || key=="waypoint" || key=="jettison" || key=="jettison_tanks")return;
    a.command(key,value,false);
}
void World::schedule(int id,std::string_view key,double value,double fraction){
    if(!(fraction>=0. && fraction<=1.) || !std::isfinite(value))
        throw std::invalid_argument("Invalid control time or value");
    if(fraction==0.){command(id,key,value);return;}
    if(buttons_.size()>=1024)throw std::invalid_argument("Too many pending controls");
    validate_button(id,key,value);
    // Do not insert an effectively zero-duration solve solely because
    // two clients represented the same button time differently.
    for(const auto& b:buttons_)if(std::abs(b.fraction-fraction)<1.e-10){
        fraction=b.fraction;
        break;
    }
    buttons_.push_back({id,std::string(key),value,fraction});
}

void World::command(int id,std::string_view name,double value) {
    auto& a=at(id);
    if(name=="eject" || name=="eject_hold"){if(value>.5)trigger_escape(a,name=="eject_hold");return;}
    if(!a.alive()||a.escape.launched)return;
    if(const auto why=a.refusal(name,value);!why.empty()){
        // The log must not show an operation that never happened.
        record("refused",a,-1,-1,value);
        history.back().operation=name;
        history.back().cause=why;
        return;
    }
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
    } else if(name=="jettison" || name=="jettison_tanks"){
        if(a.flight.wow || value<=0.)return;
        auto parent=Motion::flight(a.flight);
        bool dropped=false;
        for(int i=0;i<a.spec.carrier_count();++i){
            auto& r=a.avionics.mounts[i];
            if(!r.attached() || (name=="jettison_tanks" && !r.tank()))continue;
            if(a.structure.part(Pylon0+i).detached)continue;
            Debris object{a.id,-1,a.frame().world(r.location).added_to(a.geo()),
                          parent.point_velocity(r.location),parent.attitude(),parent.omega};
            object.serial=++serial;
            object.mass=r.weight_kg;
            object.half=Avionics::envelope(r.store);
            if(r.tank() && r.wall.area_m2>0.)object.spray=a.structure.release_spray(Pylon0+i);
            object.inherit_store(r,i,{});
            debris.push_back(object);
            // The FDM carries this store as a point load. Release it with
            // the local velocity of the rotating airframe, without a kick.
            parent.remove_mass(r.weight_kg,r.location,{});
            a.structure.station(i,0.);
            r.state=Rack::empty;
            r.phase=r.weight_kg=r.fuel_kg=r.transfer_kg_s=r.leak_kg_s=0.;
            dropped=true;
        }
        if(!dropped)return;
        a.flight.mass_kg=parent.mass;
        parent.write_mass(a.flight);
        a.commands.stores_kg=a.avionics.weight();
        if(a.avionics.rack>=0 && !a.avionics.mounts[a.avionics.rack].attached())a.avionics.cycle_weapon();
    } else a.command(name,value);
    record(std::string(name),a,-1,-1,value);
}

void World::fault(int id,int part,double severity,bool fire){
    auto& a=at(id);
    if(part<0 || part>=part_count || !a.structure.part(part).active || !std::isfinite(severity))
        throw std::invalid_argument("Invalid airframe station");
    a.structure.hit(part,training_blow(a.structure.part(part),part,severity,fire));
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

void World::separate(AircraftSlot& a,double fraction) {
    separate_stores(a,fraction);
    const auto frame=a.frame();
    const bool fdm_active=a.alive() && !a.structure.exhausted() && !a.structure.lost() && a.aboard();
    // One inventory for everything the aircraft still carries and all that
    // leaves in this step. The boxes, tanks and stores add up to its mass.
    const auto tank_box=[&](int i){return fuel_tanks(a.spec).tank[i].half;};
    const auto released=a.structure.take_detached();
    MassSum rest;
    for(const auto& p:a.structure.parts()){
        if(!p.active || p.detached)continue;
        const int id=int(&p-a.structure.parts().data());
        const double load=pylon(id)?p.payload:0.;
        const auto& grid=a.structure.volume(id);
        if(grid.lost && grid.lost<MaterialGrid::size){
            // What is left of a part sits where its sound cells are.
            const Vec cell=MaterialGrid::point(p,6.5,2.5,2.5)-p.center;
            const double kg=(p.mass-load)/(MaterialGrid::size-grid.lost);
            for(int k=0;k<MaterialGrid::size;++k)if(grid.strain[k]<1.f)
                rest.add(kg,MaterialGrid::point(p,k/16+.5,k/4%4+.5,k%4+.5),cell);
        }else rest.add(p.mass-load,p.center,p.half);
        if(load>0.)rest.add(load,a.avionics.mounts[id-Pylon0].location,{},true);
    }
    for(int i=0;i<3;++i){
        const int root=i==0?RootL:i==1?RootR:Keel;
        if(!a.structure.part(root).detached)rest.add(a.flight.tanks_kg[i],a.dynamics.tank_position(i),tank_box(i),true);
    }
    MassSum joined=rest;
    std::array<WingRelease,2> departing_fuel{};
    for(const auto& event:released){
        const auto& part=a.structure.part(event.part);
        const int tank=event.part==RootL?0:event.part==RootR?1:-1;
        const double load=pylon(event.part)?part.payload:0.;
        joined.add(event.mass-load,tank>=0?event.offset:part.center,part.half);
        if(load>0.)joined.add(load,a.avionics.mounts[event.part-Pylon0].location,{},true);
        if(tank>=0){
            const double kg=a.flight.tanks_kg[tank];
            const auto& wing=a.systems.state().tanks[tank].wing;
            auto& load=departing_fuel[tank];
            if(wing.plan && kg>0.)load=wing.uncouple(fuel_tanks(a.spec),tank,kg);
            else load.attached=load.carried=a.dynamics.tank_position(tank);
            joined.add(kg,load.attached,tank_box(tank),true);
        }
    }
    std::vector<unsigned> sheet_serial;
    const auto losses=a.structure.take_skin();
    if(!losses.empty()){
        auto& f=a.flight;
        const auto motion=Motion::flight(f);
        auto remainder=motion;
        MassSum whole=joined;
        for(const auto& loss:losses)whole.add(loss.mass,loss.center,loss.half);
        const Vec bias=remainder.reduce(whole,joined);
        FragmentSet cloud;
        cloud.serial=++serial;cloud.owner=a.id;
        cloud.origin=a.geo();cloud.wet=a.water_contact;
        cloud.ground_contact=f.wow;
        cloud.shards.reserve(losses.size());
        std::array<double,part_count> removed{},spent{};
        std::array<bool,part_count> separated{};
        std::array<Vec,part_count> first{},second{};
        std::vector<int> index;
        std::vector<Debris> sheets;
        for(const auto& loss:losses){
            if(loss.mass<1.e-8)continue;
            const auto c=loss.center,d=loss.half;
            removed[loss.part]+=loss.mass;
            spent[loss.part]+=std::max(0.,loss.work);
            first[loss.part]+=c*loss.mass;
            second[loss.part]+=Vec{c.x*c.x+d.x*d.x/3.,c.y*c.y+d.y*d.y/3.,c.z*c.z+d.z*d.z/3.}*loss.mass;
            if(loss.island>=0){
                separated[loss.part]=true;
                if(index.empty()){
                    index.resize(losses.size(),-1);
                    sheet_serial.resize(losses.size());
                }
                auto& n=index.at(loss.island);
                if(n<0){
                    n=int(sheets.size());
                    Debris sheet{a.id,loss.part,{}, {},motion.attitude(),motion.omega};
                    sheet.serial=++serial;
                    sheet_serial[loss.island]=sheet.serial;
                    sheet.mass=0.;
                    if(loss.part>=RootL && loss.part<=WingR){
                        const auto& wing=a.structure.wing_state((loss.part-RootL)%2);
                        for(const auto& edge:wing.edge)for(Vec v:{edge.front,edge.rear})
                            for(double q:{v.x,v.y,v.z})sheet.sheet_rails.push_back(int(std::round(q*10000.)));
                    }
                    sheets.push_back(std::move(sheet));
                }
                auto& plate=sheets[n];
                plate.source_center+=c*loss.mass;
                plate.mass+=loss.mass;
                plate.cluster.push_back({loss.tile,c,d,loss.mass,loss.capacity});
                continue;
            }
            // The lost voxel already has a location and volume. Creating a
            // separate random cloud inside its bounding box discards both.
            auto& chip=cloud.shards.emplace_back();
            chip.part=loss.part;chip.mass=loss.mass;
            chip.center=frame.world(loss.center);chip.half=loss.half;
            chip.velocity=motion.point_velocity(loss.center+bias);
            if(loss.impulse.squared()>0.){
                // Solve the relative energy including rotational recoil.
                // Later chips see all earlier impulses in this same batch.
                const Vec direction=frame.world(loss.impulse.normalized());
                const double inv=1./loss.mass+remainder.inverse_mass(loss.center,direction);
                const double dv=(chip.velocity-remainder.point_velocity(loss.center)).dot(direction);
                const double budget=.5*loss.impulse.squared()/loss.mass;
                const double cap=(std::sqrt(dv*dv+2.*inv*budget)-dv)/inv;
                const Vec j=direction*std::min(cap,loss.impulse.length());
                chip.velocity+=j/loss.mass;
                remainder.apply(loss.center,-j);
                if(fdm_active)a.dynamics.impulse(loss.center,-frame.body(j));
            }
            chip.axes=frame;chip.omega=frame.world(motion.omega);
            chip.seed=std::fmod(double(cloud.shards.size())*.61803398875,1.);
            chip.heat=a.structure.part(loss.part).fire;
            cloud.work+=loss.work;
        }
        for(auto& plate:sheets){
            plate.source_center=plate.source_center/plate.mass;
            for(auto& cell:plate.cluster)cell.center-=plate.source_center;
            plate.measure_cluster();
            plate.pos=frame.world(plate.source_center).added_to(a.geo());
            plate.vel=motion.point_velocity(plate.source_center+bias);
            debris.push_back(std::move(plate));
        }
        if(!cloud.shards.empty())wreckage.push_back(std::move(cloud));
        remainder.write_mass(f);
        for(int id=0;id<part_count;++id){
            const auto kg=removed[id];
            if(kg<=0.)continue;
            const auto c=first[id]/kg,q=second[id]/kg;
            auto extent=[](double x,double xx){return std::sqrt(3.*std::max(.000001,xx-x*x));};
            const Vec h{extent(c.x,q.x),extent(c.y,q.y),extent(c.z,q.z)};
            if(fdm_active){
                if(separated[id])a.dynamics.shed(kg,c+bias,h);
                else a.dynamics.erode(kg,c+bias,h);
            }
            f.mass_kg=std::max(0.,f.mass_kg-kg);
            const bool repeated=std::any_of(history.rbegin(),history.rend(),[&](const auto& e){
                return !since(e.tick,.08) &&
                       e.name=="shedding" && e.actor==a.id && e.part==id;
            });
            if(!repeated){
                record("shedding",a,-1,id,kg,Weapon::none,frame.world(c).added_to(a.geo()),fraction);
                history.back().resonator={id,h,{},kg,a.structure.part(id).plastic_loss,spent[id]};
            }
        }
    }
    std::array<unsigned,part_count> departing{};
    // A wing root and the outer wing on it let go together. Each piece keeps
    // the motion all of them shared before the step. Taking them in turn
    // gave the outer wing the spin which the root's recoil had just put on
    // the hull, times its arm: up to 193 m/s at a B-52's wing tip.
    const Motion shared=Motion::flight(a.flight);
    Motion motion=shared;
    const Vec bias=released.empty()?Vec{}:motion.reduce(joined,rest);
    for(const auto& event:released){
        auto& f=a.flight;
        const auto& part=a.structure.part(event.part);
        const int tank=event.part==RootL?0:event.part==RootR?1:-1;
        const double fuel=tank<0?0.:f.tanks_kg[tank];
        // A sheet cut may already have transferred every rib and web.
        // No dry carrier then remains to hold the tank's point mass.
        const bool uncontained=tank>=0 && event.mass<=1.e-6;
        const double mass=event.mass+fuel;
        const auto fuel_at=tank>=0?departing_fuel[tank].carried:Vec{};
        const double spray=tank>=0?departing_fuel[tank].discharge_kg:0.;
        // A material island can carry the entire outer wing, including
        // its ribs. An empty former carrier has no second separation.
        if((event.part==WingL || event.part==WingR) && mass<=1.e-6)continue;
        Station* carried=pylon(event.part) && part.payload>0.?&a.avionics.mounts[event.part-Pylon0]:nullptr;
        const auto shift=carried?(carried->location-part.center)*(part.payload/mass):
            fuel>spray?(fuel_at-event.offset)*((fuel-spray)/(mass-spray)):Vec{};
        const auto offset=uncontained?fuel_at:event.offset+shift;
        const double metal=event.mass-(pylon(event.part)?part.payload:0.);
        const auto inherited=shared.point_velocity(offset+bias*(metal/std::max(1.e-9,mass)));
        // Lattice velocity is relative motion at the joint. Accelerating
        // the departing object by that full amount AND recoiling the
        // parent used to create kinetic energy, especially at long arms.
        // The nodes carry the metal alone. Fuel in its tank takes a share of
        // that momentum. At the speed of the metal the two wings of a 747
        // with 65 t each left with 17 MJ out of nothing.
        const auto kick=frame.world(event.impulse)*(event.mass/std::max(1.e-9,mass));
        const double recoil_ratio=mass*motion.inverse_mass(offset,kick.normalized());
        const auto separation=kick/std::sqrt(1.+recoil_ratio);
        Debris piece{a.id,event.part,frame.world(offset).added_to(a.geo()),
                     inherited+separation,shared.attitude(),event.spin+shared.omega};
        piece.half=part.half;piece.mass=mass;piece.serial=++serial;piece.source_center=part.center;
        if(gear_part_id(event.part))piece.wheel_rate=a.release_leg(gear_index(event.part)).rate;
        // The detachable tank and the inboard line share a single fuel
        // inventory. Only the charged, open side of a severed coupling
        // drains here. The remaining liquid travels with the loose tank.
        if(tank>=0 && !uncontained)piece.tank_center=fuel_at-part.center;
        a.fuel_released_kg+=spray;
        piece.fuel=fuel-spray;
        if(carried){
            piece.source_center+=shift;
            const auto d=carried->location-piece.source_center;
            const auto h=part.payload_half;
            piece.half={std::max(part.half.x+std::abs(shift.x),h.x+std::abs(d.x)),
                        std::max(part.half.y+std::abs(shift.y),h.y+std::abs(d.y)),
                        std::max(part.half.z+std::abs(shift.z),h.z+std::abs(d.z+part.payload_center_z))};
        }
        // The position above is that of the mass centre. Without this shift
        // the ties between a wing and the engine on it start out of line,
        // and pulling them straight released megajoules.
        if(!uncontained)piece.removed_center=offset-piece.source_center;
        piece.mass-=spray;
        piece.work_capacity=section_material(a.spec,event.part).specific_work()*event.mass*
            std::max(.024,.183*(1.-part.fatigue)*(1.-.74*part.fire));
        piece.spray=a.structure.release_spray(event.part);
        piece.leak_point=part.breached?part.breach-part.center:Vec{};
        if(carried && carried->broken()){
            // A failed rail can leave in the same interval as a torn
            // store. Split the aggregate before handing it to debris.
            // The parent mass change below still owns the full event.
            const auto load_arm=carried->location-piece.source_center;
            const auto joint=frame.world(load_arm).added_to(piece.pos);
            fracture_store(a,event.part-Pylon0,joint,piece.vel+frame.world(piece.spin.cross(load_arm)),
                           piece.attitude,fraction);
            piece.pos=frame.world(-shift).added_to(piece.pos);
            piece.vel-=frame.world(piece.spin.cross(shift));
            piece.work_capacity*=std::max(0.,1.-part.payload/piece.mass);
            piece.mass-=part.payload;
            piece.source_center=part.center;
            piece.half=part.half;
        }else if(carried)piece.inherit_store(*carried,event.part-Pylon0,carried->location-piece.source_center);
        if(tank>=0 && spray>0.){
            const auto& outlet=a.systems.state().tanks[tank];
            piece.spray.vent_area=std::max(piece.spray.vent_area,outlet.vent_m2);
        }
        piece.material=a.structure.volume(event.part);
        for(int i=0;i<a.spec.engine_count;++i)if(event.part==engine_part(i)){
            const auto& drive=a.spec.units[i];
            const auto& shaft=f.engines[i];
            auto& rotor=piece.rotor;
            rotor.sense=drive.sense;
            if(drive.paired){
                rotor.paired=true;
                rotor.phase=shaft.prop_angle;
                rotor.speed=shaft.shaft_rpm*std::numbers::pi/30.;
                rotor.pitch=shaft.blade_deg;
                rotor.radius=.5*drive.diameter;
                rotor.inertia=av90::inertia;
                for(int b=0;b<8;++b){
                    const auto fraction=a.structure.blade_tip(i,b);
                    rotor.tips[b]=fraction<1.?rotor.radius*fraction:0.;
                }
            }else if(drive.type==PropulsionType::jet){
                rotor.phase=a.fan_phase[i];
                const auto ref=jet_rotor(drive.id,f.sound_mps,2.*part.half.x);
                const double hz=single_spool_rpm(drive.id)>0.?shaft.shaft_rpm/60.:
                    ref.low_hz*std::clamp(shaft.n1*.01,0.,1.4);
                rotor.speed=2.*std::numbers::pi*hz;
                rotor.radius=.84*part.half.x;
                rotor.inertia=.054*piece.mass*rotor.radius*rotor.radius;
            }
        }
        if(uncontained){
            // Do not spawn a rigid, fuel-only duplicate of the wing.
            // The loose liquid inherits the velocity at its actual tank
            // station. Only the line charge above drains into the hull.
            const auto air=air_at(mission,piece.pos,time(),a.initial.ground_m);
            const double heat=a.water_contact?0.:std::max(piece.spray.heat,piece.spray.fire);
            wake.release(a.id,event.part,piece.serial,piece.pos,piece.vel,air.wind,air.density,
                         piece.fuel+piece.spray.mist_kg,heat,4.*part.half.y*part.half.z);
            a.fuel_released_kg+=piece.fuel;
            if(piece.fuel>0.)record("spill",a,-1,event.part,piece.fuel,Weapon::none,piece.pos,fraction);
        }else if(mass>1.e-6 && piece.material.lost<MaterialGrid::size){
            departing[event.part]=piece.serial;
            if(part.parent>=0 && !event.retained.empty()){
                piece.carrier=event.island>=0?sheet_serial.at(event.island):departing[part.parent];
                if(piece.carrier)piece.fasteners=event.retained;
            }
            debris.push_back(piece);
        }
        const double dry=event.mass-part.payload;
        if(fdm_active && dry>1.e-6)a.dynamics.shed(dry,(tank>=0?event.offset:part.center)+bias,part.half);
        if(tank>=0){
            // Fuel and dry structural mass are independent JSB inputs.
            // Always clear the tank, including when dry was zero.
            if(fdm_active)a.dynamics.release_tank(tank,fuel_at);
            f.tanks_kg[tank]=0;
            f.fuel_kg=std::max(0.,f.fuel_kg-fuel);
            a.systems.clamp_tank(tank,0.);
            if(spray>0.){
                const auto& trunk=a.structure.part(Keel);
                const Vec seam{std::copysign(trunk.half.x,part.center.x),part.center.y,part.center.z};
                // Heat at the broken coupling is shared by the wet spray
                // and the surrounding metal. No ignition without fuel.
                const double rise=event.release.joules/(460.*std::max(.001,spray));
                const double heat=std::max(trunk.heat,part.heat)+rise/480.;
                if(!a.water_contact)a.structure.breach_fuel(Keel,seam,spray,heat);
                record("spill",a,-1,event.part,spray,Weapon::none,frame.world(seam).added_to(a.geo()),fraction);
            }
        }
        f.mass_kg=std::max(1.,f.mass_kg-mass);
        // The relative velocity of a separated shard entails the equal and
        // opposite impulse on what remains of the connected airframe.
        const auto recoil=-separation*mass;
        if(fdm_active)a.dynamics.impulse(offset,frame.body(recoil));
        motion.apply(offset,recoil);
        motion.write_mass(f);
        for(int i=0;i<a.spec.engine_count;++i)if(event.part==engine_part(i)){
            if(f.engines[i].running)
                record("engine_off",a,-1,i,0.,Weapon::none,piece.pos,fraction);
            a.dynamics.release_engine(i);
            f.engines[i]={};
            a.commands.run[i]=false;
        }
        if(gear_part_id(event.part)){
            const int wheel=gear_index(event.part);
            a.leg_travel[wheel]=0.;
            a.rotation[wheel]=a.wheel_rate[wheel]=a.strut_travel[wheel]=0.;
            a.flight.leg_fraction[wheel]=0.;
            a.flight.wheels[wheel]={};
            a.impact_load[wheel]=0.;
            record("strut_loss",a,-1,event.part,mass,Weapon::none,piece.pos,fraction);
        }
        if(pylon(event.part)) {
            const auto number=event.part-Pylon0;
            auto& mount=a.avionics.mounts[number];
            mount.state=Rack::damaged;
            mount.weight_kg=mount.fuel_kg=mount.transfer_kg_s=mount.leak_kg_s=0.;
            if(a.avionics.rack==number)a.avionics.cycle_weapon();
            record("mount_lost",a,-1,number,part.load_factor,mount.store,piece.pos,fraction);
            history.back().sound=event.release;
        }
        record(piece.carrier?"carried":"separation",a,-1,event.part,0.,Weapon::none,piece.pos,fraction);
        if(!pylon(event.part))history.back().sound=event.release;
    }
    if(a.structure.exhausted()){finish_wreck(a,fraction);return;}
    if((a.structure.lost() || !a.aboard()) && a.alive()){
        a.enter_wreck(End::wreck);
        record("structural_loss",a,-1,-1,0.,Weapon::none,{},fraction);
    }
    auto& state=a.flight;
    const auto& hull=a.structure.part(Keel);
    const double liquid=state.tanks_kg[2];
    const auto cells=fuel_tanks(a.spec).cells();
    if((a.end!=End::wreck && a.end!=End::water) || liquid<=0. || cells.empty())return;
    const auto origin=a.dynamics.tank_position(2);
    auto body=Motion::flight(state);
    double spilled=liquid;
    Vec velocity;
    const bool bare=std::abs(state.mass_kg-liquid-hull.mass)<=1.e-6*state.mass_kg;
    if(const auto freed=bare?
       empty_unbacked_tank(body,hull,a.structure.volume(Keel),cells,origin,liquid,debris,a.id):std::nullopt)
        velocity=*freed;
    else{
        const double held=std::min(a.tank_support,held_share(a.structure,cells));
        if(held>=a.tank_support)return;
        spilled=std::min(liquid*(1.-held/a.tank_support),body.mass-.01);
        a.tank_support=held;
        if(spilled<=1.e-6)return;
        if(bare && held<=0.)velocity=free_shell(body,hull,a.structure.volume(Keel),origin,spilled);
        else{
            velocity=body.point_velocity(origin);
            body.remove_mass(spilled,origin,{});
        }
    }
    body.write_mass(state);
    state.mass_kg=body.mass;
    state.tanks_kg[2]=std::max(0.,liquid-spilled);
    state.fuel_kg=state.tanks_kg[0]+state.tanks_kg[1]+state.tanks_kg[2];
    a.systems.clamp_tank(2,state.tanks_kg[2]);
    if(state.tanks_kg[2]<=0.)a.dynamics.release_tank(2);
    a.fuel_released_kg+=spilled;
    const auto site=frame.world(origin).added_to(a.geo());
    const auto air=air_at(mission,site,time(),a.initial.ground_m);
    const auto extent=fuel_tanks(a.spec).tank[2].half;
    wake.release(a.id,Keel,++serial,site,velocity,air.wind,air.density,spilled,
                 a.water_contact?0.:std::max(hull.heat,hull.fire),4.*extent.x*extent.y);
    record("spill",a,-1,Keel,spilled,Weapon::none,site,fraction);
}

// A skin contact can precede main-wheel touchdown or coexist with a
// compressed suspension. Keep that suspension in its own solver as
// long as a connected, downlocked leg can transmit a normal reaction.
static bool rolling_support(const AircraftSlot& a,Vec normal){
    const auto up=a.frame().up;
    for(int i=0;i<a.spec.leg_count;++i){
        const auto& member=a.structure.part(gear_part(i));
        if(!member.active || member.detached || a.leg_travel[i]<=.99)continue;
        if(a.flight.wheels[i].load_n>0. || up.dot(normal)>0.)return true;
    }
    return false;
}

void World::examine_ground(AircraftSlot& a,const FlightState& old){
    auto& f=a.flight;
    a.water_contact=false;
    const bool previously_in_water=a.water.contact;
    a.water.contact=false;
    if(f.agl_m>std::max({18.,a.spec.span_m*.57,a.spec.length_m*.65})) {
        a.wheels=false;
        return;
    }
    const auto surface=Floor::sample(ground,a.geo());
    if(surface.water){
        Motion body=Motion::flight(f);
        auto skin=collision_skin(a.structure,f,a.systems.state().controls.gear);
        const auto previous=a.water.ingestion;
        const double previous_work=a.water.crush_work;
        a.interact_water(body,surface,skin,fixed_dt,true);
        a.water_contact=a.water.contact;
        if(!a.water_contact)return;
        a.wheels=false;
        if(!previously_in_water && (a.last_scrape<0 || since(a.last_scrape,.17))){
            a.previous_sink=std::max(0.,-old.climb_mps);
            record("water",a,-1,a.water.first,a.previous_sink);
            history.back().deposited=std::max(0.,a.water.crush_work-previous_work);
            a.last_scrape=tick;
        }
        for(int i=0;i<a.spec.engine_count;++i)
            if(previous[i]<1. && a.water.ingestion[i]>=1.)record("ingestion",a,-1,i);
        const Vec delta=body.velocity-a.velocity();
        f.nz+=delta.y/(gravity*fixed_dt);
        f.east_mps=body.velocity.x; f.north_mps=-body.velocity.z; f.climb_mps=body.velocity.y;
        f.q_rad_s=body.omega.x; f.r_rad_s=-body.omega.y; f.p_rad_s=-body.omega.z;
        // Contact is an observation. No touchdown award, change of flight
        // model or shutdown is triggered by elapsed time in water.
        return;
    }
    const double sink=std::max(0.,-old.climb_mps);
    if(f.wow && !a.wheels) {
        a.wheels=true; a.previous_sink=sink;
        const auto clearance=[&](const FlightState& state){
            const Frame attitude(state.heading_deg,state.pitch_deg,state.roll_deg);
            return state.agl_m*surface.normal.y+lowest_tyre(a.spec,attitude,surface.normal,&a);
        };
        const double gap_old=std::max(0.,clearance(old));
        const double drop=gap_old-clearance(f);
        const double sub_f=drop>0.?saturate(gap_old/drop):1.;
        record("touchdown",a,-1,-1,sink,Weapon::none,{},sub_f);
        // JSBSim computes spring, damping, friction and contact impulses.
        // The structural solver already receives each actual wheel force.
    }
    if(!f.wow && a.wheels && f.agl_m>a.spec.gear_height_m+.64){
        record("liftoff",a,-1,-1,speed(f));
        a.wheels=false;
    }
    Motion body=Motion::flight(f);
    double peak=0.,contact_fraction=0.;
    Vec strongest{};
    std::array<double,part_count> work{},opened{};
    bool bearing=false;
    int first=-1;
    const auto gear=a.systems.state().controls.gear;
    const auto cells=collision_skin(a.structure,f,gear);
    MountReactions reactions{};
    for(const auto& cell:cells){
        const int part=cell.bounds.part;
        if(gear_part_id(part) && !surface.water)continue;
        const auto& section=a.structure.part(part);
        const Vec base=body.basis.world(cell.bounds.center);
        if(cell.rotor<0 && f.agl_m*surface.normal.y+base.dot(surface.normal)>cell.bounds.half.length()+
                fixed_dt*body.point_velocity(cell.bounds.center).length())continue;
        for(int k=0;k<8;++k){
            if(section.detached)break;
            const Vec arm=cell.point[k];
            const auto patch=ground_contact(body,surface,a.structure,cell,arm,fixed_dt,reactions,&f,k);
            const auto force=patch.impulse.length();
            if(force<1.e-4)continue;
            const Vec local=body.basis.body(patch.impulse);
            if(cell.rotor>=0)a.dynamics.propeller_contact(cell.rotor,f.engines[cell.rotor].shaft_rpm,
                                                         a.structure.propeller_load(cell.rotor));
            const double prior=section.opened_m2;
            a.dynamics.impulse(arm,local);
            a.structure.crush(part,arm,local,.134+.05*section.half.length(),
                              patch.material_work(),cell.interval,cell.panel,cell.bearing_cell);
            a.ground_load(part,patch,local);
            work[part]+=patch.dissipated;
            opened[part]+=std::max(0.,section.opened_m2-prior);
            if(first<0 || patch.fraction<contact_fraction || (patch.fraction==contact_fraction && force>peak)){
                peak=force;first=part;strongest=arm;contact_fraction=patch.fraction;
            }
            bearing|=part==Keel || part==Nose || part==Tail ||
                     ((part==MotorL || part==MotorR) && section.parent==Keel);
        }
    }
    if(first<0)return;
    f.east_mps=body.velocity.x;f.climb_mps=body.velocity.y;f.north_mps=-body.velocity.z;
    f.q_rad_s=body.omega.x;f.r_rad_s=-body.omega.y;f.p_rad_s=-body.omega.z;
    const auto point=body.basis.world(strongest).added_to(body.pos);
    const auto report=[&](const char* key,double value){
        record(key,a,-1,first,value,Weapon::none,point,contact_fraction);
        for(int id=0;id<part_count;++id)
            history.back().account(id,work[id],opened[id]);
    };
    if(bearing && !rolling_support(a,surface.normal)) {
        // With no remaining tyre support, the residual integrator handles
        // sliding on the fuselage. Structural loss is checked independently
        // in separate(), even with intact struts.
        a.enter_wreck(End::wreck);
        report("impact",sink);
    }else if(a.last_scrape<0 || since(a.last_scrape,.20)) {
        double energy=0.;
        for(double joules:work)energy+=joules;
        report("scrape",energy);
        a.last_scrape=tick;
    }
}

void World::advance_actor(AircraftSlot& a,const LoadStep& staged){
    if(a.end==End::shattered)return;
    const auto& previous=staged.previous;
    if(staged.loose){
        const bool on_surface=previous.wow;
        const double sink=-previous.climb_mps;
        for(int i=0;i<a.spec.engine_count;++i)if(previous.engines[i].running!=a.flight.engines[i].running)
            record(a.flight.engines[i].running?"engine_on":"engine_off",a,-1,i,0.,Weapon::none,{},1.);
        if(!on_surface && a.flight.wow && (a.last_scrape<0 || since(a.last_scrape,.27))) {
            const bool measured=!a.water_contact && a.surface_work.peak_j>0.;
            const auto part=measured?a.surface_work.part:a.impact_part;
            const auto point=measured?a.surface_work.point:a.impact_site;
            record(a.water_contact?"water":"impact",a,-1,part,std::max(0.,sink),
                   Weapon::none,a.frame().world(point).added_to(a.geo()));
            history.back().deposited=std::max(0.,a.contact_energy-staged.contact_work);
            a.last_scrape=tick;
        }
        separate(a,1.);
        return;
    }
    if(staged.failed){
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
    a.ground_time=f.wow && !a.water_contact?a.ground_time+fixed_dt:0;
    if(a.ground_time>1.7 && speed(f)<18. && !a.task.landed && time()>10. && a.initial.airborne) {
        a.task.landed=true;
        record("landed",a);
    }
    for(int i=0;i<a.spec.engine_count;++i) {
        if(previous.engines[i].running!=f.engines[i].running)
            record(f.engines[i].running?"engine_on":"engine_off",a,-1,i);
    }
    separate(a,1.);
}

void World::update_debris(unsigned previous_serial){
    for(auto& d:debris){
        if(d.serial>previous_serial)continue;
        d.age+=fixed_dt;
        if(d.wheel_rate!=0.){
            // The free hub retains its angular speed, but no longer
            // receives a brake command from the parent aircraft.
            const double drag=AircraftSlot::wheel_coast_rate;
            const double lost=d.wheel_rate*(-std::expm1(-drag*fixed_dt));
            d.wheel_turn=std::remainder(d.wheel_turn+lost/drag,2.*std::numbers::pi);
            d.wheel_rate-=lost;
        }
        // A drained tank can go to sleep without another spray update.
        if(d.fuel<=0.)d.leak_kg_s=0.;
        if(d.stopped && d.rotor.speed<.001 && d.spray.mist_kg<=0. && d.spray.fire<=0. && d.spray.hot_products_kg<=0. &&
           (d.fuel<=0. || d.spray.vent_area<=0.))continue;
        if(!d.serial)d.serial=++serial;
        Motion body{d.pos,Frame(-d.attitude.y/radians,d.attitude.x/radians,-d.attitude.z/radians),
                    d.vel,d.spin,d.inertia(),d.mass};
        const Vec half=d.half;
        if(!d.stopped)strike_fittings(d,body);
        const auto air=air_at(mission,d.pos,time(),at(d.owner).initial.ground_m);
        const Vec wind=air.wind;
        const Vec area{half.y*half.z*3.13,half.x*half.z*3.89,half.x*half.y*2.12};
        const double density=air.density;
        const double z=ground.surface(body.pos.lat,body.pos.lon);
        const bool close=body.pos.alt-z<half.length()+body.velocity.length()*fixed_dt+.75;
        const auto floor=close?Floor::sample(ground,body.pos):Floor{z,{0,1,0},false};
        if(d.rotor.inertia>0.){
            const double axial=-(body.velocity-wind).dot(body.basis.back);
            const bool immersed=floor.water && body.pos.alt<=z;
            d.rotor.advance(axial,immersed?1000.:density,
                double(d.material.lost)/MaterialGrid::size+(d.stopped?1.:0.),fixed_dt);
        }
        if(d.stopped)d.settle_tank(body);
        if(d.spray.mist_kg>0. || d.spray.fire>0. || d.spray.hot_products_kg>0. || d.fuel>0.){
            const double pressure=air.pressure_pa/101325.;
            const Vec point=d.leak_point-d.removed_center;
            const auto outlet=body.basis.world(point).added_to(d.pos);
            d.advance_spray(pressure,density,(body.point_velocity(point)-wind).length(),
                            floor.water && outlet.alt<=z);
            if(const double kg=d.spray.discharge();kg>0.){
                wake.release(d.owner,d.part,d.serial,outlet,body.point_velocity(point),wind,density,
                    kg,std::max(d.spray.heat,d.spray.fire),d.spray.vent_area);
            }
            if(d.spray.flash_kg>0.){
                record("fuel_flash",at(d.owner),-1,d.part,d.spray.flash_kg,Weapon::none,outlet,1.);
                history.back().source_energy=d.spray.flash_kg*jet_fuel_heat_j_kg;
            }
            d.balance_discharge(body);
        }
        if(d.stopped)continue;
        const int steps=std::clamp(int(std::ceil((body.omega.length()*half.length()+body.velocity.length())
                                      *fixed_dt/.46)),1,16);
        const double h=fixed_dt/steps;
        bool contact=false;
        double patch_work=0.;
        // A corner can separate and hit again. Keep the actual contact
        // location and time. Erosion is not required for an audible strike.
        d.surface_work.peak_j=0.;
        struct Exposure { double work=0.,normal_work=0.,peak=0.,fraction=0.; Vec normal{}; Geo point{}; };
        std::array<Exposure,8> exposure{};
        std::array<Vec,8> support;
        for(int j=0;j<8;++j)support[j]=d.contact_corner(j);
        for(int sub=0;sub<steps;++sub) {
            body.velocity.y-=gravity*h;
            const auto local_floor=close && sub?floor.shifted(Vec::between(d.pos,body.pos)):floor;
            for(int j=0;j<8;++j){
                const auto local=support[(j+sub)%8];
                airflow(body,local,area,wind,density,h/8.);
                if(close){
                    auto p=strike_floor(body,local_floor,local,half.x*half.z*.47,half.y*1.2,h);
                    if(p.dissipated>0.){
                        auto& site=exposure[(j+sub)%8];
                        site.work+=p.dissipated;
                        site.normal_work+=p.dissipated-p.slide_j;
                        if(p.dissipated>site.peak){
                            site.peak=p.dissipated;
                            site.fraction=(sub+p.fraction)/steps;
                            site.point=body.basis.world(local).added_to(body.pos);
                        }
                        d.surface_work.sample(d.part<0 && d.station>=0?Pylon0+d.station:d.part,p);
                        site.normal+=body.basis.body(floor.normal)*p.dissipated;
                        patch_work+=p.dissipated;
                    }
                    contact|=p.impulse.squared()>0.;
                }
            }
            double remaining=h;
            if(body.pos.alt-z<535.){
                // Sweep the actual residual support vertices. The centre
                // can miss a wall which the end of a torn panel clips.
                FlightSurface first;
                int corner=-1;
                for(int j=0;j<8;++j){
                    const auto tip=body.basis.world(support[j]).added_to(body.pos);
                    const auto v=body.point_velocity(support[j]);
                    auto hit=scenery_.sweep(tip,v*h,.006,false);
                    if(hit.part>=0 && hit.fraction<first.fraction && v.dot(hit.normal)<-.001){
                        first=hit;corner=j;
                    }
                }
                if(corner>=0){
                    body.integrate(h*first.fraction);
                    remaining=h*(1.-first.fraction);
                    const auto r=support[corner];
                    const auto before=body.point_velocity(r);
                    const auto axis=first.normal;
                    const auto impulse=axis*(std::max(0.,-before.dot(axis))*1.06/body.inverse_mass(r,axis));
                    body.apply(r,impulse);
                    const double work=std::max(0.,-.5*impulse.dot(before+body.point_velocity(r)));
                    exposure[corner].normal+=body.basis.body(axis)*work;
                    exposure[corner].work+=work;
                    exposure[corner].normal_work+=work;
                    if(work>exposure[corner].peak){
                        exposure[corner].peak=work;
                        exposure[corner].fraction=(sub+first.fraction)/steps;
                        exposure[corner].point=body.basis.world(r).added_to(body.pos);
                    }
                    contact=true;
                    patch_work+=work;
                }
            }
            body.integrate(remaining);
        }
        const auto previous_mask=d.support_mask;
        d.support_mask=0;
        int peak_corner=-1;
        double strike_work=0.;
        for(int j=0;j<8;++j){
            const auto& site=exposure[j];
            if(site.work<=0.)continue;
            d.strike_tank(support[j],site.work);
            d.support_mask|=1u<<j;
            if(previous_mask&(1u<<j))continue;
            strike_work+=floor.water?site.work:site.normal_work;
            if(peak_corner<0 || site.normal_work>exposure[peak_corner].normal_work)peak_corner=j;
        }
        const double resolution=std::clamp(.002*std::min({half.x,half.y,half.z}),.0002,.004);
        const bool new_strike=peak_corner>=0 && strike_work>d.mass*gravity*resolution;
        if(new_strike){
            const auto& hit=exposure[peak_corner];
            record(floor.water?"water_fragment":"part_impact",at(d.owner),-1,d.part,strike_work,d.store,hit.point,hit.fraction);
            history.back().deposited=strike_work;
            const double carried=external_tank(d.store)?d.fuel:0.;
            history.back().resonator={d.part,half,support[peak_corner],d.mass-carried,0.,0.,carried,d.wall.area_m2};
        }
        if(patch_work>0. && d.work_capacity>0.){
            const auto origin=d.removed_center;
            for(int j=0;j<8 && d.mass>0.;++j){
                const auto& site=exposure[j];
                if(site.work<=0.)continue;
                const Vec point=support[j]+origin-d.removed_center;
                auto chips=d.erode(body,point,site.normal.normalized(),site.work,floor.water);
                if(chips.shards.empty())continue;
                chips.serial=++serial;
                chips.ground_contact=true;
                wreckage.push_back(std::move(chips));
            }
            if(d.mass<=0.)continue;
        }
        d.crush+=patch_work;
        d.settle_tank(body);
        // Whoever is strapped into a cabin that broke off stops with it.
        if(d.part==Nose && d.owner>=0)
            at(d.owner).ride(d.source_center+d.removed_center,half,body.velocity-d.vel+Vec{0.,gravity*fixed_dt,0.},body.basis.up);
        d.pos=body.pos;d.vel=body.velocity;d.attitude=body.attitude();d.spin=body.omega;
        const double capacity=d.work_capacity>0.?d.work_capacity:section_material(at(d.owner).spec,Pylon0).specific_work()*d.mass*.17;
        if(contact && !(d.work_capacity>0.) && d.crush>capacity){
            auto cloud=splinter(body,d.half,d.part,d.crush,floor.water,mission.seed+d.serial*51U,d.fuel);
            if(!new_strike && patch_work>0.){
                record(floor.water?"water_fragment":"part_impact",at(d.owner),-1,d.part,patch_work,Weapon::none,d.pos);
                history.back().deposited=patch_work;
                history.back().resonator={d.part,half,{},d.mass,0.};
            }
            cloud.serial=++serial;cloud.owner=d.owner;
            cloud.spray=d.spray.take(1.);
            cloud.ground_contact=true;
            cloud.disperse(cloud.spray.heat,patch_work,4.*half.x*half.z);
            wreckage.push_back(std::move(cloud));
            d.mass=0.;
            continue;
        }
        const double speed=d.vel.squared()+d.spin.squared()*half.squared();
        d.rest_time=contact && speed<.0625?d.rest_time+fixed_dt:0.;
        d.stopped=d.rest_time>.76 || (floor.water && d.pos.alt<z-12.);
    }
    for(auto& d:debris)if(d.carrier && d.serial<=previous_serial){
        auto mate=std::find_if(debris.begin(),debris.end(),[&](const Debris& x){return x.serial==d.carrier;});
        if(mate==debris.end()){
            d.fasteners.clear();d.carrier=0;
            continue;
        }
        if(d.stopped && mate->stopped)continue;
        const auto pulse=d.constrain(*mate,fixed_dt);
        if(d.carrier && d.stopped!=mate->stopped && d.joint_load>std::min(d.mass,mate->mass)*gravity){
            mate->stopped=d.stopped=false;
        }
        if(!d.carrier && d.mass>0.){
            record("separation",at(d.owner),-1,d.part,0.,Weapon::none,d.pos,1.);
            history.back().sound=pulse;
        }
    }
    // Bound resident debris on long sessions while retaining nearby wreckage.
    std::erase_if(debris,[&](const Debris& d){
        if(d.mass<=0.)return true;
        if(d.age<45.)return false;
        return std::none_of(slots.begin(),slots.end(),[&](const auto& a){
            return a->control!=Control::computer && Vec::between(a->geo(),d.pos).squared()<9.e6;
        });
    });
    if(debris.size()>384)debris.erase(debris.begin(),debris.begin()+int(debris.size()-384));
}

void World::finish_wreck(AircraftSlot& a,double fraction){
    if(a.end==End::shattered)return;
    auto& f=a.flight;
    const double work=a.crush_joules;
    const bool grounded=f.wow && !a.water_contact && a.surface_work.peak_j>0.;
    auto where=a.frame().world(grounded?a.surface_work.point:a.impact_site).added_to(a.geo());
    if(grounded)where.alt=ground.surface(where.lat,where.lon);
    // All central grid cells have already left the load path. Only
    // unattributed mass (principally residual fuel) is left on this body.
    // The last packet cannot turn distant intact meshes into particles.
    const auto specific=work/(1000.*std::max(1.,a.spec.dry_mass));
    a.impact_kj_kg=specific;
    record(a.water_contact?"water_breakup":"breakup",a,-1,a.impact_part,specific,Weapon::none,where,fraction);
    if(f.mass_kg>1.e-6){
        auto rest=Motion::flight(f);
        rest.mass=f.mass_kg;
        const double radius=.5*std::cbrt(f.mass_kg/800.);
        const Vec half{radius,radius,radius};
        rest.inertia=Motion::box_tensor(rest.mass,half);
        double fuel=f.fuel_kg;
        for(const auto& m:a.avionics.mounts)if(m.attached())fuel+=m.fuel_kg;
        auto last=splinter(rest,half,Keel,0.,a.water_contact,mission.seed+serial,fuel);
        last.owner=a.id;last.serial=++serial;
        wreckage.push_back(std::move(last));
    }
    a.enter_wreck(End::shattered);
    a.end=End::shattered;a.impact_time=a.life;
    // Retain only the anchor and impact diagnostics on the former parent.
    // Once the last support is gone the old model origin may lie beyond
    // the torn shell. Anchor the retired view to the measured contact.
    // Debris and the final mass packet above retain their integrated poses.
    if(grounded){
        f.latitude_deg=where.lat;f.longitude_deg=where.lon;
        f.altitude_m=f.ground_m=where.alt;
        f.agl_m=0.;
    }else if(!a.water_contact && f.agl_m<0.){
        // A fracture front can finish after the last contact. Recenter
        // the retired camera at the final mass, never move the packet.
        const auto center=a.frame().world(f.mass_center).added_to(a.geo());
        f.latitude_deg=center.lat;f.longitude_deg=center.lon;
        f.ground_m=ground.surface(center.lat,center.lon);
        f.altitude_m=std::max(f.ground_m,center.alt);
        f.agl_m=f.altitude_m-f.ground_m;
    }
    f.mass_center={};
    a.structure.retire();
    a.systems.retire();
    f.fuel_kg=0.;f.mass_kg=0.;f.tanks_kg.fill(0.);f.inertia_kg_m2.fill(0.);
    a.avionics.mounts={};a.avionics.rack=-1;
    a.commands.gear_down=false;
    a.rotation.fill(0.);a.leg_travel.fill(0.);a.strut_travel.fill(0.);
    a.wheel_rate.fill(0.);a.impact_load.fill(0.);f.leg_fraction.fill(0.);
    a.water.contact=false;a.water.displaced=a.water.flooded=0.;
    a.input={};a.task.autopilot=false;
    a.commands.run.fill(false);a.commands.battery=false;
    a.avionics.power_down();
    a.equipment.update(f,{},a.structure,false);
    // Keep the last geographical anchor as a viewpoint. There is no
    // remaining parent rigid body, no live propeller or audio emitter.
    f.north_mps=f.east_mps=f.climb_mps=f.p_rad_s=f.q_rad_s=f.r_rad_s=0.;
    f.tas_mps=f.cas_mps=f.nz=f.mach=f.qbar_pa=0.;
    f.aero_normal_n=f.aero_roll_nm=f.aero_pitch_nm=f.aero_drag_n=f.aero_yaw_nm=0.;
    f.engines={};f.wheels={};
}

bool World::visible_from(int slot,Geo target)const{
    const auto here=slots.at(slot)->geo();
    return relative(here,target).distance()<12000.*visibility(mission,here,target,time()) &&
           !terrain_masked(here,target);
}

void FragmentView::collect(const World& world,int seat,bool director){
    ranges.clear();
    count=0;
    slot=seat;
    tick=world.tick;
    const auto origin=world.slots.at(seat)->geo();
    for(size_t i=0;i<world.wreckage.size();++i){
        const auto& cloud=world.wreckage[i];
        const auto delta=Vec::between(origin,cloud.origin);
        if(delta.squared()>15000.*15000.)continue;
        if(!director && cloud.owner!=seat && !world.visible_from(seat,cloud.origin))continue;
        const int n=std::min(limit-count,int(cloud.shards.size()));
        ranges.push_back({i,delta,n});
        count+=n;
    }
}

int FragmentView::copy(const World& world,float* dst,int capacity)const{
    if(!dst)return count;
    int written=0;
    for(const auto& range:ranges){
        if(written>=capacity)break;
        if(!range.count)continue;
        const int n=std::min(range.count,capacity-written);
        world.wreckage[range.index].write(dst+written*16,range.shift,n);
        written+=n;
    }
    return written;
}

void World::update_wreckage(unsigned previous_serial){
    for(auto& cloud:wreckage){
        if(cloud.serial>previous_serial)continue;
        const auto& initial=at(cloud.owner).initial;
        const auto gust=wind_at(mission,cloud.origin,time());
        cloud.advance(ground,{initial.wind_east_mps+gust.east,gust.up,-initial.wind_north_mps-gust.north},&scenery_);
    }
    std::erase_if(wreckage,[&](const FragmentSet& group){
        if(group.age<96.)return false;
        for(const auto& a:slots)
            if(a->control!=Control::computer && Vec::between(a->geo(),group.origin).squared()<4.e6)return false;
        return true;
    });
}

namespace {
std::vector<Crossing> crossings(const AircraftSlot& a,const AircraftSlot& b,double dt,FrameWorkers* jobs,
                                bool* overlapping=nullptr){
    std::array<std::vector<SkinCell>,2> skins;
    auto build=[&](unsigned i){
        const auto& body=i?b:a;
        skins[i]=collision_skin(body.structure,body.flight,body.systems.state().controls.gear);
    };
    if(jobs && jobs->size())jobs->for_each(2,build);
    else {build(0);build(1);}
    const auto ma=Motion::flight(a.flight),mb=Motion::flight(b.flight);
    auto hits=manifold(ma,skins[0],mb,skins[1],dt,jobs);
    const bool touching=resolve_sliding(hits,ma,skins[0],mb,skins[1],dt);
    if(overlapping)*overlapping=touching;
    return hits;
}

// Clock of the contacts. A 737 on its engine pods sheds two cells of each at
// 1440 Hz, and four at every rate from 2160 to 5760 Hz, with the peak load
// factor within 0.7%. All flight rates but 480 Hz divide it.
constexpr double pressure_hz=2160.;
constexpr double approach_hz=.5*pressure_hz;
constexpr double surface_travel_m=.31;
// Whether a surface comes close enough to need shorter intervals is judged
// over the same time at every step rate. Judged over the step itself, a
// landing was resolved at 120 Hz and passed over at 240 Hz.
constexpr double look_ahead_s=1./120.;
double encounter_rate(const AircraftSlot& a,const AircraftSlot& b,double dt,bool* approaching=nullptr){
    if(a.end==End::shattered || b.end==End::shattered)return 0;
    const auto gap=Vec::between(a.geo(),b.geo());
    const auto relative=a.velocity()-b.velocity();
    const double speed=relative.length();
    const double reach=.74*(std::hypot(a.spec.span_m,a.spec.length_m)+
                            std::hypot(b.spec.span_m,b.spec.length_m))+speed*dt;
    // Before a rapid crossing, the velocities that enter the pressure
    // solve must also resolve the approach. Limit extra integration to
    // converging trajectories that pass within the swept envelopes and
    // within a characteristic braking distance at the combined load
    // scale. No pressure or damage is applied on this prediction.
    if(approaching && a.alive() && b.alive() && speed*dt>surface_travel_m && dt>1./approach_hz){
        const double along=gap.dot(relative)/speed;
        const double acceleration=gravity*(a.spec.limit_g+b.spec.limit_g);
        const double distance=reach+.5*speed*speed/std::max(1.,acceleration);
        *approaching=along>0. && along<=distance && gap.squared()-along*along<=reach*reach;
    }
    if(gap.squared()>reach*reach)return 0;
    if(a.flight.wow && b.flight.wow && speed<.004 &&
       (Motion::flight(a.flight).omega.length()+Motion::flight(b.flight).omega.length())*reach<.004)return 0;
    // Do not cross an entire bulkhead interval between two pressure
    // solves. Project the axial advance of each fuselage onto the other's
    // longitudinal axis and resolve at least twice per common station.
    // Transverse encounters remain bounded by total surface travel.
    const auto axis_a=a.frame().back,axis_b=b.frame().back;
    const auto stations=[&](const AircraftSlot& actor,Vec axis){
        const double dz=std::min({actor.structure.part(Nose).half.z,actor.structure.part(Keel).half.z,
                                  actor.structure.part(Tail).half.z});
        return std::abs(relative.dot(axis))*MaterialGrid::length/std::max(.001,dz);
    };
    const double axial=std::abs(axis_a.dot(axis_b))*std::max(stations(a,axis_a),stations(b,axis_b));
    // Preserve the same pressure time scale across live and legacy clocks.
    return pressure_hz*std::ceil(std::max({1.,speed/(surface_travel_m*pressure_hz),axial/pressure_hz}));
}

// Published rates integrate back to the mass spent in the entire user
// step. Do not multiply the final interval's instantaneous flow by the
// duration of the whole tick, especially when a connection closed in it.
struct StepFlows {
    std::array<double,3> wet{},lost{};
    std::array<double,max_stations> transfer{},leak{};
    Systems::StepMeter supply{};
    void collect(const AircraftSlot& aircraft){
        const auto& systems=aircraft.systems.state();
        supply.collect(systems,fixed_dt);
        for(int i=0;i<3;++i){
            wet[i]+=systems.tanks[i].outflow_kg_s*fixed_dt;
            lost[i]+=systems.controls.leak_kg_s[i]*fixed_dt;
        }
        for(int i=0;i<aircraft.spec.carrier_count();++i){
            const auto& tank=aircraft.avionics.mounts[i];
            transfer[i]+=tank.transfer_kg_s*fixed_dt;
            leak[i]+=tank.leak_kg_s*fixed_dt;
        }
    }
    void publish(AircraftSlot& aircraft,double dt)const{
        if(aircraft.end!=End::shattered)supply.publish(aircraft.systems);
        for(int i=0;i<3;++i)aircraft.systems.report_flow(i,wet[i]/dt,lost[i]/dt);
        for(int i=0;i<aircraft.spec.carrier_count();++i){
            auto& tank=aircraft.avionics.mounts[i];
            tank.transfer_kg_s=transfer[i]/dt;
            tank.leak_kg_s=leak[i]/dt;
        }
    }
};

// The most that one contact passes into a part before the structure gives way,
// less what other contacts in the same interval already took.
double bearing_impulse(const AircraftSlot& actor,int part,Vec pt,double used,const BearingFace& face,
                       const ContactBand& band,Vec approach,Vec n,double radius,double dt){
    const double closing=approach.dot(n);
    const auto& p=actor.structure.part(part);
    const double supported=std::sqrt(std::max(.02,p.integrity()));
    // The material outboard of the contact is accelerated first.
    // The rest can only transmit the attachment force during the
    // available crushing interval, shared by all overlapping faces.
    const bool wing=part>=RootL && part<=WingR;
    const bool rack=pylon(part);
    if(p.detached || p.mass<=0.)return 0.;
    // Several contacts can reach the same material in one
    // subdivision. Do not charge a cell eroded by an earlier one.
    if(face.stock>=0 && actor.structure.volume(part).strain[face.stock]>=1.f)return 0.;
    if(part==Keel || part==Nose || part==Tail){
        // A side impact sweeps a strip through a bulkhead. Its
        // collapsing ligaments and the mass in the swept volume
        // limit the transmitted impulse before either body stops.
        const double slip=(approach-n*closing).length();
        const auto half=p.half;
        const double volume=8.*half.x*half.y*half.z;
        const double density=p.mass/std::max(.001,volume*(1.-actor.structure.missing(part)));
        // Normal travel develops the compressed diameter. Slip
        // sweeps a strip of that width without increasing the yield
        // strength or charging for the time after the faces pass.
        const double incidence=saturate(closing/approach.length());
        const double reach=std::min(2.*radius*incidence,std::sqrt(half.x*half.y));
        // The same projected aspect ratio applies on both
        // bodies. A thin edge cannot load a full circular disk
        // on the opposite bulkhead before turning broadside.
        const double transverse=reach*band.width/radius;
        const double patch=transverse*(std::numbers::pi*reach+2.*slip*dt);
        const double pressure=actor.structure.collapse_pressure(part)+density*closing*closing;
        const double limit=std::min(p.mass*closing,patch*pressure*dt);
        return std::max(0.,limit*std::sqrt(saturate(p.mount))-used);
    }
    const double reach=wing?saturate((std::abs(p.center.x)+p.half.x-std::abs(pt.x))/
                                     (2.*p.half.x)):1.;
    const double affected=p.mass*(wing?.127+.873*reach:1.);
    const double section=actor.spec.dry_mass*gravity*actor.spec.limit_g*
                         (wing?.479:rack?.041:.25);
    const double duration=std::min(dt,2.*p.half.z/closing);
    double budget=(.572*affected*closing+section*duration*1.6)*supported;
    if(face.thickness.squared()>0.){
        // The assembly limit above already accounts for the
        // mobile mass and reactions at the attachment. The
        // contacting ligament has its own upper bound before
        // local yield; it cannot act as a rigid cutting tool.
        const double yield=actor.structure.compaction(part).dense_pa;
        budget=std::min(budget,band.area*yield*duration);
    }
    return std::max(0.,budget-used);
}

struct LocalInterval {
    double saved=fixed_dt;
    explicit LocalInterval(int count){fixed_dt=saved/count;}
    ~LocalInterval(){fixed_dt=saved;}
};
} // namespace

void World::contact(AircraftSlot& a,AircraftSlot& b,FrameWorkers* jobs) {
    if(!encounter_rate(a,b,fixed_dt))return;
    auto body_a=Motion::flight(a.flight),body_b=Motion::flight(b.flight);
    const double h=fixed_dt;
    bool overlapping=false;
    const auto contacts=crossings(a,b,h,jobs,&overlapping);
    // Normal velocity can reverse several times during one tangential
    // pass. Keep the receipt while the surfaces actually overlap. This
    // adds neither a new impulse nor heat on a separating face.
    if(overlapping){
        for(const auto& [id,other]:{std::pair{a.id,b.id},std::pair{b.id,a.id}}){
            for(auto it=history.rbegin();it!=history.rend();++it)
                if(it->name=="collision" && it->actor==id && it->target==other){
                    if(it->contact_until==tick-1)it->contact_until=tick;
                    break;
                }
        }
    }
    if(contacts.empty())return;
    double heat_share=0.,normal_load_distance=0.,slip_share=0.;
    MountReactions supports_a{},supports_b{};
    const auto transfer=[&](FlightEvent& report,AircraftSlot& actor,const Motion& body,int id,
                             Vec point,Vec j,double energy,double radius,int interval,int panel,int stock){
        const Vec momentum=body.basis.body(j);
        const auto& cell=actor.structure.part(id);
        actor.structure.reaction(id,point,momentum);
        const double relative=saturate(1.-cell.mass*body.inverse_mass(point,j.normalized()));
        // Only the fraction invested in differential material motion can
        // drive the beam lattice. The gross translation is already applied.
        // Archard volume k*Fn*s/(3*yield), half the sliding interface
        // charged to each material. Turn it into work using this sheet's
        // own flow stress and ductility, independently of its backing.
        const double sliding=energy*slip_share;
        const double wear=normal_load_distance>0.?std::min(sliding,
            .001*normal_load_distance*section_material(actor.spec,id).work_strain()/6.):0.;
        const double heat=std::min(energy*heat_share,sliding-wear);
        const double mechanical=std::max(0.,energy-heat-wear);
        const double available=std::sqrt(2.*mechanical*cell.mass*.264);
        const double before=cell.opened_m2;
        if(heat>0. || wear>0.)actor.structure.abrade(id,point,radius,wear,heat);
        actor.structure.crush(id,point,momentum.normalized()*std::min(j.length()*relative,available),
                               radius,mechanical,interval,panel,stock);
        report.friction_heat_j+=heat;
        report.sliding_j+=sliding;
        report.wear_j+=wear;
        ++report.contact_patches;
        report.account(id,energy,std::max(0.,cell.opened_m2-before));
        actor.absorb(id,point,momentum,mechanical);
        actor.contact_energy+=heat+wear;
        actor.contact_work[id]+=heat+wear;
        // Record the requested bearing load before a broken payload can
        // unload the supporting truss. Use the same lug and lever-arm law
        // as runway contact. The rigid pair already exchanged this impulse.
        if(pylon(id)){
            auto& supports=(&actor==&a?supports_a:supports_b);
            actor.structure.contact_limit(id,point,momentum/h,supports[id],
                                          body.inverse_mass(point,j.normalized()),h,true);
        }
        if(actor.alive())actor.dynamics.impulse(point,momentum);
        auto& f=actor.flight;
        f.east_mps=body.velocity.x;f.climb_mps=body.velocity.y;f.north_mps=-body.velocity.z;
        f.p_rad_s=-body.omega.z;f.r_rad_s=-body.omega.y;f.q_rad_s=body.omega.x;
    };
    std::optional<Crossing> first;
    Geo point{};
    FlightEvent report_a,report_b;
    double entry_speed=0.;
    std::array<double,part_count> used_a{},used_b{};
    for(const auto& hit:contacts) {
        if(hit.fraction>1.)continue;
        const auto n=hit.normal;
        const auto approach=body_a.point_velocity(hit.arm_a)-body_b.point_velocity(hit.arm_b);
        const double closing=approach.dot(n);
        const bool loaded=hit.fraction==0. && hit.depth>1.e-7 && closing>=-1.e-8 && closing<=.005;
        if(closing<=.005 && !loaded)continue;
        const auto ha=a.structure.part(hit.id_a).half,hb=b.structure.part(hit.id_b).half;
        const auto axis=approach.normalized();
        // Compression across aligned bulkheads engages their common
        // cross section. An oblique cut sweeps only a narrow strip.
        const double alignment=std::abs(axis.dot(body_a.basis.back)*axis.dot(body_b.basis.back));
        const double overlap=std::max(0.,std::min(ha.x,hb.x)*std::min(ha.y,hb.y));
        const double radius=std::max(.118+.062*std::min(ha.length(),hb.length()),
            std::sqrt(overlap)*alignment*alignment*std::abs(axis.dot(n)));
        const double dt=std::min(h*(1.-hit.fraction),hit.duration_s);
        const auto band=contact_band(hit,approach,radius,dt);
        const bool sheet=hit.face_a.thickness.squared()>0. || hit.face_b.thickness.squared()>0.;
        const double crush_radius=sheet?band.radius:radius;
        const auto limit_impulse=[&](const AircraftSlot& actor,int part,Vec pt,double used,const BearingFace& face){
            return bearing_impulse(actor,part,pt,used,face,band,approach,n,radius,dt);
        };
        const double max_j=loaded?0.:std::min(limit_impulse(a,hit.id_a,hit.arm_a,used_a[hit.id_a],hit.face_a),
                                    limit_impulse(b,hit.id_b,hit.arm_b,used_b[hit.id_b],hit.face_b));
        const auto v_start=body_a.velocity;
        const auto law_a=a.structure.compaction(hit.id_a),law_b=b.structure.compaction(hit.id_b);
        const auto impulse=loaded?slide_impulse(body_a,body_b,hit,.306,radius,law_a,law_b,dt):
            exchange_impulse(body_a,body_b,hit,.11/(1.+.037*closing),.306,max_j);
        if(impulse.squared()<1.e-7)continue;
        used_a[hit.id_a]+=impulse.length();
        used_b[hit.id_b]+=impulse.length();
        const auto after=body_a.point_velocity(hit.arm_a)-body_b.point_velocity(hit.arm_b);
        Patch measurement;
        measurement.impulse=impulse;
        measurement.penetration=hit.depth;
        const Compaction law{std::min(law_a.plateau_pa,law_b.plateau_pa),
                              std::min(law_a.dense_pa,law_b.dense_pa),
                              .5*(law_a.stroke_fraction+law_b.stroke_fraction)};
        measurement.measure(-approach,-after,n,law,crush_radius,dt);
        const double dissipated=measurement.dissipated;
        // Archard wear and flash heating describe two surfaces still
        // sliding over one another. Once normal work yields either sheet,
        // the moving edge is ploughing through material. In that regime
        // the crush solver already charges for shear and its local heat.
        const auto elastic_limit=[&](const AircraftSlot& actor,int id){
            const auto& face=actor.structure.part(id);
            const auto h=face.half;
            const auto metal=section_material(actor.spec,id);
            const double area=8.*(h.x*h.y+h.y*h.z+h.z*h.x);
            const double stock=std::min(face.mass*.12/std::max(1.e-8,area),metal.density*.0024);
            return .5*stock*metal.yield*metal.yield/(metal.young*metal.density);
        };
        // The sheet under the contact adds up the work of every interval that
        // it spends there. The work of a single one is smaller on a finer clock.
        const double pressed=std::max(0.,dissipated-measurement.slide_j)/(std::numbers::pi*crush_radius*crush_radius);
        const auto yields=[&](AircraftSlot& actor,int id){
            return actor.bearing_work[id].press(pressed,measurement.slide_mps,crush_radius,dt,h)>elastic_limit(actor,id);
        };
        const bool first_yields=yields(a,hit.id_a),second_yields=yields(b,hit.id_b);
        const bool rubbing=!first_yields && !second_yields;
        heat_share=rubbing && dissipated>0.?measurement.friction_heat_j/dissipated:0.;
        slip_share=dissipated>0.?measurement.slide_j/dissipated:0.;
        normal_load_distance=rubbing?std::max(0.,impulse.dot(n))*measurement.slide_mps:0.;
        // Both faces see the same traction and footprint. Approximate
        // plastic compliance by the reciprocal local collapse pressure.
        // Rigid translation and rotation already enter exchange_impulse.
        const double pa=std::max(1.,a.structure.collapse_pressure(hit.id_a));
        const double pb=std::max(1.,b.structure.collapse_pressure(hit.id_b));
        const double left=dissipated*pb/(pa+pb);
        const double right=dissipated-left;
        transfer(report_a,a,body_a,hit.id_a,hit.arm_a,-impulse,left,crush_radius,hit.interval_a,hit.panel_a,hit.face_a.stock);
        transfer(report_b,b,body_b,hit.id_b,hit.arm_b,impulse,right,crush_radius,hit.interval_b,hit.panel_b,hit.face_b.stock);
        if(!first){
            point=(body_a.basis.world(hit.arm_a)+v_start*(hit.fraction*h)).added_to(body_a.pos);
            first=hit;entry_speed=std::max(0.,closing);
        }
    }
    if(!first)return;
    // Pair by participants and retain the first physical stamp. Repeated
    // pressure subdivisions do not manufacture additional collision sounds.
    const auto publish=[&](AircraftSlot& actor,int other,int part,const FlightEvent& report){
        auto prior=std::find_if(history.rbegin(),history.rend(),[&](const FlightEvent& e){
            return e.name=="collision" && e.actor==actor.id && e.target==other;
        });
        if(prior==history.rend() || prior->contact_until!=tick){
            record("collision",actor,other,part,entry_speed,Weapon::none,point,first->fraction);
            prior=history.rbegin();
        }
        prior->contact_until=tick;
        prior->value=std::max(prior->value,entry_speed);
        prior->friction_heat_j+=report.friction_heat_j;
        prior->wear_j+=report.wear_j;
        prior->sliding_j+=report.sliding_j;
        prior->contact_patches+=report.contact_patches;
        for(const auto& patch:report.received)prior->account(patch.part,patch.work,patch.opening);
    };
    publish(a,b.id,first->id_a,report_a);
    publish(b,a.id,first->id_b,report_b);
    a.last_collision=b.last_collision=tick;
}

void World::static_contact(AircraftSlot& a,FrameWorkers* jobs){
    auto& f=a.flight;
    if(a.end==End::shattered || f.agl_m>535. || (!a.alive() && f.wow && a.velocity().squared()<.09))return;
    const double search=std::hypot(a.spec.span_m,a.spec.length_m)*.751+a.velocity().length()*fixed_dt+.57;
    scenery_.nearby(a.geo(),search,obstacles_,false);
    if(obstacles_.empty())return;
    auto body=Motion::flight(f);
    const Motion fixed{a.geo(),Frame(0,0,0),{},{},{1.e30,1.e30,1.e30},1.e30};
    const auto cells=collision_skin(a.structure,f,a.systems.state().controls.gear);
    const auto hits=manifold(body,cells,fixed,obstacles_,fixed_dt,jobs);
    if(hits.empty())return;
    std::array<double,part_count> budget{};
    for(const auto& h:hits){
        const auto v=body.point_velocity(h.arm_a);
        const double closing=v.dot(h.normal);
        if(closing<=.01)continue;
        auto obstacle=fixed;
        const auto& member=a.structure.part(h.id_a);
        const bool sheet=h.interval_a>=0;
        const bool support=h.id_a==Keel || h.id_a==Tail || h.id_a==Nose;
        const bool pole=h.id_b==int(SolidKind::light)||h.id_b==int(SolidKind::rail)||h.id_b==int(SolidKind::sign)||h.id_b==int(SolidKind::rail_post);
        const double span=sheet?saturate((std::abs(member.center.x)+member.half.x-std::abs(h.arm_a.x))/
                                              (2.*member.half.x)):1.;
        const double mass=support?f.mass_kg:member.mass*(.108+.792*span);
        const double cap=mass*(closing+3.)*(pole?.176:1.12);
        const double available=std::max(0.,cap-budget[h.id_a]);
        const Vec j=-exchange_impulse(body,obstacle,h,.043,.294,available);
        if(j.squared()<.00001)continue;
        budget[h.id_a]+=j.length();
        const Vec local=body.basis.body(j);
        a.structure.reaction(h.id_a,h.arm_a,local);
        const double work=std::max(0.,-.5*j.dot(v+body.point_velocity(h.arm_a)));
        const double limit=std::sqrt(.417*work*member.mass);
        const double previous_opening=member.opened_m2;
        a.structure.crush(h.id_a,h.arm_a,local.normalized()*std::min(local.length(),limit),
            sheet?.116+.226*span:.164+.14*member.half.length(),work,h.interval_a,h.panel_a);
        if(a.alive())a.dynamics.impulse(h.arm_a,local);
        a.absorb(h.id_a,h.arm_a,local,work);
        if(since(a.last_collision,.06)) {
            const bool bridge=h.id_b==int(SolidKind::deck) || h.id_b==int(SolidKind::pier) || h.id_b==int(SolidKind::rail);
            record(h.id_b>=int(SolidKind::track)?"railway":bridge?"bridge":"structure",a,-1,h.id_a,closing,Weapon::none,body.basis.world(h.arm_a).added_to(a.geo()),h.fraction);
            history.back().account(h.id_a,work,std::max(0.,member.opened_m2-previous_opening));
            a.last_collision=tick;
        }
    }
    f.east_mps=body.velocity.x;f.climb_mps=body.velocity.y;f.north_mps=-body.velocity.z;
    f.q_rad_s=body.omega.x;f.r_rad_s=-body.omega.y;f.p_rad_s=-body.omega.z;
}

// Whether the aircraft comes near enough within this time to touch a sign, a
// light or a wind cone. Far fewer pass the box than the sphere, and only the
// skin itself settles a wing that goes over a row of lights.
bool World::meets_fitting(const AircraftSlot& a,double seconds){
    const auto& f=a.flight;
    const double size=.5*std::hypot(a.spec.span_m,a.spec.length_m);
    near_.clear();
    if(a.end==End::shattered || f.agl_m>size+40. || a.water_contact)return false;
    const auto body=Motion::flight(f);
    const double speed=body.velocity.length(),spin=body.omega.length();
    fittings.near(a.geo(),size+(speed+spin*size)*seconds+1.,near_);
    if(near_.empty())return false;
    std::vector<SkinCell> skin;
    for(const int id:near_)for(const auto& p:fittings.active.at(id).pieces){
        const double rate=(body.velocity-p.body.velocity).length()+spin*size+p.body.omega.length()*p.half.length();
        if(rate<.02)continue;
        const double travel=rate*seconds+.02;
        for(const auto& cell:p.cells){
            const Vec q=body.basis.body(Vec::between(a.geo(),p.body.pos)+p.body.basis.world(cell.bounds.center));
            const double r=cell.bounds.half.length()+travel;
            if(std::abs(q.x)>.5*a.spec.span_m+r || std::abs(q.z)>.75*a.spec.length_m+r)continue;
            if(skin.empty())skin=collision_skin(a.structure,f,a.systems.state().controls.gear);
            for(const auto& own:skin){
                const Vec d=q-own.bounds.center,h=own.bounds.half;
                if(Vec{std::max(0.,std::abs(d.x)-h.x),std::max(0.,std::abs(d.y)-h.y),std::max(0.,std::abs(d.z)-h.z)}.squared()<r*r)return true;
            }
        }
    }
    return false;
}

// Supports that are made to give way. Both sides move, and the impulse is the
// same on both. What the aircraft feels ends when the support has parted and
// what stood on it has its speed.
void World::fitting_contact(AircraftSlot& a,FrameWorkers* jobs){
    if(!meets_fitting(a,fixed_dt))return;
    auto& f=a.flight;
    auto body=Motion::flight(f);
    const auto skin=collision_skin(a.structure,f,a.systems.state().controls.gear);
    std::array<double,part_count> used{};
    const auto radius=[&](const Fitting::Blow& blow){
        return std::clamp(blow.across,.05,.118+.062*a.structure.part(blow.hit.id_a).half.length());
    };
    for(const int id:near_){
        auto& item=fittings.active.at(id);
        const bool fresh=!item.disturbed;
        Fitting::Receiver receiver;
        receiver.jobs=jobs;
        receiver.limit=[&](const Fitting::Blow& blow){
            const auto& hit=blow.hit;
            const double r=radius(blow);
            return bearing_impulse(a,hit.id_a,hit.arm_a,used[hit.id_a],hit.face_a,
                contact_band(hit,blow.approach,r,blow.seconds),blow.approach,hit.normal,r,blow.seconds);
        };
        receiver.yield=[&](const Fitting::Blow& blow){return a.structure.collapse_pressure(blow.hit.id_a);};
        receiver.take=[&](const Fitting::Blow& blow){
            const auto& hit=blow.hit;
            const auto& member=a.structure.part(hit.id_a);
            used[hit.id_a]+=blow.impulse.length();
            const Vec local=body.basis.body(blow.impulse);
            const double opening=member.opened_m2;
            a.structure.reaction(hit.id_a,hit.arm_a,local);
            a.structure.crush(hit.id_a,hit.arm_a,local.normalized()*std::min(local.length(),std::sqrt(.528*blow.share*member.mass)),
                              radius(blow),blow.share,hit.interval_a,hit.panel_a,hit.face_a.stock);
            if(a.alive())a.dynamics.impulse(hit.arm_a,local);
            a.absorb(hit.id_a,hit.arm_a,local,blow.share);
            if(since(a.last_fitting,.06)){
                record("fitting",a,-1,hit.id_a,blow.closing,Weapon::none,body.basis.world(hit.arm_a).added_to(a.geo()),hit.fraction);
                a.last_fitting=tick;
            }
            for(auto e=history.rbegin();e!=history.rend();++e)if(e->name=="fitting" && e->actor==a.id){
                if(!since(e->tick,.12))e->account(hit.id_a,blow.share,std::max(0.,member.opened_m2-opening));
                break;
            }
        };
        if(item.strike(body,skin,fixed_dt,receiver) && fresh && item.kind==Fitting::Kind::board)scenery_.fell(item.foot);
    }
    f.east_mps=body.velocity.x;f.climb_mps=body.velocity.y;f.north_mps=-body.velocity.z;
    f.q_rad_s=body.omega.x;f.r_rad_s=-body.omega.y;f.p_rad_s=-body.omega.z;
}

// Loose parts knock over what stands in their way, too.
void World::strike_fittings(Debris& d,Motion& body){
    const double size=d.half.length();
    fittings.near(d.pos,size+body.velocity.length()*fixed_dt+.1,near_);
    if(near_.empty())return;
    std::vector<SkinCell> box(1);
    for(int i=0;i<8;++i)box[0].point[i]=d.contact_corner(i);
    box[0].fit(std::max(0,d.part));
    const int count=std::clamp(int(std::ceil(fixed_dt*pressure_hz-1.e-9)),1,48);
    const double h=fixed_dt/count;
    const auto around=surroundings();
    Motion moved=body;
    bool any=false;
    for(int i=0;i<count;++i){
        for(const int id:near_){
            auto& item=fittings.active.at(id);
            const bool fresh=!item.disturbed;
            if(item.strike(moved,box,h)){
                any=true;
                if(fresh && item.kind==Fitting::Kind::board)scenery_.fell(item.foot);
            }
            // Another body may have taken it through this step already.
            if(item.ahead<fixed_dt-.5*h)item.hasten(h,around);
        }
        moved.integrate(h);
    }
    if(any){body.velocity=moved.velocity;body.omega=moved.omega;}
}

Fitting::Surroundings World::surroundings(){
    return {[this](Geo p){return Floor::sample(ground,p);},[this](Geo p){
        const auto air=air_at(mission,p,time(),ground.surface(p.lat,p.lon));
        return std::pair{air.wind,air.density};
    }};
}

// What was struck moves on with the one who struck it, and only as far as the
// step of the world goes.
void World::hasten_fittings(){
    fittings.advance(fixed_dt,surroundings(),true);
}

void World::update_fittings(){
    fittings.advance(fixed_dt,surroundings());
}

void World::update_objectives() {
    const auto& p=*slots.front();
    if(objective!=0)return;
    if(!mission.participants.empty() && air_encounter(mission.scenario)){
        // A camera anchor does not occupy a separate pilot seat. Losing
        // slot zero does not retire the rest of the observed formation.
        const AircraftSlot* present[2]{};
        for(const auto& slot:slots)if(slot->alive() && !slot->escape.launched && !present[slot->team])
            present[slot->team]=slot.get();
        if(!present[0])objective=-1;
        else if(!present[1]){
            objective=1;
            record("complete",*present[0]);
        }
        return;
    }
    if(!p.alive()||p.escape.launched){objective=-1;return;}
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
    case Scenario::bvr: case Scenario::formation_bvr: case Scenario::acm:
        if(std::none_of(slots.begin(),slots.end(),[](const auto& obj){return obj->team==1 && obj->alive();}))objective=1;
        break;
    case Scenario::damage: if(p.task.landed)objective=1; break;
    default:break;
    }
    if(objective==1)record("complete",p);
}

// Every wing leaves its wake, then every airframe reads the air the others
// have set in motion. All of them stand at the start of the step, so the order
// of the slots does not matter.
void World::stir_air(){
    if(!mission.wing_wakes)return;
    wake_clock_+=fixed_dt;
    if(wing_wakes.size()!=slots.size())wing_wakes.resize(slots.size());
    if(!wake_anchor_)wake_anchor_=slots.front()->geo();
    const double dissipation=eddy_dissipation(mission.weather);
    for(size_t i=0;i<slots.size();++i){
        auto& a=*slots[i];const auto& f=a.flight;
        const Vec velocity=a.velocity();
        // The air without the wake, as the last step met it.
        Vec wind{a.initial.wind_east_mps,0.,-a.initial.wind_north_mps};
        if(a.air_sample)wind+=a.air_sample->velocity()-a.wake_air.centre;
        const double speed=(velocity-wind).length();
        if(a.end==End::shattered || a.water_contact || speed<20.)wing_wakes[i].drift(wake_clock_);
        else{
            const auto body=a.frame();
            wing_wakes[i].advance(wake_clock_,{Vec::between(*wake_anchor_,a.geo()),body.right,body.up,
                f.aero_normal_n,speed,2.*f.qbar_pa/std::max(1.,f.tas_mps*f.tas_mps),a.spec.span_m,f.agl_m},wind,dissipation);
        }
        a.circulation=wing_wakes[i].circulation();
    }
    for(size_t i=0;i<slots.size();++i){
        auto& a=*slots[i];
        a.wake_air={};
        if(a.end==End::shattered || a.water_contact)continue;
        const Vec at=Vec::between(*wake_anchor_,a.geo());
        wake_pieces_.clear();
        // The flight model already holds the field of its own wing.
        constexpr double own=2.;
        for(size_t k=0;k<slots.size();++k)wing_wakes[k].near(wake_clock_,at,k==i?own:0.,wake_pieces_);
        a.wake_air=wake_across(wake_pieces_,at,a.frame(),a.spec.span_m,a.spec.length_m);
    }
}

void World::airframe_step(bool interacting,FrameJobs<max_frame_workers>* jobs){
    wake.advance(fixed_dt,ground);
    stir_air();
    for(auto& actor:slots){
        if(actor->end==End::shattered)continue;
        actor->crush_joules*=std::exp(-fixed_dt/.161);
        actor->worst_patch*=std::exp(-fixed_dt/.161);
        for(auto& sum:actor->contact_work)sum*=std::exp(-fixed_dt/.113);
    }
    if(interacting)for(unsigned i=0;i<slots.size();++i)
        for(unsigned j=i+1;j<slots.size();++j)contact(*slots[i],*slots[j],jobs);
    for(auto& actor:slots)for(auto& sheet:actor->bearing_work)sheet.close(fixed_dt);
    for(auto& actor:slots)static_contact(*actor,jobs);
    // A support that gives way takes shorter steps than flight does. Whoever
    // comes near one takes them alone, and so does the load that runs through
    // the airframe afterwards. Everyone else keeps the step of the world.
    int close=0;
    for(auto& actor:slots){
        auto& a=*actor;
        const double rate=meets_fitting(a,std::max(fixed_dt,look_ahead_s))?pressure_hz:
            a.last_fitting>=0 && !since(a.last_fitting,1.) && a.end!=End::shattered && fixed_dt>1./480. &&
            a.structure.transient_load()?approach_hz:0.;
        a.divided=std::clamp(int(std::ceil(fixed_dt*rate-1.e-9)),0,48);
        close=std::max(close,a.divided);
    }
    // Contacts, shared scenery and commands have settled. Each slot owns
    // its flight model, controls, fluid inventory and material. Terrain
    // locks the page cache only while sampling. Keep the time step fixed
    // until the join and publish transfers and events in slot order below.
    const bool parallel=jobs && jobs->size() &&
        std::count_if(slots.begin(),slots.end(),[](const auto& actor){return actor->end!=End::shattered && !actor->divided;})>1;
    if(pending_.size()!=slots.size())pending_.resize(slots.size());
    auto prepare=[&](unsigned index){
        auto& a=*slots[index];
        auto& p=pending_[index];
        for(int i=0;i<part_count;++i)p.fires[i]=a.structure.part(i).fire;
        p.masks=a.cabin.released;
        p.failed=false;
        p.loose=!a.alive();
        if(a.end==End::shattered)return;
        p.previous=a.flight;
        p.contact_work=a.contact_energy;
        const double reach=.5*std::max(a.spec.length_m,a.spec.span_m)+3.;
        if(a.flight.agl_m<2.*reach+10.)a.water.sea.cover(mission,ground,a.geo(),reach,time());
        else a.water.sea.leave();
        if(p.loose){
            a.advance_free_body(ground,mission);
            a.resolve_free_body();
            return;
        }
        a.commands.stores_kg=a.avionics.weight();
        try {a.steer(mission,ground);}
        catch(const std::exception&){p.failed=true;}
    };
    if(parallel){
        // A loose body can take several contact substeps while a flying
        // aircraft needs just one solve. Start these jobs first so they
        // overlap the others. Publish in slot order as before.
        std::array<unsigned,max_frame_workers+1> order;
        const auto count=unsigned(slots.size());
        if(count<=order.size() && std::any_of(slots.begin(),slots.end(),
                [](const auto& a){return !a->alive() || a->divided;})){
            unsigned active=0;
            for(unsigned i=0;i<count;++i){
                if(slots[i]->end==End::shattered)prepare(i); // snapshot only, no solver
                else if(!slots[i]->alive() && !slots[i]->divided)order[active++]=i;
            }
            for(unsigned i=0;i<count;++i)if(slots[i]->alive() && !slots[i]->divided)order[active++]=i;
            jobs->for_each(active,[&](unsigned i){prepare(order[i]);});
        }else jobs->for_each(count,[&](unsigned i){if(!slots[i]->divided)prepare(i);});
    }
    const auto advance=[&](unsigned index){
        auto& a=slots[index];
        const auto& p=pending_[index];
        const auto& before=p.fires;
        const bool masks=p.masks;
        advance_actor(*a,p);
        if(!masks && a->cabin.released)record("cabin_masks",*a,-1,Keel,a->cabin.pressure_pa);
        for(int i=0;i<part_count;i++){
            const auto& p=a->structure.part(i);
            const double kg=a->structure.discharge(i);
            if(kg>0. && !a->water_contact && a->end!=End::shattered){
                const auto arm=p.breached?p.breach:p.center;
                const auto site=a->frame().world(arm).added_to(a->geo());
                const auto air=air_at(mission,site,time(),a->initial.ground_m);
                wake.release(a->id,i,0,site,Motion::flight(a->flight).point_velocity(arm),air.wind,air.density,
                    kg,std::max(p.heat,p.fire),std::max(p.vent_area,p.opened_m2));
            }
            if(p.fire>=.04 && before[i]<.04 && !p.detached){
                const auto location=a->frame().world(p.breached?p.breach:p.center).added_to(a->geo());
                record("fire",*a,-1,i,p.fire,Weapon::none,location,1.);
                if(p.flash_kg>0. && !a->water_contact){
                    record("fuel_flash",*a,-1,i,p.flash_kg,Weapon::none,location,1.);
                    history.back().source_energy=p.flash_kg*jet_fuel_heat_j_kg;
                }
            }
        }
    };
    for(unsigned index=0;index<slots.size();++index){
        if(slots[index]->divided)continue;
        if(!parallel)prepare(index);
        advance(index);
    }
    if(close){
        // Those beside the same support share its clock.
        std::vector<StepFlows> flow(slots.size());
        const double whole=fixed_dt;
        {
            LocalInterval local(close);
            for(int i=0;i<close;++i){
                const auto first_sequence=event_sequence;
                for(unsigned k=0;k<slots.size();++k)if(slots[k]->divided){
                    fitting_contact(*slots[k],jobs);
                    prepare(k);
                    advance(k);
                    flow[k].collect(*slots[k]);
                }
                hasten_fittings();
                for(auto e=history.rbegin();e!=history.rend() && e->sequence>first_sequence;++e)
                    e->fraction=(i+e->fraction)/close;
            }
        }
        if(close>1)for(unsigned k=0;k<slots.size();++k)if(slots[k]->divided)flow[k].publish(*slots[k],whole);
    }
    for(auto& a:slots)if(a->escape.phase!=EscapePhase::seated || a->escape.presses)advance_escape(*a);
    // The tank network and either JSBSim or the residual integrator
    // have already accounted for this mass. Observe the outflow here.
    for(auto& owned:slots){
        auto& a=*owned;
        if(a.end==End::shattered)continue;
        a.nz_high=std::max(a.nz_high,a.flight.nz);
        a.nz_low=std::min(a.nz_low,a.flight.nz);
        for(int i=0;i<3;++i){
            const auto& tank=a.systems.state().tanks[i];
            const double mass=tank.outflow_kg_s*fixed_dt;
            const bool onset=!a.venting[i] && mass>0.;
            a.venting[i]=mass>0.;
            if(mass<=0.)continue;
            const int id=a.structure.leak_carrier(i,tank.exit_point);
            const auto& section=a.structure.part(id);
            if(section.detached)continue;
            auto site=a.frame().world(a.structure.material_point(id,tank.exit_point)).added_to(a.geo());
            if(onset)record("spill",a,-1,id,mass,Weapon::none,site,1.);
            // Liquid which already burned or left as airborne mist cannot
            // be counted a second time as fuel on the ground.
            if(a.water_contact || a.end!=End::wreck || section.fire<=.0 || section.runoff_kg<=0.)continue;
            const auto floor=Floor::sample(ground,site);
            if(floor.water || site.alt-floor.elevation>2.*section.half.length())continue;
            site.alt=floor.elevation+.19;
            // Accumulate at the actual wet site, leaving a new trace when
            // the source moves out of the burning patch.
            auto it=std::find_if(wreckage.rbegin(),wreckage.rend(),[&](const auto& pool){
                return pool.serial==a.pool_serial[i] && !pool.marks.empty() &&
                    Vec::between(site,pool.origin).length()<=pool.marks.front().radius();
            });
            if(it==wreckage.rend()){
                auto& pool=wreckage.emplace_back();
                pool.owner=a.id;pool.origin=site;
                a.pool_serial[i]=pool.serial=++serial;
                pool.marks.emplace_back();
                it=wreckage.rbegin();
            }
            auto& mark=it->marks.front();
            const auto runoff=std::min(mass,section.runoff_kg);
            it->fuel+=runoff;
            mark.last=it->age;
            mark.hot_mass+=runoff*section.fire;
        }
    }
}

void World::advance_interval(FrameJobs<max_frame_workers>* jobs,bool last){
    // Material is published at the parent's integrated pose. Advancing
    // brand-new pieces again would give them an extra step of travel.
    const unsigned previous_serial=serial;
    const double duration=fixed_dt;
    for(auto& actor:slots){
        if(actor->end==End::shattered)continue;
        actor->previous_position=actor->geo();
        actor->previous_basis=actor->frame();
    }
    int intervals=1;
    double pair_rate=0.;
    bool interacting=false;
    const auto pairs=slots.size()*slots.size();
    if(encounters_.size()!=pairs)encounters_.assign(pairs,0);
    for(unsigned i=0;i<slots.size();++i)for(unsigned j=i+1;j<slots.size();++j){
        const auto& a=*slots[i];
        const auto& b=*slots[j];
        bool approaching=false;
        const double rate=encounter_rate(a,b,duration,&approaching);
        auto& active=encounters_[i*slots.size()+j];
        // Only a real sweep starts an encounter. Once a sheet is pierced,
        // retain the common clock across the gap to the next frame or
        // spar until the bodies separate. A predicted approach alone
        // never opens a pressure contact.
        if(!rate)active=0;
        else if(!active)active=!crossings(a,b,duration,jobs).empty();
        if(active){
            interacting=true;
            pair_rate=std::max(pair_rate,rate);
        }else if(approaching)pair_rate=std::max(pair_rate,approach_hz);
    }
    // Do not return to a coarse packet while the transmitted load
    // is still propagating inside either body. The reaction can
    // outlast the overlap between their external surfaces.
    if(duration>1./480. && std::any_of(slots.begin(),slots.end(),[](const auto& item){
            return item->end!=End::shattered && item->last_collision>=0 && item->structure.transient_load();
        }))
        pair_rate=std::max(pair_rate,approach_hz);
    const int requested=int(std::ceil(duration*pair_rate-1.e-9));
    intervals=std::clamp(requested,1,48);
    // During compaction, motion is integrated at the contact points.
    // Resolve connectivity and the change of mass centre on that same
    // time scale, before a large spinning section can leave as one batch.
    for(const auto& item:slots){
        // An old, coarse tick can span the initial pressure pulse. Refine
        // a landing when its swept travel exceeds one eighth of nominal
        // strut compression, or a single leg carries more than total weight.
        // Resting on the tyres by itself does not trigger extra motion steps.
        if(hz<480 && item->alive() && item->flight.agl_m<item->spec.length_m &&
           rolling_support(*item,{0.,1.,0.})){
            const auto& f=item->flight;
            const auto& spec=item->spec;
            const double extent=.5*std::max(spec.span_m,spec.length_m);
            const double travel=std::max(duration,look_ahead_s)*(std::abs(f.climb_mps)+extent*Motion::flight(f).omega.length());
            const bool crossing=travel>.125*spec.reference_compression_m &&
                f.agl_m+lowest_tyre(spec,item->frame())<=travel+spec.reference_compression_m;
            if(crossing || f.strut_overload())
                intervals=std::max(intervals,int(std::ceil(480.*duration-1.e-9)));
        }
        // Resolve the final unsupported approach to a hard surface on
        // the contact clock. A rotating wing can travel much farther
        // than the CG. The immersion solver instead integrates pressure
        // over displacement and needs the surface travel bound alone.
        // So does a hull without a crew or without wings, whose first touch
        // comes before any contact is on record.
        if(item->flight.agl_m<item->spec.length_m &&
           !rolling_support(*item,{0.,1.,0.})){
            const double radius=.5*std::hypot(item->spec.length_m,item->spec.span_m);
            const auto body=Motion::flight(item->flight);
            const double rotation=body.omega.length()*radius;
            const double ahead=std::max(duration,look_ahead_s);
            const double travel=ahead*(body.velocity.length()+rotation);
            const double descent=ahead*(rotation-body.velocity.y);
            if(item->flight.agl_m<=radius+travel &&
               (travel>surface_travel_m || descent>.125*item->spec.reference_compression_m)){
                const double samples=duration*(Floor::sample(ground,item->geo()).water?
                    travel/(ahead*surface_travel_m):pressure_hz);
                intervals=std::max(intervals,std::clamp(int(std::ceil(samples-1.e-9)),1,24));
            }
        }
        if(item->end!=End::wreck || !item->flight.wow)continue;
        const auto body=Motion::flight(item->flight);
        const auto size=item->structure.part(Keel).half;
        const auto distance=std::min({size.x/MaterialGrid::across,size.y/MaterialGrid::across,
                                      size.z/MaterialGrid::length});
        const auto speed=body.velocity.length()+body.omega.length()*size.length();
        const auto scale=std::max(1.,std::ceil(speed/(pressure_hz*std::max(.01,distance))));
        intervals=std::max(intervals,std::clamp(int(std::ceil(duration*pressure_hz*scale-1.e-9)),1,24));
    }
    intervals*=std::max(1,divisions);
    // A short input interval can already fit a pressure step. One
    // interval still needs its sweep when a crossing is active.
    if(intervals==1)airframe_step(interacting,jobs);
    else{
        // Rebuild each material patch only after its kinematics, pressure
        // work, damage and loads have advanced by the same duration. A
        // predicted body must never run ahead of a frozen material grid.
        std::vector<StepFlows> flow(slots.size());
        LocalInterval local(intervals);
        // Equal parts of the enclosing step have the smallest first-order
        // error for their number. Inputs cut a step unevenly and the flight
        // model allows for that, but less well when one part is a sliver:
        // 1/720 s and the remainder at 660 Hz put a climbing 737 off by
        // 5 mm in 0.9 s, equal parts by half a millimetre.
        for(int i=0;i<intervals;++i){
            const auto first_sequence=event_sequence;
            const auto existing=serial;
            airframe_step(true,jobs);
            for(size_t k=0;k<slots.size();++k)flow[k].collect(*slots[k]);
            update_debris(existing);
            update_wreckage(existing);
            update_fittings();
            for(auto e=history.rbegin();e!=history.rend() && e->sequence>first_sequence;++e)
                e->fraction=(i+e->fraction)/intervals;
        }
        for(size_t k=0;k<slots.size();++k)flow[k].publish(*slots[k],duration);
    }
    if(last && !charge_.empty())weather_step();
    for(auto& a:slots)if(a->alive())avionics(*a);
    update_objects();
    if(intervals==1){
        update_debris(previous_serial);
        update_wreckage(previous_serial);
        update_fittings();
    }
    fittings.forget();
}

void World::step(FrameJobs<max_frame_workers>* jobs){
    set_physics_hz(hz);
    if (tick%std::max(1,hz/10)==0)for(auto& a:slots)if(a->alive())sense(*a);
    if (tick%std::max(1,hz/20)==0)for(auto& a:slots)if(a->alive() && a->control==Control::computer && mission.test.kind==TestConditions::Kind::off)decide(*a);
    for(auto& actor:slots)if(actor->end!=End::shattered){
        actor->contact_energy=0.;
        actor->nz_high=-std::numeric_limits<double>::infinity();
        actor->nz_low=std::numeric_limits<double>::infinity();
        actor->surface_work.peak_j=0.;
        actor->entry_velocity=actor->velocity();
    }
    if(buttons_.empty())advance_interval(jobs,true);
    else{
        // Complete each piece of elapsed time under its own commands.
        // Shared packet boundaries do not create extra sensor samples,
        // reset flow totals or advance a freshly released part twice.
        std::vector<Button> pending;
        pending.swap(buttons_);
        std::stable_sort(pending.begin(),pending.end(),[](const auto& a,const auto& b){
            return a.fraction<b.fraction;
        });
        std::vector<StepFlows> totals(slots.size());
        struct Reset {double& phase;~Reset(){phase=0.;}} reset{input_phase_};
        const auto advance_to=[&](double end){
            const auto span=end-input_phase_;
            if(span<=0.)return;
            const auto first=event_sequence;
            LocalInterval guard(1);
            fixed_dt=span*step_dt;
            advance_interval(jobs,end==1.);
            for(size_t k=0;k<slots.size();++k)totals[k].collect(*slots[k]);
            for(auto e=history.rbegin();e!=history.rend() && e->sequence>first;++e)
                e->fraction=std::lerp(input_phase_,end,e->fraction);
            input_phase_=end;
        };
        for(const auto& button:pending){
            advance_to(button.fraction);
            const int first=event_sequence;
            command(button.slot,button.key,button.value);
            for(auto e=history.rbegin();e!=history.rend() && e->sequence>first;++e)
                e->fraction=input_phase_;
        }
        advance_to(1.);
        for(size_t k=0;k<slots.size();++k)totals[k].publish(*slots[k],step_dt);
    }
    update_objectives();
    // Phases run in solver order. Publish this step in physical-time
    // order, retaining causal order for contacts at the same fraction.
    auto begin=history.end();
    while(begin!=history.begin() && (begin-1)->tick==tick)--begin;
    if(history.end()-begin>1){
        auto earlier=[](const FlightEvent& x,const FlightEvent& y){return x.fraction<y.fraction;};
        if(!std::is_sorted(begin,history.end(),earlier)){
            int sequence=begin->sequence;
            std::stable_sort(begin,history.end(),earlier);
            for(auto event=begin;event!=history.end();++event)event->sequence=sequence++;
        }
    }
    ++tick;
}
void World::advance(unsigned steps,FrameJobs<max_frame_workers>* jobs){ for(unsigned i=0;i<steps;++i)step(jobs); }
} // namespace aircombat
