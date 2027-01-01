// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/gear.hpp>
#include <aircombat/flight.hpp>
#include <cmath>
#include <stdexcept>
#include <utility>

namespace aircombat {
namespace {
// The two-row flight deck is a family-level fit. The shock and
// rotational-load paths must use the same seat station.
Vec crew_eye(const Airframe& type,int seat){
    if(!seat)return type.eye;
    if(seat<=type.crew_stations)return type.crew_eyes[seat-1];
    Vec point=type.eye;
    if(type.id=="H-6N"){
        point.x=(seat%2?1.:-1.)*std::abs(type.eye.x);
        point.z+=(seat/2)*1.31;
    }else if(type.id=="B737-800"){
        point.x=-point.x;
    }else{
        point.x=seat%2?.52:-.52;
        point.z+=type.role==Role::liner?.32:1.116*seat;
    }
    return point;
}
// Chest and belt of an occupant, below the eye.
constexpr Vec torso{0.,-.37,.045};
// Share of a straight path through a section that still has material on it.
// A hole elsewhere in the same section does not remove cover.
double cover(const Structure& structure,int part,Vec point,Vec arm){
    const auto& stock=structure.volume(part);
    const auto& carrier=structure.part(part);
    double shield=0.;
    for(int j=0;j<MaterialGrid::length;++j){
        const double t=(j+.5)/MaterialGrid::length;
        const Vec x=point+arm*t;
        const Vec local=x-(structure.material_point(part,x)-x);
        const auto cell=MaterialGrid::at(carrier,local);
        double solid=1.-saturate(stock.strain[cell]);
        for(const auto& cut:structure.openings(part)){
            if((local-cut.center).squared()<cut.radius*cut.radius){solid=0.;break;}
        }
        shield+=solid/MaterialGrid::length;
    }
    return shield;
}
double sat(double v) {return std::clamp(v,-1.,1.);}
double move(double x,double target,double speed) {
    return x+std::clamp(target-x,-speed*fixed_dt,speed*fixed_dt);
}
} // namespace

bool AircraftSlot::aboard(int seat) const{
    return !structure.part(Nose).detached && structure.hull_at((seat_eye(seat)+torso).z);
}
Vec AircraftSlot::seat_eye(int index) const{
    return crew_eye(spec,index>=0 && index<crew_count?index:0);
}

AircraftSlot::AircraftSlot(int index,int faction,Control pilot,const std::string& root,
                           const Start& start,const Mission& mission)
    : id(index),team(faction),control(pilot),spec(airframe(start.aircraft)),initial(start),
      dynamics(root,start),systems(start),elastic(spec),structure(spec),
      commands(Systems::initial(start)),flight(dynamics.state()),equipment(spec,flight,start.hot) {
    if(spec.role==Role::liner || spec.pressure_volume_m3>0.){
        const auto h=structure.part(Keel).half;
        cabin.volume=spec.pressure_volume_m3>0.?spec.pressure_volume_m3:
            std::numbers::pi*h.x*h.y*.65*spec.length_m;
        cabin.pilot_bay=spec.role==Role::fighter;
        cabin.passenger_masks=spec.role==Role::liner;
        cabin.pressure_pa=cabin.target_pa(flight.static_pressure_pa);
    }
    Registry registry;
    register_initial_aircraft(registry);
    const auto* profile=registry.find(start.aircraft);
    if(!profile) throw std::invalid_argument("Unregistered airframe");
    if(profile->seat==Seat::player) modes.emplace(*profile);
    if(pilot!=Control::computer && !modes) throw std::invalid_argument("AI-only seat");
    commands.assist=mission.assist || control==Control::computer;
    avionics.set_loadout(mission,spec);
    scanners_={installation(spec.id,"radar"),installation(spec.id,"irst")};
    avionics.irst=scanners_[1]!=nullptr;
    avionics.sensor_cooling=avionics.irst&&start.hot?1.:0.;
    commands.stores_kg=avionics.weight();
    auto carried=avionics.suspended();
    for(int i=0;i<spec.carrier_count();++i)if(carried[i]>0.){
        const auto& mount=avionics.mounts[i];
        const auto half=Avionics::envelope(mount.store);
        double seat=0.;
        if(mount.tank()){
            const auto rib=spec.plan.at(std::abs(mount.location.x));
            seat=spec.body_station(i)?half.y+external_tank(mount.store)->clearance:
                rib.point(i%2,.5,-1.).y-mount.location.y;
        }
        structure.station(i,carried[i],half,mount.drag_area(spec),seat,Avionics::axial_offset(mount.store));
    }
    // The H-6N and B-52H use the captain's top hatch. Only the player seat
    // participates in the existing single-seat escape sequence.
    escape.fitted=spec.player && (spec.role==Role::fighter || model()=="H-6N" || model()=="B-52H");
    crew_count=spec.role==Role::liner || model()=="F-14B" || model()=="F-4E" || model()=="JH-7A" || model()=="MiG-31B"?2:1;
    if(model()=="C-130H"||model()=="Tu-154")crew_count=3;
    if(model()=="H-6N")crew_count=4;
    windscreen.fitted=spec.id=="B737-800" || spec.id=="H-6N" || spec.id=="B-52H";
    windscreen.heat_available=windscreen.fitted || spec.id=="Su-15TM";
    windscreen.glass_c=flight.static_air_c;
    if(spec.crew_stations>0)crew_count=1+spec.crew_stations;
    ambient=mission.temperature;
    pressure_msl=mission.pressure_msl;
    tire_temperature.fill(ambient);
    structure.reliability(mission.seed+static_cast<unsigned>(index)*3221U,mission.reliability);
    structure.pilot_limit(mission.pilot_tolerance,mission.crew_injury);
    for(auto& person:additional_crew){
        person.tolerance=mission.pilot_tolerance;
        person.vulnerable=mission.crew_injury;
    }
    if(index==0){
        condition_at_start=mission.initial_health;
        hours_at_start=mission.life_hours;
    }
    if(mission.wear_mode>0 && spec.service_hours>0.){
        // The chosen airframe owns the reference life. Random condition and
        // service hours are resolved once, independent of render timing.
        unsigned state=mission.seed+5779u*unsigned(index);
        auto draw=[&](){state=1664525u*state+1013904223u;return double(state>>8)/16777216.;};
        const bool veteran=mission.wear_mode==2;
        const double duty=veteran?.922+.205*draw():.025+.95*draw();
        hours_at_start=std::round(duty*spec.service_hours);
        const double upkeep=draw();
        condition_at_start=std::clamp(1.-duty*duty*(veteran?.31+.19*upkeep:.042+.125*upkeep),.22,1.);
    }
    structure.age(condition_at_start,spec.service_hours>0.?hours_at_start/spec.service_hours:0.,mission.seed+index);
    // Flaps, slats and the tail stand where the controls have put them,
    // however the flight begins.
    structure.initialize_trim(systems.state().controls.pitch,systems.state().trim_incidence,systems.state().controls.flaps);
    // Without a trim solution the flight model has no strip loads yet, and
    // would take the first step without the lift of the flaps.
    if(start.airborne && !start.steady_air.sectional)flight=dynamics.open(sudden_air(start,flight));
    // Prescribed impact trials have no prior equilibrium. A parked
    // airframe is already carrying fuel, engines and suspended stores.
    if(start.steady_air.sectional || (!start.airborne && mission.test.kind==TestConditions::Kind::off)){
        auto controls=systems.state().controls;
        if(start.steady_air.sectional){
            controls.aero=start.steady_air;
            // The increments above were held from before the last solve. The
            // tailplane bends under the load of the attitude finally reached.
            if(!spec.elevons())controls.aero.tail_normal_n=balanced_air(start,flight).tail_normal_n;
        }
        controls.mounts_kg=carried;
        structure.settle_wings(flight,controls,elastic,sweep);
    }
    leg_travel.fill(commands.gear_down?1.:0.);
    for(int i=0;i<spec.leg_count;++i){
        const auto& strut=structure.part(gear_part(i));
        leg_jacks[i]=leg_jack(spec,i,strut.center,strut.mass);
    }
    flight.leg_fraction=leg_travel;
    for(int i=0;i<spec.leg_count;i++){
        strut_travel[i]=flight.wheels[i].compression_m;
        impact_load[i]=flight.wheels[i].load_n;
    }
    input.touch.throttle=commands.stick.throttle;
    task.hold_height=flight.altitude_m;
    task.hold_heading=flight.heading_deg;
    wheels=flight.wow;
    canopy_target=canopy=!start.hot&&!start.airborne?1:0;
}

std::string_view AircraftSlot::refusal(std::string_view key,double value) const {
    const bool on=value>.5,ground=flight.wow;
    const auto held=[&](auto test){
        for(int i=0;i<spec.carrier_count();++i){
            const auto& mount=avionics.mounts[i];
            if(mount.attached() && !structure.part(Pylon0+i).detached && test(mount))return true;
        }
        return false;
    };
    if(key=="canopy")return !ground?"airborne":flight.tas_mps>=15.?"moving":"";
    if(key=="gear")return on || (!ground && flight.agl_m>spec.gear_height_m+.75)?"":"on_ground";
    if(key=="level")return on && ground?"on_ground":"";
    if(key=="irst" || key=="radar")return on && !installation(spec.id,key)?"not_fitted":"";
    if(key=="mode")return modes && value>=1. && value<=7. && !modes->offers(int(value))?"not_fitted":"";
    if(key=="flare" || key=="chaff")
        return ground?"on_ground":(key=="flare"?avionics.flares:avionics.chaff)<1?"used":"";
    if(key=="jettison" || key=="jettison_tanks"){
        if(value<=0.)return {};
        if(ground)return "on_ground";
        return held([&](const auto& m){return key=="jettison" || m.tank();})?"":"nothing";
    }
    if(key=="next_weapon" || key=="next_type")
        return std::any_of(avionics.mounts.begin(),avionics.mounts.end(),
            [](const auto& m){return m.state==Rack::loaded && m.selectable();})?"":"nothing";
    if(key=="next_track")
        return std::any_of(avionics.contacts.begin(),avionics.contacts.end(),
            [](const auto& c){return !c.friendly;})?"":"nothing";
    if(key=="extinguish"){
        const int n=value<1.5?0:1;
        return n>=spec.engine_count?"not_fitted":!task.bottles[n]?"used":"";
    }
    return {};
}

void AircraftSlot::command(std::string_view key,double value,bool apply) {
    if(!std::isfinite(value))throw std::invalid_argument("Invalid command value");
    const bool on=value>.5;
    auto& f=commands;
    auto& v=avionics;
    // Validate an entire packet before a time-stamped command is allowed
    // to advance the aircraft. Dispatch and validation share one vocabulary.
    auto set=[&](auto& field,auto next){if(apply)field=next;};
    if(key=="power")set(f.battery,on);
    else if(key=="start") {
        if(!apply)return;
        if(on){
            f.battery=true;
            input.touch.throttle=0;
            f.stick.throttle=0;
            canopy_target=0;
            if(flight.wow) f.parking=true;
        }
        std::fill_n(f.run.begin(),spec.engine_count,on);
    }
    else if(key.starts_with("engine") && key.size()==7 && key[6]>='1' && key[6]<='9' &&
            key[6]-'1'<spec.engine_count)set(f.run[key[6]-'1'],on);
    else if(key=="engine10" && spec.engine_count==10)set(f.run[9],on);
    else if(key=="parking"){set(f.parking,on);set(manual_parking,true);}
    else if(key=="canopy") {if(flight.wow && flight.tas_mps<15.)set(canopy_target,on?1.:0.);}
    else if(key=="gear") {
        if(on || (!flight.wow && flight.agl_m>spec.gear_height_m+.75))set(f.gear_down,on);
    }
    else if(key=="flaps")set(f.flaps,saturate(value));
    else if(key=="airbrake")set(f.speed_brake,on?1.:0.);
    else if(key=="trim")set(f.elevator_trim,sat(value));
    else if(key=="roll_trim")set(f.aileron_trim,sat(value));
    else if(key=="yaw_trim")set(f.rudder_trim,sat(value));
    else if(key=="vent")set(f.ventilation,on);
    else if(key=="silence"){if(apply)equipment.acknowledge();}
    else if(key=="nav_lights")set(nav_lights,on);
    else if(key=="irst")set(v.irst,on && installation(spec.id,"irst")!=nullptr);
    else if(key=="landing_lights"){set(landing_lights,on);if(on)set(taxi_lights,false);}
    else if(key=="taxi_lights"){set(taxi_lights,on);if(on)set(landing_lights,false);}
    else if(key=="panel_lights")set(panel_lights,on);
    else if(key=="wipers"){
        if(!windscreen.fitted || value<0. || value>2. || value!=std::trunc(value))
            throw std::invalid_argument("No wipers or invalid wiper speed");
        set(windscreen.speed,int(value));
    }
    else if(key=="window_heat"){
        if(!windscreen.heat_available)throw std::invalid_argument("Window heat not fitted");
        set(windscreen.heat,on);
    }
    else if(key=="lamp_test"){if(apply)equipment.lamp_test(on);}
    else if(key=="assist")set(f.assist,on);
    else if(key=="augmentation"){
        if(!on && !control_kit(spec).switchable)
            throw std::invalid_argument("No separate damper or CAS switch");
        set(f.augmentation,on);
    }
    else if(key=="split")set(f.split,sat(value));
    else if(key=="radar")set(v.radar,on && installation(spec.id,"radar")!=nullptr);
    else if(key=="arm")set(v.armed,on);
    else if(key=="lock"){
        if(apply){
            v.lock_request=on;
            if(!on){v.locked=false;v.quality=v.seek_time=0.;}
            // An explicit lock request can wake the fitted optical mode
            // from navigation. The operator can still cancel or change mode.
            if(on && v.mode==Mode::navigation && modes){
                const auto wanted=infrared(v.selected_weapon())?Mode::seeker:Mode::search;
                if(modes->offers(int(wanted)) && modes->select(int(wanted)))v.mode=wanted;
            }
        }
    }
    else if(key=="mode") {
        if(value!=std::trunc(value) || value<1 || value>7) throw std::invalid_argument("Mode outside 1-7");
        if(!apply)return;
        if (modes && !modes->select(static_cast<int>(value)))return;
        v.mode=static_cast<Mode>(static_cast<int>(value));
        if(v.mode==Mode::navigation || v.mode==Mode::ground) {
            v.selected=-1;v.lock_request=v.locked=false;v.quality=0;
        } else if(v.mode!=Mode::seeker) v.radar=installation(spec.id,"radar")!=nullptr;
    }
    else if(key=="next_weapon"){if(apply)v.cycle_weapon();}
    else if(key=="next_type"){if(apply)v.cycle_type();}
    else if(key=="default_weapon"){if(apply)v.default_weapon();}
    else if(key=="next_track"){if(apply)v.cycle_track();}
    else if(key=="cursor_x")set(v.cursor_x,sat(value));
    else if(key=="cursor_y")set(v.cursor_y,sat(value));
    else if(key=="look_az")set(v.sight_azimuth,std::clamp(value,-150.,150.));
    else if(key=="look_el")set(v.sight_elevation,std::clamp(value,-72.,85.));
    else if(key=="level"){
        if(!apply || (on && flight.wow))return;
        task.autopilot=on;
        task.hold_height=flight.altitude_m;
        task.hold_heading=flight.heading_deg;
    }
    else if(key=="extinguish") {
        if(!apply)return;
        const int n=value<1.5?0:1;
        if(task.bottles[n] && n<spec.engine_count){
            task.bottles[n]=false; f.run[n]=false;structure.suppress(n);
        }
    }
    else if(key=="center"){if(apply)mobile.recenter();}
    else throw std::invalid_argument("Unknown aircraft command");
}

double Mission::temperature_at(double seconds)const{
    // Solar heating is a smooth diurnal anomaly around the initial reported
    // field temperature. Wind sampling and dynamics keep their own time.
    constexpr double amplitude[]={5.7,4.4,2.,1.2,1.35,.93};
    const auto heat=[](double h){return std::cos((h-14.4)*std::numbers::pi/12.);};
    return temperature+amplitude[int(weather)]*(heat(hour+seconds*environment_rate/3600.)-heat(hour));
}

double PassengerCabin::target_pa(double ambient)const{
    if(!pilot_bay)return std::max(ambient,75000.);
    // Common relief-valve fit for a high-altitude single-seat compartment.
    // Differential pressure is limited to about 30 kPa. No absolute
    // pressure target is maintained beyond the vessel's structural limit.
    return std::max(ambient,std::min(75000.,ambient+30000.));
}

void PassengerCabin::integrate(double ambient,double opening,double supply,Vec proper,double dt){
    if(volume<=0. || dt<=0.)return;
    constexpr double rt=287.05*293.;
    aperture=std::max(0.,opening);
    // Bound the orifice jet at acoustic velocity. The outflow control
    // valve regulates a single pressure zone, with inward relief below
    // ambient. Volume, temperature and supply are simulation fits.
    ambient=std::clamp(ambient,5000.,110000.);
    const double target=target_pa(ambient);
    const double prev=pressure_pa;
    const double gain=rt*dt/volume;
    // Scale the distributed seal leakage by wetted area. An open canopy
    // exposes orders of magnitude more area than the normal seals do.
    const double leak=.0008*std::clamp(std::pow(volume/255.,2./3.),.055,1.);
    const double cd=.66*(aperture+leak);
    const auto vent=[&](double pressure){
        const double diff=std::max(0.,pressure-ambient);
        const double density=std::max(pressure,ambient)/rt;
        return cd*std::min(std::sqrt(1.4*rt)*density,std::sqrt(2.*diff*density));
    };
    inlet_kg_s=std::clamp((target-prev)/gain+vent(target),0.,std::max(0.,supply));
    // Solve the outflow implicitly. Even a large rupture cannot eject
    // more than the gas in the compartment plus this step's supply.
    const double full=prev+gain*inlet_kg_s;
    double settled=ambient;
    if(full>ambient){
        const double k=cd*gain*std::sqrt(2./rt);
        const double excess=full-ambient;
        // p + k sqrt(p (p - ambient)) = full, in excess-pressure form.
        const double b=2.*excess+k*k*ambient;
        const double root=2.*excess*excess/(b+std::sqrt(std::max(0.,b*b-4.*(1.-k*k)*excess*excess)));
        settled=std::max(ambient+root,full/(1.+cd*gain*std::sqrt(1.4/rt)));
    }
    pressure_pa=settled>target?target+(settled-target)*std::exp(-dt*.41):settled;
    outlet_kg_s=std::max(0.,(full-pressure_pa)/gain);
    relief_kg_s=std::max(0.,(pressure_pa-full)/gain);
    if(!passenger_masks)return;
    // Automatic doors latch open on cabin pressure altitude, not when a
    // collision is reported. The mask still needs gravity to pay out.
    released|=pressure_pa<59500.;
    if(!released)return;
    rate+=(-proper-rate*2.15)*dt;
    drop+=rate*dt;
    if(drop.y>0.){drop.y=0.;rate.y=std::min(0.,rate.y);}
    if(drop.squared()>.58*.58){
        const Vec line=drop.normalized();
        drop=line*.58;
        rate-=line*std::max(0.,rate.dot(line));
    }
}

void AircraftSlot::condition_crew(){
    const auto& f=flight;
    if(cabin.volume>0.){
        double area=0.,feed=0.;
        const bool single=cabin.pilot_bay && crew_count==1;
        const bool forward_only=single || spec.role==Role::bomber;
        for(int id:{Nose,Keel,Tail}){
            if(forward_only && id!=Nose)continue;
            const auto& part=structure.part(id);
            const double section=std::numbers::pi*part.half.x*part.half.y;
            area+=part.detached?section:part.opened_m2+section*structure.missing(id);
        }
        if(single)area+=1.23*(escape.hood_lost?1.:canopy);
        for(int k=0;k<spec.engine_count;++k)
            if(f.engines[k].running)feed+=(single?.045:.52)*saturate(f.engines[k].n2*.014);
        cabin.integrate(f.static_pressure_pa,area,feed,f.acceleration,fixed_dt);
    }
    const auto& nose_section=structure.part(Nose);
    const double submerged=water.contact?saturate(water.underwater*3.)*
        saturate(water.fill[Nose]*2.+canopy+structure.missing(Nose)*1.8):0.;
    for(int i=0;i<crew_count;++i){
        if(i==0 && escape.launched)continue;
        auto& person=i?additional_crew[i-1]:structure.pilot();
        person.exposure_step(submerged,nose_section.fire);
        if(i==0)continue;
        const auto rot=f.angular_accel.cross(seat_eye(i)-f.mass_center);
        additional_crew[i-1].update(f.nz+rot.y/gravity);
    }
    for(int id=0;id<part_count;++id){
        const auto& m=structure.part(id);
        if(!m.active || m.detached)continue;
        const double normal=m.applied_load.length()/(std::max(.01,m.mass)*gravity);
        peak_load[id]=std::max({peak_load[id],std::abs(f.nz),normal});
    }
}

// Each leg has its own jack on the common supply. Weight, wind and friction
// are taken from its present position, so legs may part ways or stop.
void AircraftSlot::move_legs(Actuators& a){
    const auto& state=systems.state();
    const double supply=systems.gear_pressure(),target=state.gear_selected;
    double lowest=-1.,highest=2.,litres=0.;
    bool stalled=false;
    for(int i=0;i<spec.leg_count;++i){
        const auto& strut=structure.part(gear_part(i));
        auto& travel=leg_travel[i];
        if(strut.detached){travel=0.;continue;}
        const double before=travel;
        if(before!=target && (before>0. || supply>=Systems::uplock_pressure)){
            const auto& ram=leg_jacks[i];
            const double way=target>before?1.:-1.;
            // Damaged bearings bind. With no support left the leg is stuck.
            const double binding=1.-saturate((strut.integrity()-.29)/.59);
            const double load=leg_load_j(spec,i,strut.center,strut.mass,before,flight.nz,flight.qbar_pa)/ram.stall_j;
            const double resist=way*load+seal_friction;
            // An unlocked leg keeps falling when the pressure is gone.
            travel=jack(before,target,ram.free_rate,std::max(supply,1.e-9),way*(resist+binding));
            litres+=ram.litres()*std::abs(travel-before)/fixed_dt;
            stalled|=travel==before && resist>=1.;
        }
        lowest=std::max(lowest,travel);highest=std::min(highest,travel);
    }
    if(lowest<0.)lowest=highest=target;
    a.gear=lowest;
    systems.report_legs(lowest,highest,litres,stalled);
}

void AircraftSlot::update_gear(Actuators& a){
    double drag=0.,yaw=0.;
    const double supply=systems.gear_pressure();
    std::array<bool,2> braking{};
    // Simulated truck alignment: use the actual horizontal ground track
    // at approach speed. Preserve independent pedal steering at low speed.
    const auto* reference=gear_leg(spec.id,0);
    if(reference && reference->support.crosswind>0.){
        const double heading=flight.heading_deg*radians;
        const double ahead=flight.east_mps*std::sin(heading)+flight.north_mps*std::cos(heading);
        const double lateral=flight.east_mps*std::cos(heading)-flight.north_mps*std::sin(heading);
        const double limit=reference->support.crosswind;
        const double crab=std::clamp(std::atan2(lateral,std::max(.1,ahead)),-limit,limit);
        const double demand=crab*saturate((ahead-9.)/21.)*saturate((a.gear-.86)/.14);
        // An aircraft that starts on approach with its legs down has set its
        // trucks to the track already.
        truck_alignment_rad=life>0.?move(truck_alignment_rad,demand,fixed_dt*.31*supply):demand;
    }
    move_legs(a);
    for(int i=0;i<spec.leg_count;++i){
        const auto& strut=structure.part(gear_part(i));
        const auto* geometry=gear_leg(spec.id,i);
        const bool detailed=geometry && geometry->support.active();
        const double lateral=detailed?geometry->pivot.x:i==0?0.:i==1?-spec.main_y_m:spec.main_y_m;
        const int channel=brake_channel(spec,i);
        if(detailed){
            const auto& mount=geometry->support;
            a.strut_steer_rad[i]=std::clamp(truck_alignment_rad,-mount.crosswind,mount.crosswind);
            if(mount.clearance>0. && (mount.mount==GearMount::wingL || mount.mount==GearMount::wingR)){
                const int wing=mount.mount==GearMount::wingR;
                a.strut_shift_m[i]=structure.wing_state(wing).offset(spec.plan,geometry->pivot);
            }
        }
        a.strut_compression_m[i]=strut_travel[i];
        const double travel=leg_travel[i];
        if(strut.detached){
            release_leg(i);
            a.strut_connected[i]=false;
        }else{
            a.strut_connected[i]=travel>=1.; // the downlock engages at the end of the stroke
            if(channel>=0 && a.strut_connected[i])braking[channel]=true;
            const auto pose=gear_pose(spec,i,travel,strut_travel[i]);
            const auto nested=gear_pose(spec,i,0.);
            const auto delta=pose.point(strut.center,strut_travel[i]*.5)-nested.point(strut.center);
            a.moving_cg+=delta*(strut.mass/std::max(spec.dry_mass,1.));
        }
        const auto pose=gear_pose(spec,i,travel);
        const double relative=pose.exposed-a.gear+.13*std::abs(pose.door)/1.33+.18*pose.leaves/1.41;
        const double contribution=(detailed?.0194*geometry->support.mass_share/.047:i==0?.0046:.0074)*relative;
        drag+=contribution;
        yaw+=lateral*contribution/spec.span_m;
        if(!i && !detailed)yaw+=strut.center.x*.0046*(relative+a.gear)/spec.span_m;
    }
    a.aero.drag+=drag;
    a.aero.yaw_bias+=yaw;
    if(!a.strut_connected[0])a.steer=0.;
    for(int i=0;i<2;++i)if(!braking[i])a.pedal[i]=0.;
}

double AircraftSlot::scanner_drive(bool infrared)const{
    const auto* site=scanners_[infrared];
    const auto& power=systems.state();
    if(!site || !power.powered || !(infrared?avionics.irst:avionics.radar))return 0.;
    const auto& equipment=structure.effects();
    const double health=infrared?equipment.infrared_health:equipment.radar_health;
    if(health<=(infrared?.2:.16))return 0.;
    const auto& carrier=structure.part(site->carrier);
    if(!carrier.active || carrier.detached || structure.section_health(site->carrier)<=.28)return 0.;
    // Approximate the motor support by the aft face of the installed
    // assembly. A cut in the covering alone need not reach that bearing.
    const Vec attachment=site->center+Vec{0.,0.,site->half.z};
    const int bearing=MaterialGrid::at(carrier,attachment);
    const double stock=1.-structure.volume(site->carrier).strain[bearing];
    return saturate(power.bus_volts/28.)*std::min(stock,carrier.mount);
}

void AircraftSlot::advance_scanners(){
    // Independently driven, braked cams. Power loss holds the last
    // angle. Restoration continues there without advancing by downtime.
    for(int i=0;i<2;++i){
        auto& phase=scanner_phase_[i];
        phase=std::remainder(phase+fixed_dt*Avionics::sweep_rad_s*scanner_drive(i!=0),
                             2.*std::numbers::pi);
    }
    avionics.scan=Avionics::sweep_deg*std::sin(scanner_phase_[0]);
    avionics.irst_angle=.7*Avionics::sweep_deg*std::sin(scanner_phase_[1]);
}

void AircraftSlot::advance_fans(){
    // Integrate with the simulation clock. Multiplying the current RPM
    // by elapsed time made a decelerating fan turn backwards on long flights.
    for(int i=0;i<spec.engine_count;++i){
        const auto& mount=structure.part(engine_part(i));
        if(spec.units[i].type!=PropulsionType::jet || mount.detached)continue;
        const auto& engine=flight.engines[i];
        const double n1=std::clamp(engine.n1*.01,0.,1.4);
        const double hz=single_spool_rpm(spec.units[i].id)>0.?engine.shaft_rpm/60.:
            jet_rotor(spec.units[i].id,flight.sound_mps,2.*mount.half.x).low_hz*n1;
        const double turn=2.*std::numbers::pi;
        fan_phase[i]=std::remainder(fan_phase[i]+turn*hz*fixed_dt*spec.units[i].sense,turn);
        if(spec.units[i].core.air_kg_s>0.){
            const auto speeds=jet_rotor(spec.units[i].id,flight.sound_mps,2.*mount.half.x);
            const double high=speeds.high_hz*std::clamp(engine.n2*.01,0.,1.4);
            compressor_phase[i]=std::remainder(compressor_phase[i]+turn*high*fixed_dt*spec.units[i].sense,turn);
        }
    }
}

const AircraftSlot::ReleasedLeg& AircraftSlot::release_leg(int i){
    auto& last=released_legs.at(i);
    if(last.travel>=0.)return last;
    const auto& wheel=flight.wheels[i];
    last.travel=leg_travel[i];
    last.stroke=strut_travel[i];
    last.steer=wheel.steer_rad;
    last.rotation=rotation[i];
    last.rate=wheel_rate[i];
    const auto* fit=gear_leg(spec.id,i);
    if(fit && strut_divided(wheel))
        last.suspension={wheel.piston_m,wheel.tyre_m,wheel.buffer_m,fit->radius};
    const auto& leg=structure.part(gear_part(i));
    if(leg.parent>=RootL && leg.parent<=WingR){
        // Doors can rotate about several different material pins. Keep
        // the same 0.1 mm rail sample that supported all of them at release.
        const auto& wing=structure.wing_state((leg.parent-RootL)%2);
        last.rails.reserve(6*wing.edge.size());
        for(const auto& edge:wing.edge)for(Vec v:{edge.front,edge.rear})
            for(double value:{v.x,v.y,v.z})last.rails.push_back(int(std::round(value*10000.)));
    }
    return last;
}

void AircraftSlot::update_wheels(){
    for(int i=0;i<spec.leg_count;i++){
        auto& wheel=flight.wheels[i];
        const bool present=!structure.part(gear_part(i)).detached;
        if(!present){release_leg(i);wheel={};}
        const double radius=gear_wheel_radius(spec,i);
        const int channel=brake_channel(spec,i);
        const double brake=channel<0 && wheel.count?0.:leg_travel[i]<.995 && !commands.gear_down?1.:
            channel<0?0.:std::max(commands.brake,commands.pedal[channel]);
        const double ground_rate=wheel.speed_mps/radius;
        if(wheel.down && present) {
            const double contact=saturate(wheel.load_n/(flight.mass_kg*gravity*.18));
            const double slip=std::abs(ground_rate-wheel_rate[i])*radius;
            const double tau=.009+.034*(1.-contact);
            wheel_rate[i]+=(ground_rate-wheel_rate[i])*(1.-std::exp(-fixed_dt/tau));
            tire_temperature[i]+=fixed_dt*contact*(brake*std::abs(wheel.speed_mps)*.38+std::min(25.,slip)*.645);
            tire_wear[i]=saturate(tire_wear[i]+fixed_dt*contact*(.0001*slip+.000003*brake*std::abs(wheel.speed_mps)));
        }else{
            wheel_rate[i]*=std::exp(-fixed_dt*(wheel_coast_rate+brake*8.+(leg_travel[i]<.5?4.:0.)));
        }
        if(!present)wheel_rate[i]=0.;
        tire_temperature[i]+=(ambient-tire_temperature[i])*(1.-std::exp(-fixed_dt*(.017+.00023*flight.tas_mps)));
        impact_load[i]=wheel.load_n;
        // Exponential travel interpolation suppresses display chatter from
        // unloaded/loaded transitions without filtering the JSB reactions.
        strut_travel[i]+=(wheel.compression_m-strut_travel[i])*(1.-std::exp(-fixed_dt*41.));
        rotation[i]=std::remainder(rotation[i]+fixed_dt*wheel_rate[i],2*std::numbers::pi);
    }
}

void AircraftSlot::align_stores(Actuators& controls){
    for(int i=0;i<spec.carrier_count();++i){
        auto& mount=avionics.mounts[i];
        if(!mount.attached())continue;
        mount.location=structure.station_point(i);
        controls.mount_shift[i]=mount.location-spec.stations[i];
    }
}

void AircraftSlot::steer(const Mission& mission,Terrain& atlas) {
    advance_motion(mission,atlas);
    resolve_structure();
}

// JSBSim first moves the aircraft by the accelerations of the step before and
// then adds up the forces where it arrives. The pressure on the strips goes
// into that sum, so it is taken with the speed, rotation and wing shape of the
// same moment. With those at the start of the step the damping in roll came one
// step late, and the aircraft rolled early.
FlightState AircraftSlot::arriving(double h)const{
    auto f=flight;
    const double tas=f.tas_mps;
    const Vec turn{f.q_rad_s,-f.r_rad_s,-f.p_rad_s};
    f.q_rad_s+=f.angular_accel.x*h;
    f.r_rad_s-=f.angular_accel.y*h;
    f.p_rad_s-=f.angular_accel.z*h;
    if(tas<1.)return f;
    const double alpha=f.alpha_deg*radians,beta=f.beta_deg*radians;
    Vec v=Vec{std::sin(beta),-std::sin(alpha)*std::cos(beta),-std::cos(alpha)*std::cos(beta)}*tas;
    v+=(f.acceleration+frame().body({0.,-gravity,0.})-turn.cross(v))*h;
    const double speed=v.length();
    if(speed<1.)return f;
    f.tas_mps=speed;
    f.alpha_deg=std::atan2(-v.y,-v.z)/radians;
    f.beta_deg=std::asin(std::clamp(v.x/speed,-1.,1.))/radians;
    f.mach*=speed/tas;
    f.qbar_pa*=speed*speed/(tas*tas);
    return f;
}

void AircraftSlot::advance_motion(const Mission& mission,Terrain& atlas) {
    const auto before=flight;
    if(control!=Control::computer && !escape.launched){
        if(input.center){mobile.recenter();input.center=false;}
        if(input.pose) {
            auto orientation=*input.pose;
            orientation.time_s=life;
            mobile.observe(orientation);
            input.pose.reset();
        }
        commands.stick=mobile.update(life,fixed_dt,input.touch);
        commands.brake=input.brakes;
        commands.pedal={input.brake_left,input.brake_right};
        commands.runup=input.runup;
        commands.overrule=input.overrule;
        // Release only the default parking brake of a runway start.
        // A deliberate parking command, pedal or run-up always wins.
        if(mission.scenario==Scenario::runway && control!=Control::computer &&
           mission.convenience.value_or(keyboard_help()) && !manual_parking &&
           commands.parking && before.wow && commands.stick.throttle>.55 && !commands.runup &&
           commands.brake<.01 && commands.pedal[0]<.01 && commands.pedal[1]<.01)
            commands.parking=false;
        if(input.differential_levers)commands.split=input.lever_split;
        avionics.trigger=input.trigger;
        avionics.cannon=input.cannon;
        auto& a=commands.stick;
        if(task.autopilot && (std::abs(a.roll)>.18 || std::abs(a.pitch)>.18 ||
            !systems.state().powered || before.wow))task.autopilot=false;
        if(task.autopilot) {
            // Heading error asks for a turn rate, and that rate at this speed
            // for a bank. Bank error then asks for a roll rate. The
            // aileron for that rate follows from the roll damping of this
            // span at this speed. Rates and time constants are fits, scaled
            // with the load range the airframe is built for.
            const double range=std::max(1.,spec.limit_g-1.);
            const double turn=signed_deg(task.hold_heading-before.heading_deg)*radians/8.;
            const double roll_target=std::clamp(std::atan(turn*before.tas_mps/gravity)/radians,-24.,24.);
            const double fastest=std::min(22.,4.*range);
            const double rate=std::clamp(.6*signed_deg(roll_target-before.roll_deg),-fastest,fastest)*radians;
            const double arm=std::sqrt(12200./std::max(12000.,before.qbar_pa));
            const double hold=.37*spec.span_m/(2.*std::max(45.,before.tas_mps)*spec.roll_power);
            // The computers of an airliner take the rate itself.
            const double whole=systems.state().control_path.roll_rate;
            a.roll=whole>.5*control_kit(spec).lateral.rate && whole>0.?sat(rate/whole):
                sat(rate*(hold+.115)/arm+.3*(rate-before.p_rad_s));
            // Height error asks for a climb rate, climb error for a load
            // increment. The stick is a load demand under this law.
            // A heavy airframe answers the elevator more slowly.
            const double pace=std::clamp(.25*range,.7,1.);
            const double climb_target=std::clamp((task.hold_height-before.altitude_m)*.14*pace,-12.,12.);
            const double most=std::min(.5,.12*range);
            const double load=std::clamp(.6*pace*(climb_target-before.climb_mps)/gravity,-most,most)
                +1./std::max(.5,std::cos(before.roll_deg*radians))-1.;
            a.pitch=sat(load/(load>0.?range:1.+spec.push_limit()));
            a.yaw=0;
        }
    }
    if(structure.pilot().incapacitated || escape.launched) {
        commands.stick.roll=commands.stick.pitch=commands.stick.yaw=0.;
        avionics.trigger=avionics.cannon=false;
    }
    canopy=move(canopy,canopy_target,.224);
    if(before.tas_mps>15.)canopy_target=0.;
    const auto damage=failures();
    // Device-specific input shaping is distinct from the airframe's
    // stability derivatives, actuators and automatic-pilot control loop.
    auto physical=commands;
    physical.assist=keyboard_help() || control==Control::computer || task.autopilot;
    physical.steering=task.autopilot;
    const auto& pilot=structure.pilot();
    const double response=pilot.authority();
    if(!task.autopilot || pilot.incapacitated){
        physical.stick.roll*=response;
        physical.stick.pitch*=response;
        physical.stick.yaw*=response;
        for(auto& pressure:physical.pedal)pressure*=response;
        physical.brake*=response;
    }
    const double healthy=std::min({structure.section_health(Keel),structure.section_health(RootL),
        structure.section_health(RootR),structure.section_health(Tail)});
    const double structural=1.+(spec.limit_g-1.)*std::sqrt(healthy);
    const double endurance=pilot.tolerance>0.?1.+pilot.tolerance*(2.25+1.91*pilot.reserve):spec.limit_g;
    positive_g_limit=std::min(.937*structural,endurance);
    negative_g_limit=pilot.tolerance>0.?std::max(-2.9,1.-pilot.tolerance*(1.16+1.2*pilot.reserve)):-2.9;
    // Low-pass normal-load trend (dt-invariant tau = 0.10 s across 30..720 Hz).
    // The G-limiter itself runs inside Systems::surfaces() as one unified loop
    // so there is no competing outer bang-bang override causing limit cycles.
    // The increment belongs to the step that has just passed. Near another
    // aircraft that one can be longer or shorter than the present step.
    const double load_rate=prior_dt>0.?(before.nz-prior_nz)/prior_dt:0.;
    if(prior_dt>0.)average_rate=std::lerp(average_rate,load_rate,-std::expm1(-prior_dt/.10));
    prior_nz=before.nz;prior_dt=fixed_dt;
    physical.nz_rate=std::clamp(average_rate,-12.,12.);
    physical.nz_gain=std::clamp(load_rate,-12.,12.)*fixed_dt;
    physical.bare=mission.bare_controls;
    physical.afloat=water_contact;
    if(keyboard_help() && !task.autopilot){
        physical.augmentation_law=mission.assist_level;
        const int law=physical.augmentation_law;
        if((law==2 || law==5 || law==6) && !before.on_gear && !water_contact){
            // Preserve legacy level 2 as the most conservative law. Limit
            // pilot demand through the column, never clamp aircraft nz.
            const double reserve=law==5?.98:law==6?.92:.84;
            const double gross=std::max(1.,before.mass_kg);
            const double weight=std::min(1.,(spec.dry_mass+.75*spec.fuel_capacity_kg)/gross);
            const double excess=(structural-1.)*weight*reserve;
            positive_g_limit=1.+excess;
            negative_g_limit=-spec.push_limit()*weight*reserve*std::sqrt(healthy);
            if(law==2){
                positive_g_limit=std::min(positive_g_limit,endurance);
                if(pilot.tolerance>0.)
                    negative_g_limit=std::max(negative_g_limit,1.-pilot.tolerance*(1.16+1.2*pilot.reserve));
            }
            // Overruling reaches what the aircraft's own controls allow.
            const auto kit=control_kit(spec);
            if(commands.overrule && kit.overrule!=Overrule::none)
                positive_g_limit=std::max(positive_g_limit,std::max(spec.limit_g,kit.overruled_g));
            physical.limit_g=true;
            physical.max_g=positive_g_limit;
            physical.min_g=negative_g_limit;
            // The spar sets how much roll it can carry on top of a pull,
            // the pilot's endurance does not. Full lateral control is a
            // design case up to 0.8 of the limit load factor (MIL-A-8861B
            // 3.3.1.1), or two thirds of it for transports (14 CFR 25.349).
            const double envelope=1.+(structural-1.)*weight;
            const double rolling=(spec.role==Role::liner || spec.role==Role::transport?2./3.:.8)*envelope;
            physical.stick.roll*=1.-.38*saturate((std::abs(before.nz)-rolling)/(envelope-rolling));
        }
    }
    physical.radar_load=avionics.radar && damage.radar_health>.2;
    physical.infrared_load=avionics.irst && damage.infrared_health>.2;
    physical.glazing_amps=windscreen.current();
    physical.light_load=panel_lights||nav_lights||(landing_lights&&spec.fixed_landing_lights)||
        ((landing_lights||taxi_lights)&&leg_travel[0]>.99);
    physical.landing_selection=landing_lights;
    physical.taxi_selection=taxi_lights;
    // The commands reached at the end of the step answer the motion there.
    const auto ahead=arriving(fixed_dt);
    auto a=systems.update(ahead,physical,damage);
    const double cold=physical.infrared_load&&systems.state().powered?damage.infrared_health:0.;
    avionics.sensor_cooling+=(cold-avionics.sensor_cooling)*
        (-std::expm1(-fixed_dt*(cold>avionics.sensor_cooling?.056:.119)));
    external_fuel(damage);
    a.mounts_kg=avionics.suspended();
    a.stores_cd=avionics.drag(spec);
    const auto carried=avionics.weight();
    a.left_store_kg=carried[0];
    a.right_store_kg=carried[1];
    for(int i=0;i<max_stations;++i) {
        if(structure.part(Pylon0+i).active)structure.station(i,a.mounts_kg[i]);
        a.aero.yaw_bias-=avionics.mounts[i].drag_area(spec)*spec.stations[i].x/(spec.area_m2*spec.span_m);
    }
    const auto& gust=sample_air(mission);
    if(spec.sweep_range>0. && damage.hydro_health[0]>.3){
        const double target=a.gear>.1?0.:saturate((before.mach-.43)/.95);
        sweep=move(sweep,target,.111);
    }
    structure.aerodynamics(ahead,systems.state(),elastic.arriving(fixed_dt),a,gust.gradient,sweep);
    const auto& bank=structure.spoilers();
    if(bank.data().brakes()){
        // Shown is what the panels do, not the lever.
        double raised=0.,full=0.;
        for(int side=0;side<2;++side)for(int i=0;i<bank.count();++i){
            const double most=before.wow?std::max(bank.data().panel[i].brake,bank.data().panel[i].ground):bank.data().panel[i].brake;
            raised+=std::min(most,structure.wing_state(side).spoiler[i].angle);
            full+=most;
        }
        a.speed_brake=raised/full;
    }
    align_stores(a);
    // Displaced oil follows hinge travel. Holding a displaced stick
    // against a stationary servo consumes leakage only.
    double litres=0.;
    for(int side=0;side<2;++side){
        const auto& w=structure.wing_state(side);
        litres+=.079*structure.aileron_rate(side)+.124*std::abs(w.elevator.rate)+
            .069*std::abs(w.rudder.rate)*(spec.twin_fin?1.:.5)+
            .127*std::abs(w.flap.rate)+.046*std::abs(w.slat.rate);
        // Panel drives are sized by their own load. The flow above is for an
        // aircraft of scale 1, this one is not.
        for(int i=0;i<bank.count();++i)
            if(bank.data().panel[i].feed!=SpoilerPanel::electric)
                litres+=bank.litres_per_rad(i)*std::abs(w.spoiler[i].rate)/hydraulic_scale(spec);
    }
    if(escape.hood_lost)a.aero.drag+=.019;
    update_gear(a);
    systems.actuator_flow(litres);
    a.gust_north=-gust.carried.z;a.gust_east=gust.carried.x;a.gust_up=gust.carried.y;
    const double elevation=atlas.surface(flight.latitude_deg,flight.longitude_deg);
    // The airframe, instruments and map sample the same advected column.
    const double next_temperature=mission.temperature_at(life)-gust.cooling;
    if(spec.player){
        const double alpha=before.alpha_deg*radians,beta=before.beta_deg*radians,tas=before.tas_mps;
        Shower wet;
        wet.rain=gust.rain;
        // Up to 0.4 g/m3, a typical mean for layer cloud.
        wet.droplets=.0004*gust.condensate;
        wet.air_c=before.static_air_c;
        wet.density=before.static_pressure_pa/(287.05*(before.static_air_c+273.15));
        wet.humidity=moisture(mission,gust,before.altitude_m);
        wet.stream=Vec{-std::sin(beta),std::sin(alpha)*std::cos(beta),std::cos(alpha)*std::cos(beta)}*tas;
        wet.down=frame().body({0.,-1.,0.});
        const bool live=systems.state().powered;
        wet.volts=live?systems.state().bus_volts:0.;
        wet.cabin_c=live?19.:before.static_air_c;
        windscreen.advance(fixed_dt,wet);
    }
    if(std::abs(pressure_msl-gust.pressure_hpa)>.03){
        pressure_msl=gust.pressure_hpa;
        dynamics.weather_pressure(pressure_msl);
    }
    // Equivalent parasitic drag of droplets striking exposed surfaces.
    a.aero.drag+=.00017*gust.rain;
    if(std::abs(ambient-next_temperature)>.1){
        ambient=next_temperature;
        dynamics.weather_temperature(ambient,initial.ground_m);
    }
    // JSB's solid tyre surface must not act as a runway on a lake or sea.
    const bool afloat=before.agl_m<spec.length_m+7. &&
        (elevation<=0. || atlas.river(before.latitude_deg,before.longitude_deg));
    // The branch spray has its own local heat and receiver. Add its
    // debit to the FDM copy only; the wall ledger must not count it again.
    for(int i=0;i<3;++i)a.leak_kg_s[i]+=systems.state().service_loss_kg_s[i];
    flight=dynamics.step(a,afloat?elevation-std::max(80.,spec.length_m*2.):elevation);
    systems.settle_fuel(flight,&dynamics);
    structure.release_line_fuel(flight,systems.state(),damage);
    for(int i=0;i<3;++i)fuel_released_kg+=std::min(before.tanks_kg[i],a.leak_kg_s[i]*fixed_dt);
    flight.leg_fraction=leg_travel;
    if(afloat){
        flight.agl_m=flight.altitude_m-elevation;
        flight.ground_m=elevation;
    }
    elastic.step(flight,a,structure.wing_integrity());
}

// All inputs belong to this aircraft. Cross-body contact, transfers and
// event publication remain on the simulation owner.
void AircraftSlot::resolve_structure(){
    structure.update(flight,systems.state(),elastic.state());
    equipment.update(flight,systems.state(),structure,commands.gear_down);
    advance_fans();
    advance_scanners();
    update_wheels();
    condition_crew();
    life+=fixed_dt;
}

void AircraftSlot::enter_wreck(End why) {
    if(!alive())return;
    end=why;impact_time=life;
    // Only total disintegration / invalid / outside states force switches off.
    // A still-flying damaged cockpit hull keeps battery/run switches as set by
    // the pilot; power and engines fail only from real damage, water or starvation.
    if(why==End::shattered || why==End::invalid || why==End::outside){
        commands.run.fill(false);
        commands.battery=false;
        avionics.power_down(true);
    }
}

void AircraftSlot::ground_load(int part,const Patch& patch,Vec local_impulse){
    // Total contact work drives the recorder and scrape source. Only
    // the mechanical portion can load the airframe, equipment and crew.
    surface_work.sample(part,patch);
    contact_energy+=patch.friction_heat_j;
    absorb(part,patch.point,local_impulse,patch.dissipated-patch.friction_heat_j);
}

void AircraftSlot::absorb(int part,Vec point,Vec normal,double joules,int store_band){
    if(!(joules>0.) || !std::isfinite(joules))return;
    if(pylon(part)){
        auto& mount=avionics.mounts[part-Pylon0];
        if(mount.attached() && mount.tank())mount.dent(point,joules);
        else if(mount.attached())mount.dent_store(spec,part-Pylon0,point,joules,store_band);
    }
    // A sacrificial external member cannot dissipate the same work in
    // the centre section as a head-on fuselage or keel strike. Estimate
    // stress transmission through each remaining connection in series.
    double path=1.;
    for(int section=part;section>Keel;section=structure.part(section).parent){
        const auto& support=structure.part(section);
        const double transfer=pylon(section)?.081:section>=WingL && section<=WingR?.187:
            section==Nose || section==Tail?.865:section==RootL || section==RootR?.628:
            section==MotorL || section==MotorR?.613:.377;
        path*=transfer*std::sqrt(support.integrity());
    }
    // Unrestrained cabin and chassis shock still reach the crew with
    // the optional acceleration tolerance turned off. Never apply an
    // airframe impact to a seat which has already left the aircraft.
    const auto& bay=structure.part(Nose);
    const double extent=std::max(.7,bay.half.length());
    const auto fit=fit_for(spec);
    const double occupied=crew_count*(fit.chair+fit.pack);
    const double mass=std::max({1.,occupied,flight.mass_kg});
    const double local_mass=std::clamp(std::max(occupied,bay.mass),1.,mass);
    // A local patch initially accelerates its carrier, not all the fuel
    // and cargo. Blend this response into the rigid-body estimate over a
    // bay width. Both are fractions of the same dissipated work.
    const double width=2.*std::min(bay.half.x,bay.half.y);
    for(int i=0;i<crew_count;++i){
        if(i==0 && escape.launched)continue;
        auto& person=i?additional_crew[i-1]:structure.pilot();
        const auto eye=seat_eye(i);
        const Vec seat=eye+torso;
        const double distance=(point-eye).length()/extent;
        const double chassis=(part==Nose?1.:path)/(1.+distance*distance);
        double response=chassis/mass;
        if((part==Nose || part==Keel) && !bay.detached && width>0.){
            const Vec arm=structure.material_point(Nose,seat)-point;
            const double approach=saturate(normal.normalized().dot(arm.normalized()));
            const double shield=cover(structure,part,point,arm);
            const double span=arm.length()/width;
            const double reach=(.5+.5*approach*approach)/(1.+span*span);
            const double coupled=reach*std::exp(-shield*span);
            response=std::lerp(response,1./local_mass,coupled);
        }
        person.trauma(joules*response);
    }
    if(joules*path>worst_patch){
        impact_site=point;impact_normal=normal.normalized();
        worst_patch=joules*path;impact_part=part;
    }
    if(part>=0 && part<part_count)contact_work[part]+=joules;
    contact_energy+=joules;
    crush_joules+=joules*path;
}
void AircraftSlot::ride(Vec center,Vec half,Vec change,Vec up){
    const double nz=change.dot(up)/(gravity*fixed_dt);
    for(int i=0;i<crew_count;++i){
        if(i==0 && escape.launched)continue;
        if(aboard(i))continue;
        const Vec seat=seat_eye(i)+torso-center;
        if(std::abs(seat.x)>half.x || std::abs(seat.y)>half.y || std::abs(seat.z)>half.z)continue;
        (i?additional_crew[i-1]:structure.pilot()).jolt(change,nz);
    }
}
void AircraftSlot::enter_cabin(const ContactSample& hit){
    if(!(hit.opening>0.) || !(hit.work>0.) || (hit.part!=Nose && hit.part!=Keel))return;
    if(structure.part(hit.part).detached)return;
    const auto heading=hit.impulse.normalized();
    const auto& bay=structure.part(Nose);
    const double width=2.*std::min(bay.half.x,bay.half.y);
    if(!(width>0.))return;
    // crush() leaves a fifth of the work at a patch as motion. That share
    // goes on inwards from the hole. It spreads with the square of the cosine
    // over the half space ahead, and a seated body takes what crosses it.
    constexpr double moving=.20,body=.42;
    for(int i=0;i<crew_count;++i){
        if(i==0 && escape.launched)continue;
        const Vec arm=structure.material_point(Nose,seat_eye(i)+torso)-hit.point;
        const double range2=arm.squared();
        const double ahead=std::max(0.,heading.dot(arm.normalized()));
        const double share=std::min(1.,1.5*ahead*ahead*body/(std::numbers::pi*(range2+body)));
        if(share<=0.)continue;
        const double shield=cover(structure,hit.part,hit.point,arm)*std::sqrt(range2)/width;
        auto& person=i?additional_crew[i-1]:structure.pilot();
        person.wound(moving*hit.work*share*std::exp(-shield));
    }
}
const WeatherSample& AircraftSlot::sample_air(const Mission& mission){
    auto& air=air_sample.emplace(wind_across(mission,geo(),life,frame(),spec.span_m,spec.length_m));
    air.north-=wake_air.centre.z;air.east+=wake_air.centre.x;air.up+=wake_air.centre.y;
    air.carried+=wake_air.carried;
    air.gradient.lateral+=wake_air.gradient.lateral;
    air.gradient.vertical+=wake_air.gradient.vertical;
    air.gradient.longitudinal+=wake_air.gradient.longitudinal;
    air.shear-=.5*spec.span_m*wake_air.gradient.lateral.y;
    return air;
}
void AircraftSlot::advance_free_body(Terrain& atlas,const Mission& mission) {
    auto& f=flight;
    const auto& gust=sample_air(mission);
    const Vec wind{initial.wind_east_mps+gust.east,gust.up,-initial.wind_north_mps-gust.north};
    const double observed_c=mission.temperature_at(life)-gust.cooling;
    const double density=air_column(f.altitude_m,gust.pressure_hpa,observed_c,initial.ground_m).density;
    const auto damage=failures();
    auto controls=systems.update(f,commands,damage);
    external_fuel(damage);
    Motion body=Motion::flight(f);
    const auto tanks=f.tanks_kg;
    // The residual integrator owns the fuel and takes leak and combustion
    // from the same finite inventory. A released wing never supplies a pump.
    for(int i=0;i<3;++i){
        const auto rate=controls.leak_kg_s[i]+systems.state().service_loss_kg_s[i];
        const double lost=std::min(f.tanks_kg[i],rate*fixed_dt);
        fuel_released_kg+=lost;
        f.tanks_kg[i]-=lost;
    }
    for(int i=0;i<spec.engine_count;++i){
        const auto& pod=structure.part(engine_part(i));
        if(!pod.active || pod.detached){f.engines[i]={};continue;}
        // Keep using the installed shafts, oil pump and casing. Closing
        // the stopcock only removes combustion. The incident air and
        // bearings still exchange work with each surviving rotor.
        const auto air=body.basis.body(body.point_velocity(pod.center)-wind)-
                       gust.gradient.at(pod.center-body.mass_center);
        dynamics.residual_engine(i,f,controls,air,density);
    }
    const auto remaining=f.tanks_kg;
    systems.settle_fuel(f);
    structure.release_line_fuel(f,systems.state(),damage);
    f.fuel_kg=0.;
    for(int i=0;i<3;++i){
        const double removed=tanks[i]-remaining[i];
        if(removed>0.){
            const auto& layout=fuel_tanks(spec);
            const double capacity=layout.tank[i].share*spec.fuel_capacity_kg;
            body.remove_mass(removed,dynamics.tank_position(i),layout.spread(i,capacity,tanks[i]));
        }
        f.fuel_kg+=f.tanks_kg[i];
    }
    // Moving fuel inside the residual aircraft changes its mass moments,
    // not its mass. Use the same source and destination as the transfer.
    const auto& centre=systems.state().tanks[2];
    for(int side=0;side<2;++side){
        const double kg=centre.body.received_kg[side];
        if(kg==0.)continue;
        const Vec from=centre.body.wing_station[side],to=centre.body.body_station[side];
        const Vec shift=(to-from)*(kg/body.mass);
        const Vec prior=body.inertia;
        body.inertia+=Motion::box_tensor(3.*kg,to-body.mass_center)
                     -Motion::box_tensor(3.*kg,from-body.mass_center)
                     -Motion::box_tensor(3.*body.mass,shift);
        body.omega.x*=prior.x/body.inertia.x;
        body.omega.y*=prior.y/body.inertia.y;
        body.omega.z*=prior.z/body.inertia.z;
        body.mass_center+=shift;
    }
    f.mass_kg=body.mass;
    const bool near=f.agl_m<spec.length_m+spec.span_m*.6;
    // The skin meets the ground one corner after another. If a step takes a
    // whole belly below the surface, the first corners stop the fall, the
    // rest turn that into spin, and the next step throws the aircraft back.
    const double travel=(body.omega.length()*spec.span_m+body.velocity.length())*fixed_dt;
    const int steps=std::clamp(int(std::ceil(travel/(near?.12:.44))),2,near?40:12);
    const double h=fixed_dt/steps;
    const Floor plane=near ? Floor::sample(atlas,geo()) : Floor{f.ground_m,{0,1,0},false};
    const Vec initial_vel=body.velocity,initial_omega=body.omega;
    bool grounded=false,strut=false;
    auto skin=collision_skin(structure,f,systems.state().controls.gear);
    bool remesh=false;
    // A cut changes the number of collision cells. Interior faces
    // behind other cells do not encounter an independent free stream.
    // Bound the projection on each axis by the surviving section's
    // silhouette. Otherwise crushing one cell into four multiplies lift.
    std::array<Vec,part_count> exposed{};
    auto project=[&]{
        exposed={};
        for(const auto& cell:skin){
            if(cell.rotor>=0)continue;
            const auto h=cell.bounds.half;
            exposed[cell.bounds.part]+=Vec{h.y*h.z,h.x*h.z,h.x*h.y};
        }
        for(int id=0;id<part_count;++id){
            const auto& p=structure.part(id);
            const Vec h=p.half;
            auto& s=exposed[id];
            s={saturate(h.y*h.z/std::max(1.e-9,s.x)),
               saturate(h.x*h.z/std::max(1.e-9,s.y)),
               saturate(h.x*h.y/std::max(1.e-9,s.z))};
        }
    };
    project();
    Structure::AirLoads flow;
    std::array<double,max_engines> shaft_torque{};
    flow.gradient=gust.gradient;
    for(int sub=0;sub<steps;++sub){
        body.velocity.y-=gravity*h;
        for(int i=0;i<spec.engine_count;++i){
            const auto& pod=structure.part(engine_part(i));
            if(pod.detached || pod.contained)continue;
            // Propeller torque is signed about the engine's forward
            // axis. A balanced contra-rotating pair cancels this couple.
            const double torque=-f.engines[i].torque_nm;
            body.omega.z+=torque*h/body.inertia.z;
            shaft_torque[i]+=torque/steps;
            const double thrust=f.engines[i].thrust_n;
            if(!thrust)continue;
            body.apply(pod.center,body.basis.world({0.,0.,-thrust*h}));
            flow.thrust_n[i]+=thrust/steps;
        }
        const auto floor=near && sub?plane.shifted(Vec::between(geo(),body.pos)):plane;
        MountReactions reactions{};
        if(remesh){
            skin=collision_skin(structure,f,systems.state().controls.gear);
            project();
            remesh=false;
        }
        for(const auto& cell:skin){
            const int id=cell.bounds.part;
            const auto& p=structure.part(id);
            if(!p.active || p.detached)continue;
            const bool gear=gear_part_id(id);
            if(gear && systems.state().controls.gear<.43)continue;
            const bool panel=(id>=RootL && id<=WingR) || (id>=StabL && id<=FinR);
            const Vec half=cell.bounds.half;
            const auto e=exposed[id];
            const Vec area{half.y*half.z*3.13*e.x,half.x*half.z*(panel?4.12:2.54)*e.y,
                           half.x*half.y*(panel?.571:.489)*e.z};
            for(int k=0;k<8;++k) {
                if(p.detached)break;
                const Vec local=cell.point[k];
                const Vec v=body.velocity;
                const Vec local_wind=wind+body.basis.world(gust.gradient.at(local-body.mass_center));
                // An active shaft already exchanges momentum with the
                // air. Keep the blade mesh for material contacts only.
                if(cell.rotor<0)airflow(body,local,area,local_wind,density,h/8.);
                Vec transmitted=(body.velocity-v)*body.mass;
                if(near && !floor.water) {
                    const Vec seat=structure.mount_open(id);
                    const auto contact=ground_contact(body,floor,structure,cell,local,h,reactions,&f,k);
                    remesh|=(structure.mount_open(id)-seat).squared()>0.;
                    const double impulse=contact.impulse.length();
                    if(impulse>1.e-7){
                        if(cell.rotor>=0)
                            dynamics.propeller_contact(cell.rotor,f.engines[cell.rotor].shaft_rpm,
                                                       structure.propeller_load(cell.rotor));
                        const auto impulse_body=body.basis.body(contact.impulse);
                        ground_load(id,contact,impulse_body);
                        // A sliding wreck still has a deformable skin.
                        // Do not average contacts from opposite ends into
                        // a single blow at the centre of the named part.
                        const double radius=std::clamp(std::sqrt(cell.area)*.36,.062,.42);
                        const double before=p.mass;
                        structure.crush(id,local,impulse_body,radius,contact.material_work(),
                                        cell.interval,cell.panel,cell.bearing_cell);
                        remesh|=p.mass!=before || p.detached || contact.blade_work>0.;
                        grounded=true;strut|=gear_part_id(id);
                    }
                }
                flow.add(id,local-p.center,body.basis.body(transmitted));
            }
        }
        // Dynamics retains its last aerodynamic solution at handover.
        // Reuse that datum, never the post-separation CG or pitch rate.
        surviving_airfoils(body,structure,flow,wind,density,h,&dynamics.state());
        if(near && floor.water) {
            interact_water(body,floor,skin,h,false);
            grounded|=water.contact;
        }
        // A yielding patch may still be closing. Its penetration is
        // part of the next pressure solve. Moving the entire aircraft
        // up by that distance would silently bypass the load path.
        body.integrate(h);
    }
    water_contact=grounded&&plane.water;
    if(water_contact && end==End::wreck)end=End::water;
    const Vec angles=body.attitude();
    body.write_mass(f);
    f.time=life+=fixed_dt;
    f.latitude_deg=body.pos.lat;f.longitude_deg=body.pos.lon;
    f.ground_m=atlas.surface(body.pos.lat,body.pos.lon);
    f.altitude_m=body.pos.alt;f.agl_m=f.altitude_m-f.ground_m;
    f.east_mps=body.velocity.x;f.north_mps=-body.velocity.z;f.climb_mps=body.velocity.y;
    f.roll_deg=-angles.z/radians;f.pitch_deg=angles.x/radians;f.heading_deg=wrap_deg(-angles.y/radians);
    f.p_rad_s=-body.omega.z;f.q_rad_s=body.omega.x;f.r_rad_s=-body.omega.y;
    // True body-frame normal load factor (proper acceleration along body up),
    // instead of world vertical climb rate which breaks under roll/pitch.
    const Vec proper=(body.velocity-initial_vel)/fixed_dt+Vec{0.,gravity,0.};
    f.acceleration=body.basis.body(proper);
    f.angular_accel=(body.omega-initial_omega)/fixed_dt;
    f.nz=f.acceleration.y/gravity;
    const auto air=body.basis.body(body.velocity-wind);
    f.alpha_deg=std::atan2(-air.y,-air.z)/radians;
    f.beta_deg=std::atan2(air.x,std::hypot(air.y,air.z))/radians;
    f.tas_mps=(body.velocity-wind).length();
    const auto column=air_column(f.altitude_m,gust.pressure_hpa,observed_c,initial.ground_m);
    f.cas_mps=f.tas_mps*std::sqrt(column.density/1.225);
    f.static_pressure_pa=column.pressure_pa;
    f.qbar_pa=.5*column.density*f.tas_mps*f.tas_mps;
    f.static_air_c=column.temperature_c;
    f.sound_mps=column.sound_mps;
    f.mach=f.tas_mps/f.sound_mps;
    f.wow=grounded;f.on_gear=strut;f.wheels={};
    f.aero_force={};
    Vec torque{};
    for(int i=0;i<part_count;++i){
        f.aero_force+=flow.force[i];
        torque+=flow.moment[i]+(structure.part(i).center-body.mass_center).cross(flow.force[i]);
    }
    f.aero_drag_n=-f.aero_force.dot(air)/std::max(.01,f.tas_mps);
    f.aero_normal_n=f.aero_force.y;
    f.aero_roll_nm=-torque.z;
    f.aero_pitch_nm=torque.x;
    f.aero_yaw_nm=-torque.y;
    // Transmit the shaft couple to the mounts once. The aerodynamic
    // instrument above reports airframe loads without engine reactions.
    for(int i=0;i<spec.engine_count;++i)flow.moment[engine_part(i)].z+=shaft_torque[i];
    residual_flow=flow;
}

// Reads and writes this aircraft alone, like resolve_structure().
void AircraftSlot::resolve_free_body(){
    auto& f=flight;
    auto controls=systems.state().controls;
    structure.residual(f,systems.state(),residual_flow,&elastic);
    // The residual solve has just rebuilt the deformed material rails.
    // Carry their actual positions into telemetry and the lever arm of
    // any subsequent release. No second FDM force is applied here.
    align_stores(controls);
    equipment.update(f,systems.state(),structure,commands.gear_down);
    advance_fans();
    advance_scanners();
    condition_crew();
    update_wheels();
}
} // namespace aircombat
