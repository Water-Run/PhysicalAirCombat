// SPDX-License-Identifier: GPL-3.0-or-later
#include "frame_jobs.hpp"
#include "trial_reference.hpp"
#include "participants.hpp"
#include <aircombat/bench.hpp>
#include <aircombat/gear.hpp>
#include <aircombat/interface.h>
#include <aircombat/flight.hpp>
#include <aircombat/weather_kinds.hpp>
#include <aircombat/weapon_effects.hpp>
#include <json.hpp>
#include <algorithm>
#include <cmath>
#include <charconv>
#include <string_view>
#include <cstdlib>
#include <cstring>
#include <memory>
#include <string>

namespace aircombat {
namespace {
using json=nlohmann::json;
constexpr int protocol=1;

double rounded(double v,double k=10000.) {
    if(!std::isfinite(v))throw std::runtime_error("Non-finite frame value");
    return std::round(v*k)/k;
}
json location(Geo point){
    return json::array({rounded(point.lat,1.e8),rounded(point.lon,1.e8),rounded(point.alt,1000)});
}
json vector(Vec v) {
    return json::array({rounded(v.x),rounded(v.y),rounded(v.z)});
}
double scalar(const json& v,double a,double b) {
    if(v.is_boolean())return v.get<bool>()?1:0;
    if(!v.is_number())throw std::invalid_argument("Expected numeric argument");
    const double x=v.get<double>();
    if(!std::isfinite(x) || x<a || x>b)throw std::invalid_argument("Argument outside permitted range");
    return x;
}
int integer(const json& v,int a,int b) {
    if(!v.is_number_integer())throw std::invalid_argument("Expected integer argument");
    return static_cast<int>(scalar(v,a,b));
}
int optional_index(const json& j,const char* key,int fallback,int hi) {
    auto it=j.find(key);
    return it==j.end()?fallback:integer(*it,0,hi);
}

template<class Configuration>
void read_stations(const json& j,Configuration& m){
    const auto& spec=airframe(m.aircraft);
    if(auto it=j.find("gunBelts");it!=j.end()){
        const auto& feeds=gun_mount(spec.id).feeds;
        const auto count=std::count_if(feeds.begin(),feeds.end(),[](const auto& feed){return feed.type>0;});
        if(!it->is_array() || it->size()!=size_t(count))
            throw std::invalid_argument("Ammunition selection must match installed feeds");
        for(size_t i=0;i<it->size();++i)
            m.gun_belts[i]=RoundKind(integer(it->at(i),0,int(RoundKind::incendiary)));
    }
    if(auto it=j.find("stations");it!=j.end()){
        if(!it->is_array() || (it->size()!=standard_stations && int(it->size())!=spec.station_count()))
            throw std::invalid_argument("Station count incompatible with airframe");
        auto& fit=m.fit.emplace();
        fit.fill(Weapon::none);
        for(int i=0;i<int(it->size());++i){
            auto w=Weapon(integer(it->at(i),0,int(Weapon::count)-1));
            // J-8I plans used 12 as a proxy for the B variant. This is
            // deliberately limited to the original four Finback rails.
            if(spec.id=="J-8I" && i<4 && w==Weapon::pl2)w=Weapon::pl2b;
            // Six-slot Eagle plans predate the two forward fuselage
            // stations. Transfer their old Sparrow pair to those empty
            // stations on the same side. Never overwrite an explicit slot.
            const bool legacy=spec.id=="F-15C" && it->size()==standard_stations;
            const int slot=legacy && i<2 && w==Weapon::aim7?6+i:i;
            if(!Avionics::accepts(spec,slot,w))
                throw std::invalid_argument("Store incompatible with selected station");
            fit[slot]=w;
        }
    }
    m.center_tank=Weapon(optional_index(j,"centerTank",0,int(Weapon::count)-1));
    if(m.center_tank!=Weapon::none && !Avionics::accepts(spec,spec.center_index(),m.center_tank))
        throw std::invalid_argument("Incompatible centreline tank");
    if(auto it=j.find("wingTanks");it!=j.end()){
        if(!it->is_array() || it->size()!=2)throw std::invalid_argument("Expected a left/right tank pair");
        for(int i=0;i<2;++i){
            auto w=Weapon(integer(it->at(i),0,int(Weapon::count)-1));
            // J-8I plans used 12 as a proxy for the B variant. This is
            // deliberately limited to the original four Finback rails.
            if(spec.id=="J-8I" && i<4 && w==Weapon::pl2)w=Weapon::pl2b;
            if(w!=Weapon::none && (spec.center_index()==spec.station_count() ||
                    !Avionics::accepts(spec,spec.station_count()+i,w)))
                throw std::invalid_argument("Incompatible wing tank carrier");
            m.wing_tanks[i]=w;
        }
    }
    if(j.contains("externalFuel"))m.external_fuel=scalar(j.at("externalFuel"),0.,1.);
}

Mission parse_mission(const json& j,const Chart& chart) {
    if(!j.is_object()) throw std::invalid_argument("Expected mission settings");
    Mission m;
    m.scenario=Scenario(optional_index(j,"scenario",0,int(Scenario::acm)));
    if(m.scenario==Scenario::duel)m.original_duel=optional_index(j,"duelLayout",1,1)==0;
    m.wing_wakes=optional_index(j,"wingWake",1,1)!=0;
    m.weather=Weather(optional_index(j,"weather",1,int(weather_kinds.size())-1));
    if(j.contains("weatherSeed"))m.weather_seed=optional_index(j,"weatherSeed",0,10000000);
    if(j.contains("cover"))m.cover=scalar(j.at("cover"),0.,1.);
    m.runway=optional_index(j,"runway",0,int(runways().size())-1);
    m.loadout=optional_index(j,"loadout",0,3);
    m.livery=optional_index(j,"livery",0,7);
    m.opponent_loadout=optional_index(j,"opponentLoadout",0,3);
    m.players=optional_index(j,"players",1,8);
    auto& test=m.test;
    test.kind=TestConditions::Kind(optional_index(j,"sandbox",0,5));
    if(test.kind!=TestConditions::Kind::off){
        if(m.players!=1 || m.scenario!=Scenario::free)throw std::invalid_argument("Independent trial required");
        test.touchdown=j.value("testTouchdown",false);
        test.on_final=j.contains("testFinalDistanceM");
        if(test.touchdown && test.on_final)
            throw std::invalid_argument("Choose either final approach or touchdown");
        if(test.on_final)
            m.final_distance_m=scalar(j.at("testFinalDistanceM"),1800.,18000.);
        test.height=scalar(j.value("testHeight",test.on_final?235.:35.),test.touchdown?0.:4.,12000.);
        test.speed=scalar(j.value("testSpeed",160.),25.,470.);
        const double vertical_limit=std::min(180.,test.speed*.97);
        test.sink=scalar(j.value("testSink",0.),-vertical_limit,vertical_limit);
        test.along=scalar(j.value("testAlong",0.),-60.,60.);
        test.flaps=scalar(j.value("testFlaps",0.),0.,1.);
        test.power=scalar(j.value("testPower",.485),0.,1.);
        test.bank=scalar(j.value("testBank",0.),-180.,180.);
        test.pitch=scalar(j.value("testPitch",0.),-85.,85.);
        test.offset=scalar(j.value("testOffset",0.),-60.,60.);
        test.vertical=scalar(j.value("testVertical",0.),-60.,60.);
        test.relative_speed=scalar(j.value("testRelative",130.),5.,900.);
        test.direction=optional_index(j,"testDirection",0,3);
        test.sea=j.value("testSea",false);
        if((test.on_final || test.touchdown) && test.sea)
            throw std::invalid_argument("A runway start is incompatible with a water trial");
        test.gear=test.touchdown || j.value("testGear",test.on_final);
        test.crossing=j.value("testPair",false);
        test.cold=j.value("testCold",false);
        if(test.crossing && (test.kind!=TestConditions::Kind::flight || test.sea))
            throw std::invalid_argument("Invalid crossing trial");
        if(test.crossing && j.contains("testPeer")){
            auto& b=test.peer.emplace();
            b.aircraft=j.at("testPeer").get<std::string>();
            airframe(b.aircraft);
            if(j.contains("testPeerGear"))test.peer_gear=j.at("testPeerGear").get<bool>();
            if(j.contains("testPeerFlaps"))test.peer_flaps=scalar(j.at("testPeerFlaps"),0.,1.);
            if(j.contains("testPeerPower"))test.peer_power=scalar(j.at("testPeerPower"),0.,1.);
            if(j.contains("testPeerFuelKg"))test.peer_fuel_kg=scalar(j.at("testPeerFuelKg"),0.,airframe(b.aircraft).fuel_capacity_kg);
            b.speed=scalar(j.value("testPeerSpeed",test.speed),25.,470.);
            b.sink=scalar(j.value("testPeerSink",0.),-180.,180.);
            b.heading=scalar(j.value("testAspect",180.),-180.,180.);
            b.bank=scalar(j.value("testPeerBank",0.),-180.,180.);
            b.pitch=scalar(j.value("testPeerPitch",test.pitch),-85.,85.);
            b.lead=scalar(j.value("testLead",1.),.1,4.);
            if(std::abs(b.sink)>.97*b.speed)throw std::invalid_argument("Invalid peer vertical speed");
        }
        if(test.kind>=TestConditions::Kind::cannon){
            if(j.contains("testAzimuth"))test.azimuth=scalar(j.at("testAzimuth"),-180.,180.);
            test.elevation=scalar(j.value("testElevation",0.),-90.,90.);
            test.distance=scalar(j.value("testRange",0.),0.,1000.);
            if(test.distance>test.relative_speed*9.)throw std::invalid_argument("Run-in too long");
            if(test.kind==TestConditions::Kind::cannon){
                test.gun=optional_index(j,"testGun",0,gun_type_count()-1);
                test.round_kind=RoundKind(optional_index(j,"testRoundKind",0,int(RoundKind::incendiary)));
                test.gun_air=j.value("testGunAir",false);
                if(j.contains("testRoundCount"))test.rounds=integer(j.at("testRoundCount"),1,64);
                if(j.contains("testRoundDensity"))test.rounds_per_m2=scalar(j.at("testRoundDensity"),.1,100.);
            }
            if(test.kind!=TestConditions::Kind::cannon && j.contains("testWeapon")){
                test.model=Weapon(integer(j.at("testWeapon"),2,int(Weapon::count)-1));
                if(!payload(test.model))
                    throw std::invalid_argument("Invalid trial body");
            }
            test.contact_only=j.value("testContact",false);
        }
    }
    m.seed=optional_index(j,"seed",20,10000000);
    m.aircraft=j.value("aircraft",m.aircraft);
    if(const auto it=j.find("participants");it!=j.end()){
        if(!it->is_array() || it->size()<2 || it->size()>8)
            throw std::invalid_argument("Expected 2 to 8 local participants");
        for(const auto& row:*it){
            if(!row.is_object())throw std::invalid_argument("Expected a participant object");
            auto& member=m.participants.emplace_back();
            member.aircraft=row.at("aircraft").get<std::string>();
            member.team=integer(row.at("team"),0,1);
            member.control=Control(optional_index(row,"control",int(Control::computer),int(Control::computer)));
            member.loadout=optional_index(row,"loadout",0,3);
            member.fuel=scalar(row.value("fuel",.75),0.,1.);
            if(row.contains("rightM"))member.right_m=scalar(row.at("rightM"),-12500.,12500.);
            if(row.contains("trailM"))member.trail_m=scalar(row.at("trailM"),-12500.,12500.);
            if(row.contains("upM"))member.up_m=scalar(row.at("upM"),-3000.,3000.);
            if(row.contains("speedMps"))member.speed_mps=scalar(row.at("speedMps"),105.,405.);
            read_stations(row,member);
        }
    }else read_stations(j,m);
    m.opponent=j.value("opponent",m.opponent);
    m.wingman=j.value("wingman",m.wingman);
    m.opposing_wingman=j.value("opposingWingman",std::string{});
    if(j.contains("finalDistanceM")){
        if(m.scenario!=Scenario::approach || test.kind!=TestConditions::Kind::off || m.players!=1)
            throw std::invalid_argument("Approach distances require a local final approach");
        m.final_distance_m=scalar(j.at("finalDistanceM"),1800.,18000.);
    }
    if(auto it=j.find("airStart");it!=j.end()){
        const bool placed=it->contains("latitude")||it->contains("longitude")||it->contains("heading");
        const bool runway_bound=m.scenario==Scenario::cold || m.scenario==Scenario::runway || m.scenario==Scenario::approach;
        const bool trial=test.kind!=TestConditions::Kind::off;
        if(!it->is_object() || m.players!=1 || runway_bound ||
            (trial && (!placed || test.on_final || test.touchdown)) ||
            (!placed && m.scenario!=Scenario::free && m.scenario!=Scenario::formation && m.scenario!=Scenario::duel))
            throw std::invalid_argument("Air start is incompatible with this mission");
        auto& start=m.airborne.emplace();
        start.height=trial?test.height:scalar(it->value("height",2410.),480.,14600.);
        start.speed=trial?test.speed:scalar(it->value("speed",170.),105.,405.);
        start.lateral=scalar(it->value("lateral",145.),14.,980.);
        start.trail=scalar(it->value("trail",154.),0.,1400.);
        start.step=scalar(it->value("step",9.),-85.,85.);
        // Older roster and non-map presets omitted this field and used
        // 5025 m. A new map origin must keep the chosen scenario's spacing.
        double gap=5025.;
        if(placed){
            if(m.scenario==Scenario::duel && m.participants.empty() && !m.original_duel)gap=5750.;
            if(m.scenario==Scenario::acm)gap=1725.;
            if(m.scenario==Scenario::intercept)gap=22500.;
            if(m.scenario==Scenario::bvr || m.scenario==Scenario::formation_bvr)gap=32000.;
        }
        start.separation=scalar(it->value("separation",gap),600.,32000.);
        start.offset=scalar(it->value("offset",475.),-12500.,12500.);
        if(placed){
            if(!it->contains("latitude") || !it->contains("longitude"))
                throw std::invalid_argument("A map start requires a complete position");
            // departure() tests the actual heading, speed and lateral clearance.
            // A fixed degree inset rejected inward flights near the chart edge.
            start.location=Geo{scalar(it->at("latitude"),chart.south,chart.north),
                               scalar(it->at("longitude"),chart.west,chart.east),0.};
            start.heading=scalar(it->value("heading",0.),0.,360.);
            start.sea_level=it->value("seaLevel",false);
            start.fixed_altitude=it->value("fixedAltitude",true);
        }
    }
    m.hour=j.value("hour",16.5);
    m.fuel=j.value("fuel",.75);
    if(j.contains("humidity"))m.humidity=scalar(j.at("humidity"),0.,100.);
    m.assist=j.value("assist",true);
    m.assist_level=optional_index(j,"assistLevel",m.assist?2:0,6);
    m.assist=m.assist && m.assist_level!=0;
    m.bare_controls=j.value("bareControls",false);
    m.sea_share=scalar(j.value("seaShare",1.),0.,1.);
    m.initial_health=scalar(j.value("initialHealth",1.),.01,1.);
    m.life_hours=scalar(j.value("lifeHours",0.),0.,300000.);
    m.wear_mode=optional_index(j,"wearMode",0,2);
    m.reliability=optional_index(j,"reliability",0,3);
    m.environment_rate=scalar(j.value("environmentRate",1.),0.,200.);
    m.pilot_tolerance=scalar(j.value("pilotTolerance",1.),0.,2.5);
    m.crew_injury=optional_index(j,"crewInjury",1,1)!=0;
    if(j.contains("flightConvenience"))m.convenience=j.at("flightConvenience").get<bool>();
    m.physics_hz=std::clamp(j.contains("physicsHz")?integer(j.at("physicsHz"),min_physics_hz,max_physics_hz):live_physics_hz,min_physics_hz,max_physics_hz);
    if(m.pilot_tolerance>0. && m.pilot_tolerance<.5)throw std::invalid_argument("Invalid pilot tolerance");
    if(j.contains("wind_north") && j.contains("wind_east")){
        m.measured=true;
        m.wind_north=scalar(j.at("wind_north"),-105.,105.);
        m.wind_east=scalar(j.at("wind_east"),-105.,105.);
        m.temperature=scalar(j.at("temperature"),-80.,65.);
        m.pressure_msl=scalar(j.at("pressure_msl"),820.,1100.);
    }
    m.validate_participants();
    if(m.players==0 || m.hour>=24 || m.hour<0 || m.fuel<0 || m.fuel>1)
        throw std::invalid_argument("Invalid scenario options");
    return m;
}
InputFrame parse_input(const json& frame,const AircraftSlot& a) {
    if(!frame.is_object())throw std::invalid_argument("Expected axis snapshot");
    InputFrame result;
    result.source=InputSource(optional_index(frame,"source",0,6));
    if(frame.contains("pose") && !frame.at("pose").is_null())result.source=InputSource::inertial;
    auto& t=result.touch;
    t.throttle=frame.contains("throttle")?scalar(frame["throttle"],0,1):a.input.touch.throttle;
    if(frame.contains("yaw"))t.yaw=scalar(frame["yaw"],-1,1);
    if(frame.contains("roll") && !frame["roll"].is_null())t.roll=scalar(frame["roll"],-1,1);
    if(frame.contains("pitch") && !frame["pitch"].is_null())t.pitch=scalar(frame["pitch"],-1,1);
    if(frame.contains("brake"))result.brakes=scalar(frame["brake"],0,1);
    if(frame.contains("brake_left"))result.brake_left=scalar(frame["brake_left"],0,1);
    if(frame.contains("brake_right"))result.brake_right=scalar(frame["brake_right"],0,1);
    if(frame.contains("split")){
        result.differential_levers=true;
        result.lever_split=scalar(frame["split"],-1.,1.);
    }
    result.cannon=frame.value("cannon",false);
    result.runup=frame.value("runup",false);
    result.overrule=frame.value("overrule",false);
    result.center=frame.value("center",false);
    result.trigger=frame.value("trigger",false);
    if(frame.contains("pose") && !frame["pose"].is_null()){
        const auto& p=frame.at("pose");
        if(!p.is_array() || p.size()!=2) throw std::invalid_argument("Expected [bank,elevation] radians");
        result.pose=MotionSample{0.,scalar(p[0],-3.15,3.15),scalar(p[1],-3.15,3.15)};
    }
    return result;
}

json escape_results(const AircraftSlot& a) {
    const auto& seat=a.escape;
    json state{{"available",seat.fitted},{"ready",a.escape_ready()},{"presses",seat.presses},{"lastPress",seat.last_press},{"phase",int(seat.phase)},
        {"handle",rounded(seat.handle)},{"hoodAway",seat.hood_lost},{"launched",seat.launched},{"released",seat.separated}};
    if(seat.hood_lost){
        state["hood"]=location(seat.hood.point);
        state["angles"]=vector(seat.angles);
        state["age"]=rounded(seat.time);
    }
    if(seat.launched){
        state["chair"]=location(seat.seat.point);
        state["person"]=location(seat.person.point);
        state["up"]=vector(seat.axis);
        state["right"]=vector(seat.right);
        state["speed"]=vector(seat.person.velocity);
        state["inflation"]=rounded(seat.inflation);
        state["line"]=rounded(seat.line);
        state["load"]=rounded(seat.load);
        state["peak"]=rounded(seat.peak);
        state["impact"]=rounded(seat.touchdown);
        state["wet"]=seat.wet;
        state["chairTime"]=rounded(seat.chair_time);
        state["boost"]=rounded(seat.burn);
        state["drogue"]=rounded(seat.drogue);
        state["stabilizers"]=fit_for(a.spec).drogues;
        state["canopyArea"]=fit_for(a.spec).canopy;
    }
    return state;
}
double air_density(const FlightState& f){
    return store_air_density(f);
}
// Inspection overlay only. Approximate air recovery heating on an unpowered
// store, not an independent thermal solver or a measured surface temperature.
double recovery_heat(double ambient_c,double airspeed_squared){
    return rounded(saturate((ambient_c+50.+.85*airspeed_squared/2010.)/700.));
}
template<typename T>
json leg_series(const AircraftSlot& a,const T& values){
    json out=json::array();
    for(int i=0;i<a.spec.leg_count;++i)out.push_back(values[i]);
    return out;
}

// Seats belong to the material of the floor beam underneath the rails.
// Index in the original nose grid even when a fragment has a different CG.
// Each occupied floor tile has exactly one owner, including replay seeks.
template<class Present>
unsigned seat_attachments(const AircraftSlot& a,Present present){
    const auto& shell=a.structure.part(Nose);
    unsigned mask=0;
    for(int j=0;j<a.crew_count;++j){
        if(!j && a.escape.launched)continue;
        const int tile=MaterialGrid::at(shell,a.seat_eye(j)+Vec{0.,-.72,.045});
        if(present(tile))mask|=1u<<j;
    }
    return mask;
}

bool systems_active(const AircraftSlot& a){
    return a.alive() || a.end==End::wreck || a.end==End::water;
}

EngineStage motor_stage(const AircraftSlot& a,int index){
    // The force integrator can change without a change in engine state.
    // A released motor belongs to its own body even before the next tick.
    if(!systems_active(a) || a.structure.part(engine_part(index)).detached)return EngineStage::failed;
    return a.systems.state().engines[index].stage;
}

json pose(const AircraftSlot& a,bool detail=true,bool remote=false) {
    auto& f=a.flight;
    auto& s=a.systems.state();
    auto& ctrl=s.controls;
    auto& flex=a.elastic.state();
    auto& v=a.avionics;
    const bool cabin_power=systems_active(a) && s.powered && a.aboard() &&
                           !a.structure.exhausted();
    json mounts=json::array(), damage=json::array(), engines=json::array(), store_damage=json::array();
    int center_tank=0;
    std::array<int,2> wing_tanks{};
    double external_kg=0.,capacity_kg=0.,flow_kg_s=0.,leak_kg_s=0.;
    const int carriers=v.visible_count(a.spec);
    for(int j=0;j<carriers;++j){
        const auto& m=v.mounts[j];
        const auto& p=a.structure.part(Pylon0+j);
        mounts.push_back({int(m.store),int(m.state),rounded(m.phase),rounded(p.load_factor),
                          rounded(p.integrity()),vector(p.applied_load),
                          m.attached()?m.weight_kg:0.,vector(m.location)});
        if(m.attached() && (m.damage.strain[0]+m.damage.strain[1]+m.damage.strain[2])>0.)
            store_damage.push_back({j,rounded(m.damage.strain[0]),rounded(m.damage.strain[1]),rounded(m.damage.strain[2])});
        if(!m.tank())continue;
        const bool attached=m.attached();
        auto& row=mounts.back();
        row.push_back(attached?rounded(m.fuel_kg,1.e5):0.);
        row.push_back(m.capacity_kg);
        row.push_back(attached?rounded(m.transfer_kg_s,1.e5):0.);
        row.push_back(attached?rounded(m.leak_kg_s,1.e5):0.);
        if(!attached)continue;
        if(detail && !remote){
            json wall{{"openingM2",rounded(m.wall.area_m2,1.e8)},{"apparentG",vector(m.wall.apparent)}};
            if(m.wall.area_m2>0.)wall["outlet"]=vector(m.wall.aperture);
            row.push_back(std::move(wall));
        }
        if(m.side==2)center_tank=int(m.store);
        else wing_tanks[m.side]=int(m.store);
        external_kg+=m.fuel_kg;
        capacity_kg+=m.capacity_kg;
        flow_kg_s+=m.transfer_kg_s;
        leak_kg_s+=m.leak_kg_s;
    }
    for (int i=0;i<a.spec.engine_count;++i){
        const auto& mount=a.structure.part(engine_part(i));
        engines.push_back({rounded(f.engines[i].n1/100.),rounded(f.engines[i].nozzle),
                           rounded(f.engines[i].afterburner?f.engines[i].augment_fraction:0.),
                           rounded(f.engines[i].n2/100.),int(motor_stage(a,i)),
                           rounded(f.engines[i].fuel_kg_h,10.),rounded(a.structure.effects().engine_health[i]),
                           rounded(f.engines[i].thrust_n,10.),rounded(f.engines[i].shaft_rpm,10.),
                           rounded(f.engines[i].blade_deg,10.),rounded(f.engines[i].prop_angle),rounded(f.engines[i].egt_c,10.),
                           rounded(2.*mount.half.x),mount.detached,rounded(a.fan_phase[i],1.e5)});
        if(a.spec.units[i].paired){
            engines.back().push_back(rounded(s.engines[i].lever));
            json radii=json::array();
            bool damaged=false;
            for(int blade=0;blade<a.spec.units[i].blades;++blade){
                const double limit=a.structure.blade_tip(i,blade);
                damaged|=limit<1.;
                radii.push_back(rounded(limit*.5*a.spec.units[i].diameter,1.e5));
            }
            if(damaged)engines.back().push_back(std::move(radii));
        }
    }
    for (int i=0;i<part_count;++i) {
        const auto& p=a.structure.part(i);
        if(!p.active || (a.structure.section_health(i)>.9999 && p.opened_m2==0. && p.plastic_loss==0. && !p.bent && p.fire==0 && p.mist==0 && p.plume_w<.5 && !p.exhaust.received_j))continue;
        json section{{"id",i},{"health",rounded(a.structure.section_health(i))},{"lostSkin",rounded(a.structure.missing(i))},{"plastic",rounded(p.plastic_loss,1.e6)},{"detached",p.detached},{"fire",rounded(p.fire)}};
        if(p.opened_m2>0.)section["openedM2"]=rounded(p.opened_m2,1.e6);
        if(p.contained)section["contained"]=true;
        if(p.exhaust.received_j>0.){
            const auto& spot=p.exhaust;
            section["jetHeat"]={{"site",vector(spot.center)},{"areaM2",rounded(spot.area,1.e6)},
                {"riseK",rounded(spot.rise(section_material(a.spec,i).density))},{"charM2",rounded(spot.char_m2,1.e6)},
                {"receivedJ",rounded(spot.received_j)},{"storedJ",rounded(spot.stored_j)},{"lostJ",rounded(spot.lost_j)}};
        }
        // The room protocol omits the full per-frame deformation texture.
        // Keep the bounded, undeformed skin openings for remote observers.
        if(remote && p.opened_m2>0. && i<Pylon0){
            section["skinOrigin"]=vector(p.center);
            auto& patches=section["openings"]=json::array();
            for(const auto& cut:a.structure.openings(i)){
                const auto v=cut.center;
                patches.push_back({rounded(v.x),rounded(v.y),rounded(v.z),rounded(cut.radius,1.e5)});
            }
        }
        if(p.breached || p.fire>.001 || p.mist>.001 || p.plume_w>=.5){
            section["breach"]=vector(p.breached?p.breach:p.center);
            section["heat"]=rounded(p.heat);
            section["mist"]=rounded(p.mist);
            section["mistKg"]=rounded(p.mist_kg,1.e6);
            section["burnKgS"]=rounded(p.burn_kg_s,1.e6);
            section["burnW"]=rounded(p.burn_kg_s*jet_fuel_heat_j_kg,1.);
            section["plumeW"]=rounded(p.plume_w,1.);
            section["hotGasKg"]=rounded(p.hot_products_kg,1.e5);
            section["airDensity"]=rounded(air_density(a.flight),1.e5);
            // The fire source can be inside the tube. Outside observers
            // see airborne products at an actual break or at the outlet.
            if(p.fire>.001 || p.plume_w>=.5){
                Vec vent=p.breached?p.breach:p.center;
                if(!p.breached || p.opened_m2<.0001)vent.z=p.center.z+p.half.z;
                // A broken casing vents at the recorded opening. Only
                // an enclosed installation routes fire to its outlet.
                if(!p.breached || p.opened_m2<.0001)for(int k=0;k<a.spec.engine_count;++k)if(i==engine_part(k)){
                    const auto ref=a.spec.units[k].point;
                    vent=p.internal_engine?ref:p.center+Vec{0.,0.,p.half.z};
                    break;
                }
                section["vent"]=vector(a.structure.material_point(i,vent));
            }
        }
        if(p.bent && !p.detached) {
            section["center"]=vector(p.center);section["half"]=vector(p.half);
            auto& displacement=section["offsets"]=json::array();
            for(const auto& d:p.delta)displacement.push_back(vector(d));
        }
        damage.push_back(std::move(section));
    }
    const auto mode=[](const WingFlex& wing){
        return json::array({rounded(wing.bend_m,1.e5),rounded(wing.second_m,1.e5),rounded(wing.twist_rad,1.e5)});
    };
    json kinematics=json::array(),spin=json::array(),steering=json::array(),rolling=json::array();
    // Preserve the six-channel mechanism packet on earlier aircraft.
    for(int i=0;i<std::max(6,a.spec.leg_count);i++){
        if(i<a.spec.leg_count){
            spin.push_back(rounded(a.rotation[i]));
            steering.push_back(rounded(f.wheels[i].steer_rad,1.e6));
            rolling.push_back(rounded(f.wheels[i].speed_mps));
        }
        const auto pose=gear_pose(a.spec,i,i<a.spec.leg_count?a.leg_travel[i]:ctrl.gear,a.strut_travel[i]);
        json angles=pose.angles();
        if(const auto* leg=gear_leg(a.spec.id,i);leg && leg->axles>1)angles.push_back(pose.bogie_pitch);
        kinematics.push_back(std::move(angles));
    }
    json rail=json::array(), servos=json::array(), forces=json::array(), panels=json::array(), ailerons=json::array(), sheets=json::array();
    for(const auto& j:a.water_jets())if(j.kg_s>2.)sheets.push_back({j.key,vector(j.at),vector(j.velocity),vector(j.reach),rounded(j.kg_s,10.),rounded(j.level)});
    for(int side=0;side<2;++side){
        const auto& wing=a.structure.wing_state(side);
        auto& points=rail.emplace_back(json::array());
        if(detail)for(const auto& edge:wing.edge){
            // Integer displacements at 0.1 mm resolution. The monotonic
            // material station is part of the mesh, not sent per frame.
            for(Vec d:{edge.front,edge.rear})for(double v:{d.x,d.y,d.z})
                points.push_back(static_cast<int>(std::round(v*10000.)));
        }
        servos.push_back({rounded(wing.flap.angle),rounded(wing.aileron.angle),
                          rounded(wing.slat.angle),rounded(wing.elevator.angle),rounded(wing.rudder.angle)});
        // Each of several roll surfaces: its ends and its angle.
        const auto& roll=a.structure.ailerons();
        auto& turned=ailerons.emplace_back(json::array());
        if(roll.count()>1)for(int i=0;i<roll.count();++i)
            for(double v:{roll.data().segment[i].inner,roll.data().segment[i].outer,a.structure.aileron(side,i).angle})
                turned.push_back(rounded(v));
        auto& raised=panels.emplace_back(json::array());
        // Span station of the middle of each panel and its angle.
        const auto& bank=a.structure.spoilers();
        for(int i=0;i<bank.count();++i){
            raised.push_back(rounded(.5*(bank.data().panel[i].inner+bank.data().panel[i].outer)));
            raised.push_back(rounded(wing.spoiler[i].angle));
        }
        if(detail)forces.push_back({rounded(wing.fraction),rounded(wing.normal,1.),
                        rounded(wing.drag,1.),rounded(wing.moment,1.),rounded(wing.control),
                        rounded(wing.actuator_watts,1.),rounded(wing.aileron.moment,10.),
                        rounded(wing.aileron.torque,10.),wing.aileron.jammed});
    }
    // Read only: the solved duct of each engine, absent where no duct is solved.
    json inlet_flow=json::array();
    const bool fitted=intake::fit(a.spec.id)!=nullptr;
    if(fitted || std::any_of(s.exhaust.begin(),s.exhaust.end(),[](const auto& gas){return gas.received_j>0.;}))
    for(int i=0;i<a.spec.engine_count;++i){
        json row=json::object();
        if(fitted){
            const auto& duct=s.intake[i];
            row={{"recovery",rounded(duct.recovery,1.e4)},{"distortion",rounded(duct.distortion,1.e3)},
                 {"margin",rounded(duct.margin,1.e3)},{"surge",rounded(duct.surge,1.e3)}};
        }
        const auto& gas=s.exhaust[i];
        if(gas.received_j>0.){
            row["jetJ"]=rounded(gas.received_j);
            row["riseK"]=rounded(gas.rise_k);
            row["uneven"]=rounded(gas.uneven);
        }
        inlet_flow.push_back(std::move(row));
    }
    const auto& floor=a.structure.volume(Nose);
    json result={
        {"nz",rounded(f.nz)},{"pilotState",a.escape.launched?a.escape.crew.condition():a.structure.pilot().condition()},
        {"seatedMask",a.structure.part(Nose).detached?0u:
            seat_attachments(a,[&](int tile){return floor.strain[tile]<1.f;})},
        {"cabinPa",rounded(a.cabin.pressure_pa,1.)},{"oxygenMasks",a.cabin.released},{"maskDrop",vector(a.cabin.drop)},
        {"cabinM3",a.cabin.volume},{"cabinInKgS",a.cabin.inlet_kg_s},{"cabinOutKgS",a.cabin.outlet_kg_s},
        {"cabinReliefKgS",a.cabin.relief_kg_s},
        {"qbar",rounded(f.qbar_pa,10.)},{"recoveryHeat",recovery_heat(f.static_air_c,f.tas_mps*f.tas_mps)},
        {"mach",rounded(f.mach)},
        {"finSupport",{rounded(a.structure.fin_support(FinL)),
                       a.spec.twin_fin?rounded(a.structure.fin_support(FinR)):-1.}},
        {"slot",a.id},{"id",a.model()},{"escape",escape_results(a)},{"team",a.team},{"end",int(a.end)},
        {"finishAge",rounded(-std::expm1(-a.hours_at_start/std::max(1.,a.spec.service_hours>0.?a.spec.service_hours:10000.)))},
        {"crush",rounded(a.end==End::shattered?a.impact_kj_kg:a.crush_joules/std::max(1.,f.mass_kg)*.001)},
        {"water",a.water_contact},{"waterline",rounded(a.water.surface)},{"waterPeakPa",rounded(a.water.peak_pa)},
        {"spray",std::move(sheets)},
        {"integrity",rounded(a.structure.integrity(),10000.)},{"impact",vector(a.impact_site)},{"entry",vector(a.entry_velocity)},
        {"rails",std::move(rail)},{"servos",std::move(servos)},{"ailerons",std::move(ailerons)},{"spoilers",std::move(panels)},{"loads",std::move(forces)},
        {"aero",{rounded(f.aero_normal_n,1.),rounded(f.aero_drag_n,1.),rounded(f.aero_roll_nm,1.),
                 rounded(f.aero_pitch_nm,1.),rounded(f.aero_yaw_nm,1.)}},
        {"alarm",cabin_power?int(a.equipment.alerts().active):0},
        {"alarmAge",rounded(a.equipment.alerts().age,100.)},{"eye",vector(a.spec.eye)},
        {"position",location(a.geo())},{"velocity",vector(a.velocity())},
        {"angles",{rounded(f.roll_deg),rounded(f.pitch_deg),rounded(f.heading_deg)}},
        {"intake",{{rounded(s.intake[0].ramp),rounded(s.intake[0].depression),rounded(s.intake[0].delivery),s.intake[0].angle},
                    {rounded(s.intake[1].ramp),rounded(s.intake[1].depression),rounded(s.intake[1].delivery),s.intake[1].angle}}},
        {"inletFlow",std::move(inlet_flow)},
        {"gear",rounded(ctrl.gear)},{"wheel",std::move(spin)},
        {"noseSteer",rounded(f.wheels[0].steer_rad,1.e6)},{"legSteer",std::move(steering)},
        {"compression",leg_series(a,a.strut_travel)},{"legs",leg_series(a,a.leg_travel)},
        {"mechanism",std::move(kinematics)},{"wheelRate",leg_series(a,a.wheel_rate)},{"wheelMps",std::move(rolling)},
        {"surfaces",{rounded(ctrl.steer),rounded(ctrl.roll),rounded(ctrl.pitch),rounded(ctrl.yaw),
              rounded(ctrl.flaps),rounded(ctrl.speed_brake)}},
        {"canopy",rounded(a.canopy)},{"sweep",rounded(a.sweep)},{"lamps",a.nav_lights&&s.powered&&a.alive()},
        {"landing",a.landing_lights&&s.powered&&a.alive()},
        {"taxi",a.taxi_lights&&s.powered&&a.alive()},
        {"panelLights",a.panel_lights && cabin_power},
        {"wipe",rounded(a.windscreen.sweep(),100000.)},
        {"motors",std::move(engines)},{"mounts",std::move(mounts)},{"damage",std::move(damage)},
        {"centerTank",center_tank},{"wingTanks",wing_tanks},{"externalFuelKg",rounded(external_kg,1.e5)},
        {"massCenter",vector(f.mass_center)},{"inertiaKgM2",f.inertia_kg_m2},
        {"externalCapacityKg",rounded(capacity_kg,1.e5)},{"externalFlowKgS",rounded(flow_kg_s,1.e5)},
        {"externalLeakKgS",rounded(leak_kg_s,1.e5)},{"storesCd",rounded(v.drag(a.spec),1.e8)},
        {"flex",{mode(flex.wing[0]),mode(flex.wing[1])}},{"tailFlex",rounded(flex.tail_m,1.e5)},{"tailBend",{rounded(flex.tail[0],1.e5),rounded(flex.tail[1],1.e5)}}
    };
    for(int i=0;i<a.spec.leg_count;++i){
        const auto& last=a.released_legs[i];
        if(last.travel<0.)continue;
        const auto pose=gear_pose(a.spec,i,last.travel,last.stroke);
        json angles=pose.angles();
        if(const auto* fit=gear_leg(a.spec.id,i);fit && fit->axles>1)angles.push_back(pose.bogie_pitch);
        json stroke=json::array();
        if(last.suspension[3]>0.)stroke=last.suspension;
        result["releasedGear"].push_back({{"leg",i},{"part",gear_part(i)},{"travel",last.travel},
            {"compression",last.stroke},{"steer",last.steer},{"phase",last.rotation},
            {"strut",std::move(stroke)},{"mechanism",std::move(angles)},{"rails",last.rails}});
    }
    if(a.task.planned_loadout>=0){
        result["control"]=int(a.control);
        result["loadout"]=a.task.planned_loadout;
        result["leader"]=a.task.leader;
    }
    if(installation(a.spec.id,"radar") || installation(a.spec.id,"irst"))
        result["sensorAngles"]={rounded(v.scan,10.),rounded(v.irst_angle,10.)};
    if(a.spec.id=="B737-800")result["tailIncidence"]=rounded(a.structure.tail_incidence(),1.e7);
    if(gear_leg(a.spec.id,0)){
        // Without pressure data the travel is measured from the rigid body,
        // not from the bearing that follows the wing.
        if(!strut_instrumented(a.spec))result["strutDatum"]="body";
        // The peer rig and ACR require the same piston, tyre and end-buffer
        // movement as the local view, even when no instruments are requested.
        auto& struts=result["strutMotion"]=json::array();
        for(int i=0;i<a.spec.leg_count;++i){
            const auto& wheel=f.wheels[i];
            const auto* fit=gear_leg(a.spec.id,i);
            if(fit && strut_divided(wheel))
                struts.push_back({rounded(wheel.piston_m,1.e6),rounded(wheel.tyre_m,1.e6),
                                  rounded(wheel.buffer_m,1.e6),fit->radius});
            else struts.push_back(json::array());
        }
    }
    if(a.spec.id=="Su-15TM"){
        result["coreAngles"]={rounded(a.compressor_phase[0],1.e5),rounded(a.compressor_phase[1],1.e5)};
        result["lampAngle"]=rounded(s.lamp_angle,1.e6);
        result["lampAmps"]=rounded(s.lamp_amps,1.e3);
        auto& jets=result["flapJets"]=json::array();
        for(int i=0;i<2;++i){
            const auto& duct=s.intake[i];
            jets.push_back({{"valve",rounded(duct.valve)},{"pressurePa",rounded(duct.bleed_pa)},
                {"kgS",rounded(duct.bleed_kg_s,1.e6)},{"speedMS",rounded(duct.jet_speed_mps,1.e3)},
                {"fraction",rounded(s.controls.engines[i].bleed_fraction,1.e6)}});
        }
    }
    if(!store_damage.empty())result["storeDamage"]=std::move(store_damage);
    return result;
}
json receiver_meter(const DetectorState& unit,bool active){
    const auto& r=unit.reading;
    return {{"active",active},{"temperature",rounded(unit.element)},{"housingC",rounded(unit.housing)},
            {"charge",rounded(unit.energy/DetectorState::capacity_j,1.e6)},
            {"cold",rounded(unit.cold_store/DetectorState::cooling_j,1.e6)},
            {"reading",rounded(unit.output,1.e6)},{"phase",rounded(unit.phase,1.e6)},
            {"gain",rounded(r.gain,1.e6)},{"input",rounded(r.input,1.e6)},
            {"through",rounded(r.transmitted,1.e6)},{"powerW",rounded(unit.draw_w)},
            {"spot",{rounded(r.x,1.e6),rounded(r.y,1.e6)}}};
}

json instruments(const AircraftSlot& a) {
    const auto& s=a.systems.state();
    const auto& f=a.flight;
    const auto& c=a.commands;
    const auto& v=a.avionics;
    const auto& task=a.task;
    const auto& crew=a.escape.launched?a.escape.crew:a.structure.pilot();
    json seats=json::array();
    for(int i=0;i<a.crew_count;i++){
        const bool away=!i && a.escape.launched;
        const auto& seat=i?a.additional_crew[i-1]:away?a.escape.crew:crew;
        const bool lost=seat.dead || (!away && a.end==End::shattered) || (!i && a.escape.phase==EscapePhase::lost);
        seats.push_back({{"seat",i},{"nz",rounded(seat.current)},{"high",rounded(seat.peak_positive)},
            {"low",rounded(seat.peak_negative)},{"reserve",rounded(seat.reserve)},{"tolerance",seat.tolerance},
            {"blackout",rounded(seat.blackout)},{"redout",rounded(seat.redout)},{"exposure",rounded(seat.exposure)},
            {"ejected",away},{"lost",lost},{"condition",lost?3:seat.condition()},
            {"injury",rounded(seat.injury)},{"hypoxia",rounded(seat.hypoxia)},{"authority",lost?0.:rounded(seat.authority())},
            {"incapacitated",seat.incapacitated || lost}});
        if(a.crew_count>1)seats.back()["eye"]=vector(a.seat_eye(i));
    }
    const auto& d=a.equipment.instruments();
    const auto& warnings=a.equipment.alerts();
    json engines=json::array(),contacts=json::array();
    double augment_gate=0.;
    for(int i=0;i<a.spec.engine_count;++i)if(a.spec.units[i].augmented)augment_gate=military_detent;
    for(int i=0;i<a.spec.engine_count;++i){
        const auto& e=f.engines[i];
        engines.push_back({
            {"n1",rounded(e.n1)},{"n2",rounded(e.n2)},{"egt",rounded(e.egt_c,10.)},
            {"oil",rounded(e.oil_psi,10.)},{"flow",rounded(e.fuel_kg_h,10.)},{"thrust",rounded(e.thrust_n,10.)},
            {"oilK",rounded(e.oil_k,100.)},{"reheat",rounded(e.augment_fraction,1.e5)},
            {"headerKg",rounded(e.header_kg,1.e6)},{"reheatIn",rounded(e.augment_in_kg_s,1.e6)},
            {"reheatBurn",rounded(e.augment_burn_kg_s,1.e6)},{"reheatPurge",rounded(e.augment_purge_kg_s,1.e6)},
            {"stage",int(motor_stage(a,i))},{"inhibit",int(s.engines[i].blocked)},
            {"meter",rounded(s.engines[i].metering,1.e5)},{"lineLossKgS",rounded(s.engines[i].line_loss_kg_s,1.e6)},
            {"controlLink",rounded(a.structure.effects().engine_connection[i].control,1.e5)},
            {"feedLink",rounded(a.structure.effects().engine_connection[i].delivery,1.e5)},
            {"health",rounded(a.structure.effects().engine_health[i])},{"fire",rounded(a.structure.part(engine_part(i)).fire)},
            {"rpm",rounded(e.shaft_rpm,10.)},{"blade",rounded(e.blade_deg,10.)},{"kw",rounded(e.shaft_kw,10.)},
            {"torque",rounded(e.torque_nm,10.)},{"map",rounded(e.manifold_inhg,100.)},
            {"cht",rounded(e.head_temp_c,10.)},{"run",c.run[i]},{"lever",rounded(s.engines[i].lever)}});
    }
    for(const auto& t:v.contacts) {
        const auto d=relative(a.geo(),t.position);
        contacts.push_back({
            {"id",t.id},{"bearing",rounded(d.bearing_deg(),100.)},
            {"elevation",rounded(std::atan2(d.up,d.horizontal())/radians,100.)},
            {"distance",rounded(d.distance(),10.)},{"friendly",t.friendly},
            {"shared",t.shared},{"visual",t.visual},{"irst",t.infrared},{"radar",t.signal>0.},{"age",rounded(t.age,10.)},
            {"selected",v.selected==t.id},{"locked",v.locked && v.selected==t.id}});
    }
    const auto waypoint=relative(a.geo(),task.waypoint);
    auto fuel_cells=json::array();
    const auto& layout=fuel_tanks(a.spec);
    const auto& electric=s.electrical;
    const auto& fluid=s.hydraulics;
    auto packs=json::array();
    for(const auto& b:s.batteries){
        if(b.capacity_ah<=0.)break;
        packs.push_back({{"ratedAh",b.capacity_ah},{"charge",b.charge},{"batteryA",b.current_a},
                         {"storedJ",b.stored_j},{"cellHeatW",b.heat_w}});
    }
    for(int i=0;i<3;i++){
        const auto& tank=s.tanks[i];
        const double capacity=layout.tank[i].share*a.spec.fuel_capacity_kg;
        const double fill=capacity>0.?saturate(f.tanks_kg[i]/capacity):0.;
        fuel_cells.push_back({{"kg",rounded(f.tanks_kg[i],100.)},{"pickup",rounded(tank.wet)},
            {"capacityKg",rounded(capacity,1000.)},{"fill",rounded(fill,1.e6)},
            {"wallM2",rounded(tank.vent_m2,1.e7)},{"wallKgS",rounded(tank.outflow_kg_s,10000.)},
            {"branchKgS",rounded(s.service_loss_kg_s[i],1.e6)},
            {"apparentG",vector(tank.apparent)},
            {"ports",tank.ports},{"collector",rounded(tank.collector)},{"pressure",rounded(tank.pressure)},{"open",tank.open}});
        // Same free surface and baffle convention as wall discharge. A
        // root bay on the centre circuit still has its own wing baffles.
        const double g=tank.apparent.length();
        if(i==2 && !layout.cells().empty()){
            auto& reading=fuel_cells.back();
            const bool level=g>1.e-5 && fill>0. && fill<1.;
            const auto down=g>1.e-5?tank.apparent/g:Vec{};
            if(const auto* plan=tank.body.plan){
                const auto& line=tank.body;
                reading["supplyLineKg"]=rounded(line.column_kg,1.e6);
                reading["supplyDryS"]=rounded(line.dry_s,1.e5);
                if(plan->proportioned() && line.seconds>0.){
                    reading["proportioner"]={
                        {"hydraulic",rounded(line.hydraulic,1.e5)},
                        {"leftToAftKgS",rounded(line.received_kg[0]/line.seconds,1.e6)},
                        {"rightToForwardKgS",rounded(line.received_kg[1]/line.seconds,1.e6)},
                        {"forwardKgS",rounded(line.metered_kg[0]/line.seconds,1.e6)},
                        {"aftKgS",rounded(line.metered_kg[1]/line.seconds,1.e6)}};
                }
                if(plan->accumulator>=0){
                    reading["fuelAccumulator"]={
                        {"host",plan->bays()[plan->accumulator].name},
                        {"vesselL",1000.*plan->volume_m3},
                        {"kg",rounded(line.accumulator_kg,1.e6)},
                        {"capacityKg",rounded(line.capacity_kg,1.e6)},
                        {"pressureKPa",rounded(line.gas_pa*.001,1.e4)},
                        {"flowKgS",rounded(line.flow_kg_s,1.e6)}};
                }
                auto& sources=reading["bodyGroups"]=json::array();
                for(int j=0;j<plan->count;++j){
                    const auto& bay=plan->bays()[j];
                    const auto& c=tank.charges[j];
                    sources.push_back({{"id",bay.name},{"kg",rounded(c.kg,1.e5)},
                        {"mobileKg",rounded(c.mobile_kg(),1.e5)},{"feed",!bay.outlets},
                        {"ports",c.port_wet},{"pipeKg",rounded(c.column_kg,1.e6)},
                        {"transferKgS",rounded(c.transfer_kg_s,1.e5)}});
                }
                if(tank.charges.size()>std::size_t(plan->count)){
                    reading["rootKg"]=rounded(tank.charges.back().kg,1.e5);
                    reading["rootFill"]=rounded(tank.charges.back().wet_fraction(),1.e6);
                }
            }
            if(layout.cells().front().face_count){
                // The FDM has already debited this step's burns and leaks.
                // Reconcile a copy. Rendering must never advance a pump.
                auto sample=tank;
                sample.inventory(layout,capacity,f.tanks_kg[i]);
                auto& chambers=reading["chambers"]=json::array();
                for(const auto& cell:layout.cells()){
                    const auto& c=sample.charges[chambers.size()];
                    const double fraction=c.wet_fraction();
                    json item={{"id",cell.name},{"part",cell.carrier},{"litres",rounded(cell.volume()*1000.,10.)},
                               {"kg",rounded(c.kg,1000.)},{"capacityKg",rounded(c.capacity_kg,1000.)},
                               {"pickup",rounded(c.immersion,1.e4)},{"outlets",cell.outlets},
                               {"fill",rounded(fraction,1.e6)},{"transferKgS",rounded(c.transfer_kg_s,1.e5)}};
                    const double pool=c.mobile_fraction();
                    item["mobileFill"]=rounded(pool,1.e6);
                    if(g>1.e-5 && pool>0. && pool<1.)
                        item["surface"]={down.x,down.y,down.z,-body_fuel_level({&cell,1},down,pool)};
                    chambers.push_back(std::move(item));
                }
                if(sample.charges.size()>layout.cells().size()){
                    const auto& roots=sample.charges.back();
                    reading["rootKg"]=rounded(roots.kg,1000.);
                    reading["rootFill"]=rounded(roots.wet_fraction(),1.e6);
                }
                reading["shift"]=vector(s.controls.fuel_shift);
            }else if(level){
                reading["bodySurface"]={down.x,down.y,down.z,-body_fuel_level(layout.cells(),down,fill)};
            }
        }
        auto& reading=fuel_cells.back();
        const auto& wing=tank.wing;
        const bool resolved=i<2 && wing.plan;
        if(resolved){
            reading["collectorLitres"]=rounded(wing.capacity_kg*1000./fuel_density_kg_m3,1000.);
            reading["wingCells"]=wing.plan->count;
            reading["wingShift"]=vector(wing.shift);
            if(wing.bank_limit_kg>0.){
                reading["feedTankKg"]=rounded(wing.bank_kg,1000.);
                reading["feedZoneEquivalentL"]=rounded(wing.bank_limit_kg*1000./fuel_density_kg_m3,1000.);
            }
            auto& items=reading["intakeCells"]=json::array();
            if(wing.plan->pack_inlet>=0){
                reading["flapKg"]=rounded(wing.flap_kg,1.e5);
                reading["packValve"]=wing.receiving;
                const auto& line=s.tanks[2].body;
                reading["packLow"]=line.pack_low;
                if(line.seconds>0.)reading["packKgS"]=rounded(-line.received_kg[i]/line.seconds,1.e6);
            }
            for(int j=0;j<wing.plan->ports;++j){
                const auto& tap=wing.plan->pickups()[j];
                const auto& pump=wing.pumps[j];
                const auto& charge=wing.cells[tap.cell];
                items.push_back({{"cell",tap.cell},{"enginePairs",tap.pairs},{"kg",rounded(charge.kg,1000.)},
                    {"litres",rounded(1000.*charge.limit_kg/fuel_density_kg_m3,1000.)},
                    {"wet",rounded(pump.wet,10000.)},{"pressure",rounded(pump.pressure,10000.)},
                    {"riserKg",rounded(charge.riser_kg,1.e6)},{"riserCapacityKg",rounded(pump.riser_capacity_kg,1.e6)},
                    {"open",pump.open},{"dryS",rounded(pump.exposed_s,10000.)},
                    {"transferKgS",rounded(charge.transfer_kg_s,10000.)}});
                if(tap.opposed){
                    items.back()["upperWet"]=rounded(pump.upper,10000.);
                    items.back()["lowerWet"]=rounded(pump.lower,10000.);
                }
            }
        }
        const double volume=layout.tank[i].volume_m3;
        if(!layout.panels().empty() && volume>0. && (i!=2 || reading.contains("rootFill"))){
            const double fraction=i==2?reading.at("rootFill").get<double>():
                saturate(f.tanks_kg[i]/(fuel_density_kg_m3*volume));
            reading["panelFill"]=rounded(fraction,1.e6);
            const bool separate=resolved || (i<2 && layout.auxiliary.share>0.);
            if(i<2 && layout.auxiliary.share>0.){
                reading["outboardKg"]=rounded(resolved?wing.auxiliary_kg:layout.auxiliary.mass(capacity,f.tanks_kg[i]),1000.);
                reading["outboardCapacityKg"]=rounded(capacity*layout.auxiliary.share,1000.);
            }
            if(separate)reading["panelFills"]=json::array();
            if(separate || (g>1.e-5 && fraction>0. && fraction<1.)){
                // One acceleration vector for the circuit. Only a signed
                // intercept is needed per rib, including both centre roots.
                const auto down=g>1.e-5?tank.apparent/g:Vec{};
                reading["panelDown"]=vector(down);
                auto& planes=reading["panelLevels"]=json::array();
                for(const auto& panel:layout.panels())if(panel.circuit==(i==2?2:0)){
                    const double part=resolved?wing.panel_fill(int(&panel-layout.panels().data())):
                        separate?layout.panel_fraction(panel.auxiliary,capacity,f.tanks_kg[i]):fraction;
                    for(int side=0;side<2;++side)if(side==i || i==2){
                        if(separate)reading["panelFills"].push_back(rounded(part,1.e6));
                        const bool head=g>1.e-5 && part>0. && part<1.;
                        planes.push_back(head?rounded(-panel.level(side,down,part),1.e6):0.);
                    }
                }
            }
        }
    }
    json state={
        {"id",a.model()},{"time",rounded(a.life)},{"powered",s.powered},{"generator",s.generator},
        {"indicated",{{"cas",rounded(d.airspeed)},{"altitude",rounded(d.altitude)},{"agl",rounded(d.radar_height)},
                 {"climb",rounded(d.climb)},{"mach",rounded(d.mach)},{"alpha",rounded(d.alpha)},{"beta",rounded(d.beta)},
                 {"roll",rounded(d.roll)},{"pitch",rounded(d.pitch)},{"heading",rounded(d.heading)}}},
        {"annunciators",warnings.visible},{"muted",warnings.muted},{"warning",warnings.master_warning},
        {"caution",warnings.master_caution},{"gyroReady",d.attitude_valid},{"radarValid",d.radar_valid},
        {"airData",d.air_data},{"gyroSpeed",rounded(d.gyro_speed)},{"acceleration",rounded(d.acceleration)},
        {"targetSpeed",rounded(a.initial.tas_mps)},{"targetHeight",rounded(task.waypoint.alt)},
        {"approach",a.task.waypoint_index<0},
        {"reserveL",s.reserve_l},{"pumpLps",s.pump_l_s},{"outletLps",s.outlet_l_s},{"supplySamples",s.supply_samples},
        {"electrical",{{"charge",s.charge},{"sourceV",electric.source_v},{"batteryA",electric.battery_a},
            {"packs",std::move(packs)},{"sourceA",s.generator_current},{"drive",s.generator_drive},
            {"faultA",electric.fault_a},{"storedJ",electric.stored_j},{"generatorW",electric.generator_w},
            {"loadW",electric.load_w},{"cellHeatW",electric.cell_heat_w},
            {"feederHeatW",electric.feeder_heat_w},{"faultHeatW",electric.fault_heat_w}}},
        {"hydraulics",{{"storedJ",fluid.stored_j},{"pumpW",fluid.pump_w},{"actuatorW",fluid.actuator_w},
            {"returnW",fluid.return_w},{"actuatorLps",fluid.actuator_l_s},
            {"returnLps",fluid.return_l_s},{"unmetLps",fluid.unmet_l_s},
            {"inventoryL",fluid.inventory_l},{"openingM2",fluid.opening_m2},
            {"leakLps",fluid.leak_l_s},{"leakW",fluid.leak_w}}},
        {"volts",rounded(s.bus_volts,1.e6)},{"pressure",{rounded(s.hydraulic[0]),rounded(s.hydraulic[1])}},
        {"roll",rounded(f.roll_deg)},{"pitch",rounded(f.pitch_deg)},{"heading",rounded(f.heading_deg)},
        {"structureHz",rounded(a.structure.solve_rate())},{"pDegS",rounded(f.p_rad_s/radians)},{"qDegS",rounded(f.q_rad_s/radians)},{"rDegS",rounded(f.r_rad_s/radians)},
        {"sectionLoads",{rounded(a.elastic.state().wing[0].root_moment_nm,1.),
                         rounded(a.elastic.state().wing[1].root_moment_nm,1.)}},
        {"qbar",rounded(f.qbar_pa,10.)},{"cas",rounded(f.cas_mps)},{"tas",rounded(f.tas_mps)},{"altitude",rounded(f.altitude_m)},
        {"agl",rounded(f.agl_m)},{"mach",rounded(f.mach)},{"alpha",rounded(f.alpha_deg)},
        {"beta",rounded(f.beta_deg)},{"climb",rounded(f.climb_mps)},{"nz",rounded(f.nz)},
        {"fuel",rounded(f.fuel_kg,100.)},{"fuelReleasedKg",rounded(a.fuel_released_kg,10000.)},{"mass",rounded(f.mass_kg,100.)},{"brake",rounded(s.controls.brake)},
        {"pedal",{rounded(s.controls.pedal[0]),rounded(s.controls.pedal[1])}},{"vent",c.ventilation},{"runup",c.runup},{"split",rounded(c.split)},{"parking",c.parking},{"wow",f.wow},{"throttle",rounded(c.stick.throttle)},
        {"augmentGate",augment_gate},
        {"column",vector(s.column)},{"controlPath",{{"arm",rounded(s.control_path.column.arm)},{"force",rounded(s.control_path.column.force_n)},
            {"yielded",s.control_path.column.yielded},{"computing",s.control_path.computing},{"dead",s.control_path.dead},
            {"overruled",s.control_path.overruled},{"mostG",rounded(s.control_path.most_g)},
            {"rollRate",rounded(s.control_path.roll_rate/radians)},{"degraded",s.control_path.degraded},{"augmentation",c.augmentation},{"switchable",control_kit(a.spec).switchable}}},
        {"trimHat",vector(s.trim_hat)},{"pitchTrim",rounded(s.manual_trim.y)},
        {"rollTrim",rounded(s.manual_trim.x)},{"yawTrim",rounded(s.manual_trim.z)},{"trim",rounded(s.trim)},{"stalls",s.stall},{"overload",s.over_g},{"lowFuel",s.low_fuel},
        {"mode",int(v.mode)},{"bearing",rounded(waypoint.bearing_deg())},{"range",rounded(waypoint.distance(),10.)},
        {"cursor",{rounded(v.cursor_x),rounded(v.cursor_y)}},{"radar",v.radar},{"irst",v.irst},{"cooling",rounded(v.sensor_cooling)},
        {"tanks",std::move(fuel_cells)},{"current",s.bus_current},{"generated",s.generator_load},
        {"feed",s.feed},{"scanAngle",rounded(v.scan,10.)},{"irstAngle",rounded(v.irst_angle,10.)},
        {"radarDrive",a.scanner_drive(false)>0.},{"infraredDrive",a.scanner_drive(true)>0.},
        {"tracks",std::move(contacts)},{"engines",std::move(engines)},
        {"navigationLights",a.nav_lights},{"landingLights",a.landing_lights},{"taxiLights",a.taxi_lights},{"backlight",a.panel_lights},
        {"battery",c.battery},{"gearDown",c.gear_down},{"gearLock",int(s.gear_lock)},{"flaps",c.flaps},
        {"airbrake",c.speed_brake},{"assist",c.assist},{"assistActive",a.keyboard_help()},{"source",int(a.input.source)},{"level",task.autopilot},{"armed",v.armed},
        {"weapon",int(v.selected_weapon())},{"rack",v.rack},{"rounds",v.gun_rounds},{"flares",v.flares},{"chaff",v.chaff},
        {"combat",{{"capable",a.spec.role!=Role::liner && a.spec.role!=Role::transport},
            {"gunCapacity",Avionics::gun_capacity(a.spec)},{"gunHeat",rounded(v.gun_heat)},
            {"radarFit",installation(a.spec.id,"radar")!=nullptr},{"irstFit",installation(a.spec.id,"irst")!=nullptr},
            {"requested",v.lock_request},{"trigger",v.trigger},{"cannon",v.cannon},
            {"illuminating",v.supported>=0 && v.lock_request && v.supported==v.selected && a.scanner_drive(false)>0.},
            {"readyIn",rounded(v.release_wait)},{"preparation",rounded(v.cooling)},
            {"inhibit",v.inhibit(s.powered,a.flight.wow,false)},{"gunInhibit",v.inhibit(s.powered,a.flight.wow,true)}}},
        {"seeker",int(v.seeker)},{"signal",rounded(v.heat_signal)},{"quality",rounded(v.quality)},{"locked",v.locked},
        {"cue",{rounded(v.seeker_azimuth,100.),rounded(v.seeker_elevation,100.)}},
        {"waypoint",location(task.waypoint)},{"wp",task.waypoint_index},{"score",task.score},{"hits",task.hits},
        {"water",a.water_contact},{"waterWorkJ",rounded(a.water.crush_work)},{"ingestion",a.water.ingestion},
        {"floodedLitres",rounded(a.water.flooded*1000.)},{"displacementM3",rounded(a.water.displaced)},
        {"peakG",rounded(crew.peak_positive)},{"minG",rounded(crew.peak_negative)},{"crew",std::move(seats)},
        {"maxG",a.spec.limit_g},{"tempC",rounded(a.ambient)},{"gearLoad",leg_series(a,a.impact_load)},{"tireC",leg_series(a,a.tire_temperature)},{"tireWear",leg_series(a,a.tire_wear)},
        {"integrity",rounded(a.structure.integrity(),10000.)},{"destroyed",a.end==End::shattered},
        {"limitG",rounded(a.positive_g_limit)},{"negativeG",rounded(a.negative_g_limit)},
        {"contactEnergy",rounded(a.contact_energy)},{"sink",rounded(a.previous_sink)},{"blackout",rounded(crew.blackout)},{"redout",rounded(crew.redout)},
        {"gLock",crew.incapacitated},{"broken",a.structure.broken_links()},{"behavior",task.behavior},
        {"control",int(a.control)},{"axes",{rounded(c.stick.roll),rounded(c.stick.pitch),rounded(c.stick.yaw)}}
    };
    for(const auto& feed:v.feeds)if(feed.type){
        state["combat"]["feeds"].push_back({{"gun",feed.type},{"rounds",feed.rounds},
            {"boreMm",gun_type(feed.type).bore_mm},{"connected",feed.connected},
            {"roundKind",int(feed.round_kind())},
            {"heat",rounded(feed.level(),1.e6)},{"heatJ",rounded(feed.heat_j,100.)},
            {"coolingW",rounded(feed.heat_j*feed.cooling_rate,10.)}});
        const auto barrels=gun_type(feed.type).barrels;
        if(barrels>1){
            auto& row=state["combat"]["feeds"].back();
            row["nextBarrel"]=feed.barrel;
            for(int k=0;k<barrels;++k)row["barrelJ"].push_back(rounded(feed.retained[k],100.));
        }
    }
    auto instrument=[&](int n){
        return n>=0 && n<max_stations && v.mounts[n].selectable() &&
               receiver(v.mounts[n].store)!=Receiver::none;
    };
    int slot=v.rack;
    if(!instrument(slot)){
        slot=-1;
        for(int i=0;i<a.spec.carrier_count();++i)if(instrument(i)){slot=i;break;}
    }
    if(slot>=0){
        const auto& article=v.mounts[slot];
        auto& meter=state["storeMeter"]=receiver_meter(article.detector,
            s.powered && v.armed && a.structure.part(Pylon0+slot).integrity()>0.);
        meter["slot"]=slot;meter["code"]=int(article.store);
    }
    if(d.standby.installed){
        const auto& gyro=d.standby;
        state["standbyGyro"]={{"roll",rounded(gyro.roll)},{"pitch",rounded(gyro.pitch)},
            {"speed",rounded(gyro.speed)},{"mounted",gyro.mounted},{"valid",gyro.valid}};
    }
    if(a.spec.player){
        const auto& pane=a.windscreen;
        auto& glass=state["windscreen"]={{"glassC",rounded(pane.glass_c,100.)},
            {"wipers",pane.fitted?pane.speed:-1},{"heatable",pane.heat_available},{"heat",pane.heat}};
        if(pane.fitted && pane.phase!=0.)glass["phase"]=rounded(pane.phase,1.e6);
        if(pane.collected>0.){
            const auto& fore=pane.faces[Windscreen::Fore];
            glass["caughtKgM2S"]=rounded(fore.caught,1.e7);
            auto& rain=glass["rainKgM2S"]=json::array();
            for(const auto& face:pane.faces)rain.push_back(rounded(face.rain_flux,1.e8));
            glass["water"]=rounded(pane.pane[0].liquid,1.e6);
            glass["ice"]=rounded(pane.pane[0].ice,1.e6);
            glass["travel"]=rounded(fore.run,1.e4);
            glass["rate"]=rounded(fore.speed,1.e4);
            glass["bead"]=rounded(fore.bead,1.e7);
            glass["turns"]=rounded(fore.turns,1.e4);
            // Left, right and roof: water, ice, bead, turns, travel, speed.
            auto& rest=glass["panes"]=json::array();
            for(int k=0;k<3;++k){
                const auto& f=pane.faces[k+1];
                rest.push_back({rounded(pane.rest[k].liquid,1.e6),rounded(pane.rest[k].ice,1.e6),
                    rounded(f.bead,1.e7),rounded(f.turns,1.e4),rounded(f.run,1.e4),rounded(f.speed,1.e4)});
            }
            if(pane.fitted){
                // One byte per angular strip. Quantisation affects the
                // appearance only. No visual history or GPU readback.
                std::string mask;
                for(int j=1;j<=Windscreen::strips;++j){
                    const double moisture=pane.pane[j].liquid;
                    mask+=char('!'+std::lround(89.*moisture/(moisture+.05)));
                }
                glass["strips"]=mask;
            }
        }
    }
    return state;
}

// The archive path is written once and almost never inspected while
// flying. Build scalar rows directly rather than allocating and destroying
// hundreds of independent std::map nodes per physics step. Keep the regular
// inspection API on the same field declarations.
class RowWriter {
    std::string& out;
    void key(std::string_view name){
        if(out.back()!='{')out+=',';
        out+='"';out+=name;out+="\":";
    }
    template<class T> void number(T v){
        char buffer[48];
        const auto result=std::to_chars(buffer,buffer+sizeof(buffer),v);
        if(result.ec!=std::errc{})throw std::runtime_error("Frame number out of range");
        out.append(buffer,result.ptr);
    }
public:
    explicit RowWriter(std::string& text):out(text){out+='{';}
    ~RowWriter(){out+='}';}
    RowWriter(const RowWriter&)=delete;
    void put(const char* name,double value){key(name);number(value);}
    void put(const char* name,int value){key(name);number(value);}
    void put(const char* name,bool value){key(name);out+=value?"true":"false";}
    void put(const char* name,Vec v){
        key(name);out+='[';
        number(rounded(v.x));out+=',';number(rounded(v.y));out+=',';number(rounded(v.z));out+=']';
    }
    void put(const char* name,Geo v){
        key(name);out+='[';
        number(rounded(v.lat,1.e8));out+=',';number(rounded(v.lon,1.e8));out+=',';number(rounded(v.alt,1.e3));out+=']';
    }
    template<class Emit> void equipment(Emit emit){
        key("equipment");out+='{';
        emit([&](const auto& unit,double health){
            if(out.back()!='{')out+=',';
            out+=json(std::string(unit.fit->key)).dump();
            out+=':';
            RowWriter field(out);
            field.put("health",health);
            field.put("mount",rounded(unit.attachment()));
            field.put("massKg",unit.fit->mass_kg);
            field.put("boltMm",unit.fit->bolt_m*1000.);
            field.put("dcAmps",unit.fit->dc_ampere);
            field.put("driveMask",int(unit.fit->drives));
            field.put("bus",unit.fit->bus);
            field.put("center",unit.fit->center);
            field.put("half",unit.fit->half);
        });
        out+='}';
    }
};

struct RowObject {
    json& row;
    template<class T> void put(const char* name,T value){row[name]=value;}
    void put(const char* name,Vec value){row[name]=vector(value);}
    void put(const char* name,Geo value){row[name]=location(value);}
    template<class Emit> void equipment(Emit emit){
        auto& children=row["equipment"]=json::object();
        emit([&](const auto& unit,double health){
            auto& field=children[unit.fit->key];
            field["health"]=health;
            field["mount"]=rounded(unit.attachment());
            field["massKg"]=unit.fit->mass_kg;
            field["boltMm"]=unit.fit->bolt_m*1000.;
            field["dcAmps"]=unit.fit->dc_ampere;
            field["driveMask"]=unit.fit->drives;
            field["bus"]=unit.fit->bus;
            field["center"]=vector(unit.fit->center);
            field["half"]=vector(unit.fit->half);
        });
    }
};

template<class Row>
void member_fields(Row& row,const AircraftSlot& a,int i){
    const auto& p=a.structure.part(i);
    row.put("id",i);
    row.put("parent",int(p.parent));
    row.put("health",rounded(a.structure.section_health(i)));
    row.put("lostSkin",rounded(a.structure.missing(i)));
    if(p.rub_heat_j>0. || p.rub_work_j>0.){
        row.put("wearMm3",rounded(p.wear_m3*1.e9,1000.));
        row.put("rubHeatJ",rounded(p.rub_heat_j,1000.));
        row.put("wearWorkJ",rounded(p.rub_work_j,1000.));
    }
    row.put("plastic",rounded(p.plastic_loss,1.e6));
    row.put("detached",p.detached);
    row.put("fire",rounded(p.fire));
    row.put("fatigue",rounded(p.fatigue,10000.));
    row.put("mass",rounded(p.mass,10.));
    row.put("mount",rounded(p.mount));
    row.put("stress",rounded(p.stress,10000.));
    row.put("cycles",rounded(a.structure.cycle_damage(i),1.e7));
    row.put("volumetric",rounded(a.structure.max_strain(i),1.e6));
    row.put("voids",int(a.structure.volume(i).lost));
    row.put("payload",rounded(p.payload));
    row.put("peakG",rounded(a.peak_load[i]));
    row.put("water",rounded(a.water.fill[i]));
    row.put("load",p.applied_load);
    row.put("airForce",p.air_force);
    row.put("airMoment",p.air_moment);
    row.put("airflow",p.incident);
    row.put("rootRatio",rounded(p.bending_ratio));
    row.put("center",p.center);
    row.put("half",p.half);
    if(i==Keel || i==Nose || i==Tail)row.put("frameShearJ",rounded(p.frame_shear_j,100.));
    row.equipment([&](auto emit){
        for(const auto& unit:a.structure.installed())if(unit.fit->carrier==i)
            emit(unit,p.detached?0.:rounded(unit.health,10000.));
    });
}

json inspect_components(const AircraftSlot& a){
    json rows=json::array();
    for(int i=0;i<part_count;++i)if(a.structure.part(i).active){
        RowObject row{rows.emplace_back(json::object())};
        member_fields(row,a,i);
    }
    return rows;
}

void encode_components(const AircraftSlot& a,std::string& result){
    result.clear();
    result.reserve(16384);
    result+='[';
    for(int i=0;i<part_count;++i)if(a.structure.part(i).active){
        if(result.size()>1)result+=',';
        RowWriter row(result);
        member_fields(row,a,i);
    }
    result+=']';
}

json surface_meter(const SurfaceWork& work){
    return {{"slideJ",work.sliding_j},{"normalJ",work.normal_j},{"speedWork",work.speed_work},
            {"point",vector(work.point)},{"part",work.part}};
}

const char* spread_name(Spread pattern){
    switch(pattern){
        case Spread::continuous:return "continuous";
        case Spread::rods:return "rods";
        case Spread::annular:return "annular";
        case Spread::focused:return "focused";
        default:return "uniform";
    }
}

void transfer_times(json& report,const TransferWindow& window,double duration){
    report["spreadMs"]=rounded(duration*1000.,1.e5);
    if(window.first_s<0.)return;
    report["firstTransferMs"]=rounded(window.first_s*1000.,1.e5);
    report["lastTransferMs"]=rounded(window.last_s*1000.,1.e5);
}

// A fresh, unpowered exhibit crossing an isolated mesh. Its only inputs
// are the catalogue ID, exercise mode and transverse offset. No flight
// slot, random stream, event queue or recorded damage is read or changed.
json store_exhibit(const json& request){
    const auto type=Weapon(integer(request.at("type"),2,int(Weapon::count)-1));
    const auto* article=payload(type);
    if(!article)throw std::invalid_argument("No payload exhibit for this article");
    const int mode=optional_index(request,"mode",0,2); // sweep, contact only, inert
    if(article->kind==PayloadKind::unknown && mode!=2)
        throw std::invalid_argument("Unverified payload: inert exhibit only");
    auto offset=[&](const char* name){
        auto it=request.find(name);
        if(it==request.end())return 0.;
        if(!it->is_number())throw std::invalid_argument("Expected an exhibit offset");
        return scalar(*it,-12.,12.);
    };
    const Vec track{offset("x"),offset("y"),0.};
    auto receiver=std::make_unique<Structure>(airframe("F-20"));
    const auto skin=receiver_skin(*receiver,{},0.);
    double mass=0.;
    for(const auto& p:receiver->parts())if(p.active && !p.detached)mass+=p.mass;
    const Vec direction{0.,0.,-1.};
    const double nose=Avionics::nose(type);
    const Vec from=track-direction*receiver->spec().length_m;
    const Vec to=track+direction*receiver->spec().length_m;
    const double speed=TestConditions{}.relative_speed;
    const auto contact=store_contact(skin,from,to,direction*nose,direction*nose,0.,mode==0);
    const auto& first=contact.surface;
    const double kg=Avionics::weight_of(type);
    FlightState environment;
    if(request.contains("height")){
        if(!request["height"].is_number())throw std::invalid_argument("Expected an exhibit height");
        const double height=scalar(request["height"],0.,15000.);
        Mission background;
        background.weather=Weather::clear;
        const auto air=air_at(background,{25.,119.,height},0.,0.);
        environment.static_pressure_pa=air.pressure_pa;
        environment.static_air_c=air.temperature_c;
    }
    const auto result=receive_store(*receiver,environment,0.,skin,contact,type,0,direction,direction*speed,
                                    kg*mass/(kg+mass),mode!=2);
    const bool miss=first.part<0 || (!contact.proximity && result.contact.samples.empty());
    const double fraction=miss?1.:first.fraction;
    const Vec centre=from+(to-from)*fraction;
    const double work=result.kinetic_j-result.contact.remaining_j;
    json report={{"ok",true},{"type",int(type)},{"mode",mode},{"model",receiver->spec().id},
        {"outcome",miss?"miss":contact.proximity?"proximity":mode==2?"inert":"direct"},
        {"from",vector(from)},{"to",vector(to)},{"centre",vector(centre)},{"nose",rounded(nose)},
        {"timeMs",rounded(fraction*(to-from).length()*1000./speed,10.)},
        {"kineticJ",rounded(result.kinetic_j,100.)},{"exitJ",rounded(result.contact.remaining_j,100.)},
        {"sourceJ",rounded(result.source_j,100.)},{"contactWorkJ",rounded(work,100.)},
        {"burstWorkJ",rounded(result.burst.work,100.)},{"workJ",rounded(work+result.burst.work,100.)}};
    report["density"]=rounded(store_air_density(environment),1.e6);
    report["caseJ"]=rounded(result.case_j,100.);
    report["airJ"]=rounded(result.burst.air_work,100.);
    report["escapedJ"]=rounded(result.burst.escaped,100.);
    report["movingKg"]=rounded(result.burst.mass,1.e6);
    report["remnantKg"]=rounded(kg-result.burst.mass,1.e6);
    transfer_times(report,result.burst.transfer,result.burst.last_s);
    report["transitMs"]=rounded(result.contact.last_s*1000.,1.e5);
    report["separated"]=result.casing.broken();
    if(result.casing.broken() && kg>result.burst.mass){
        auto& pieces=report["casing"]=json::array();
        const double remaining=kg-result.burst.mass;
        const double centroid=-result.burst.mass*module_station(type)/remaining;
        const auto split=cut_store(type,remaining,result.casing.split_z,centroid);
        const double impulse=std::sqrt(2.*result.casing.separation_j*split[0].mass*split[1].mass/remaining);
        for(int i:{0,1}){
            const auto& s=split[i];
            pieces.push_back({rounded(s.lo,1.e6),rounded(s.hi,1.e6),rounded(s.offset.z,1.e6),
                              rounded(s.mass,1.e6),rounded((i?impulse:-impulse)/s.mass,1.e6)});
        }
    }
    if(mode==0)report["clearance"]=rounded(store_clearance(nose));
    if(!miss){
        report["surface"]=vector(first.surface);
        report["gap"]=rounded(contact.proximity?(centre-first.surface).length():0.);
    }
    if(result.source_j>0.){
        const auto& blast=result.burst;
        report["origin"]=vector(result.origin);
        report["spread"]=spread_name(burst_fit(type).distribution);
        auto& bins=report["directions"]=json::array();
        for(size_t i=0;i<blast.incident_j.size();++i)
            bins.push_back({rounded(blast.incident_j[i],100.),rounded(blast.absorbed_j[i],100.)});
        auto& ledger=report["transfer"]=json::array();
        for(size_t i=0;i<blast.air_j.size();++i)
            ledger.push_back({rounded(blast.air_j[i],1.e5),rounded(blast.escaped_j[i],1.e5)});
        if(blast.first_axis.squared()>.5){
            auto& reach_times=report["arcMs"]=json::array();
            for(double t:blast.arc_s)reach_times.push_back(rounded(t*1000.,1.e5));
            report["arcStart"]=vector(blast.first_axis);
            auto& arc=report["arc"]=json::array();
            for(double radius:blast.arc)arc.push_back(rounded(radius));
        }
    }
    auto& samples=report["samples"]=json::array();
    auto append=[&](const ContactSample& hit,bool direct){
        samples.push_back({hit.part,vector(hit.point),rounded(hit.work,1.e5),
                           rounded(hit.opening,1.e8),direct,rounded(hit.travel_m,1.e6),rounded(hit.arrival_s*1000.,1.e5),hit.sector});
    };
    for(const auto& hit:result.contact.samples)append(hit,true);
    for(const auto& hit:result.burst.samples)append(hit,false);
    if(request.value("geometry",false)){
        // Only the first request for a particular view needs a silhouette.
        auto& cells=report["cells"]=json::array();
        for(const auto& cell:skin){
            auto corners=json::array();
            for(Vec vertex:cell.point)corners.push_back(vector(vertex));
            cells.push_back({cell.bounds.part,std::move(corners)});
        }
    }
    return report;
}

json event_json(const FlightEvent& e,double dt,const World& world){
    json result{{"tick",e.tick},{"seq",e.sequence},{"fraction",rounded(e.fraction,10000.)},{"timeMs",std::llround(1000.*(e.tick+e.fraction)*dt)},{"key",e.name},{"actor",e.actor},{"target",e.target},{"part",e.part},
            {"value",rounded(e.value)},{"weapon",int(e.weapon)},{"position",location(e.point)}};
    if(e.contact_patches){
        result["patches"]=e.contact_patches;
        result["lastTick"]=e.contact_until;
        result["slideJ"]=rounded(e.sliding_j,1.e6);
        result["frictionHeatJ"]=rounded(e.friction_heat_j,1.e6);
        result["wearWorkJ"]=rounded(e.wear_j,1.e6);
    }
    if(e.article_serial>0)result["articleId"]=e.article_serial;
    if(e.feed>=0)result["feed"]=e.feed;
    if(e.barrel>=0)result["barrel"]=e.barrel;
    if(e.metal && e.weapon==Weapon::gun){
        const auto& contact=*e.metal;
        result["airLossJ"]=rounded(contact.air_j,100.);
        result["windWorkJ"]=rounded(contact.wind_j,100.);
        result["pathM"]=rounded(contact.distance_m,100.);
        result["entryJ"]=rounded(contact.near_j,100.);
        if(contact.shell_j>0.)result["shellJ"]=rounded(contact.shell_j,100.);
        if(contact.reserve_j>0.){
            result["reserveJ"]=rounded(contact.reserve_j,100.);
            result["carryJ"]=rounded(contact.carry_j,100.);
            result["recoilJ"]=rounded(contact.recoil_j,100.);
            result["thermalJ"]=rounded(contact.thermal_j,100.);
            result[e.name=="store_strike"?"wallHeatJ":"rimJ"]=rounded(contact.heat_j,100.);
            result["releaseOffset"]=vector(contact.release);
            result["releaseDelay"]=rounded(contact.release_s,1.e6);
            result["visibleFragments"]=contact.glints.size();
        }
        if(contact.far_j>0.){
            result["backJ"]=rounded(contact.far_j,100.);
            result["backOffset"]=vector(contact.back);
            result["backDelay"]=rounded(contact.delay_s,1.e6);
        }
    }
    if(e.name=="store_strike"){
        result["otherId"]=e.other_serial;
        result["struckStore"]=int(e.struck);
        result["fin"]=e.store_plate;
        result["contactWorkJ"]=rounded(e.deposited-e.burst_work_j,100.);
        if(e.burst_work_j>0.)result["burstWorkJ"]=rounded(e.burst_work_j,100.);
        result["kineticJ"]=rounded(e.kinetic_j,100.);
        result["exitJ"]=rounded(e.remaining_j,100.);
    }
    // The game's cannon reserve accelerates fragments. A pressure
    // wave would spend it a second time in the sound and image paths.
    if(e.source_energy>0.){
        if(e.weapon==Weapon::gun)result["scatterJ"]=rounded(e.source_energy,100.);
        else result["sourceJ"]=rounded(e.source_energy,1.);
    }
    if(e.cloud_kg>0.){
        result["caseJ"]=rounded(e.case_j,100.);
        result["airJ"]=rounded(e.air_j,100.);
        result["escapedJ"]=rounded(e.escaped_j,100.);
        result["movingKg"]=rounded(e.cloud_kg,1.e6);
        transfer_times(result,e.transfer,e.propagation_s);
        result["toSurface"]=vector(e.to_surface);
    }
    if(e.surface){
        const auto& s=*e.surface;
        result["ground"]={{"material",s.material},{"solid",s.solid},{"normal",vector(s.normal)},
            {"incoming",vector(s.velocity)},{"normalJ",rounded(s.normal_j,100.)},{"rain",rounded(s.rain)},
            {"loose",s.soil.loose},{"density",s.soil.density},{"shear",s.soil.shear_mps},{"silt",s.silt}};
    }
    if(e.surface || e.name=="direct" || e.name=="proximity" || e.name=="inert_contact" || e.name=="inert_exit" || e.name=="ricochet"){
        result["contactWorkJ"]=rounded(std::max(0.,e.deposited-e.burst_work_j),100.);
        result["burstWorkJ"]=rounded(e.burst_work_j,100.);
        if(e.kinetic_j>0.){
            result["kineticJ"]=rounded(e.kinetic_j,100.);
            result["exitJ"]=rounded(e.remaining_j,100.);
        }
        if(e.source_energy>0.){
            result["spread"]=spread_name(e.weapon==Weapon::gun?Spread::uniform:burst_fit(e.weapon).distribution);
        }
        if(e.weapon!=Weapon::gun && payload(e.weapon)){
            result["fuze"]=e.source_energy<=0.?"inert":e.name=="proximity"?"proximity":"contact";
            result["carrier"]=vector(e.carrier);
            if(e.metal)result["visibleFragments"]=e.metal->glints.size();
        }
    }
    if(e.weapon==Weapon::gun){
        result["gun"]=e.gun;
        const auto& weapon=gun_type(e.gun);
        result["boreMm"]=weapon.bore_mm;
        if(e.name=="gun"){
            result["tracer"]=e.tracer;
            result["axis"]=vector(e.effect_axis);
            result["carrier"]=vector(e.carrier);
            result["muzzleJ"]=rounded(.5*weapon.projectile_kg*weapon.speed_mps*weapon.speed_mps,100.);
            result["rpm"]=weapon.rpm;
            result["barrels"]=weapon.barrels;
        }
        result["roundKind"]=int(weapon.resolve(e.ammunition));
        if(e.gun>0 && (e.metal || e.name=="gun")){
            const auto& spec=world.slots.at(e.actor)->spec;
            const auto& feeds=gun_mount(spec.id).feeds;
            result["gunName"]=e.feed>=0 && e.feed<int(feeds.size()) && feeds[e.feed].type==e.gun?
                feeds[e.feed].label():weapon.label;
        }
    }
    if(!e.cause.empty()){result["operation"]=e.operation;result["cause"]=e.cause;}
    if(e.sound.joules>0.)result["vibration"]={rounded(e.sound.frequency),rounded(e.sound.joules,1.e6),rounded(e.sound.loss)};
    if(!e.received.empty()){
        auto& work=result["received"]=json::array();
        for(const auto& r:e.received){
            work.push_back({{"part",r.part},{"workJ",rounded(r.work,e.contact_patches?1.e6:100.)},{"openingM2",rounded(r.opening,1.e6)}});
            if(r.heat_j>0.)work.back()["rimJ"]=rounded(r.heat_j,100.);
            if(r.path_m>0.){
                work.back()["pathM"]=rounded(r.path_m,1.e6);
                work.back()["contactWorkJ"]=rounded(r.direct_j,100.);
            }
        }
    }
    const bool contact=e.name=="collision" || e.name=="scrape" || e.name=="impact" ||
        e.name=="bridge" || e.name=="structure" || e.name=="railway" || e.name=="fitting" ||
        e.name=="water" || e.name=="part_impact" || e.name=="water_fragment";
    if(e.name=="impact" || e.name=="scrape" || e.name=="part_impact"){
        const auto soil=Subsoil::of(world.ground.soil(e.point.lat,e.point.lon));
        result["ground"]={{"shear",soil.shear_mps},{"density",soil.density},{"loose",soil.loose}};
    }
    if(contact)result["workJ"]=rounded(e.deposited,e.contact_patches?1.e6:100.);
    else if(e.reach>0. || e.deposited>0.){
        result["axis"]=vector(e.effect_axis);
        result["reach"]=rounded(e.reach);
        result["workJ"]=rounded(e.deposited,100.);
        result["sectors"]=e.sectors;
        if(e.first_axis.squared()>.5){
            result["arcStart"]=vector(e.first_axis);
            auto& travel=result["arc"]=json::array();
            for(double value:e.arc)travel.push_back(rounded(value,10000.));
            if(e.arc_seconds)result["arcSeconds"]=*e.arc_seconds;
        }
    }
    // Keep the ringing member's actual material and effective geometry in
    // the recording. Do not expose unrelated aircraft or solver internals.
    if(contact || e.name=="separation" || e.name=="shedding" || e.name=="strut_loss" ||
       e.name=="mount_lost" || !e.received.empty()){
        const bool hit=e.name=="direct" || e.name=="proximity" || e.name=="inert_contact" || e.name=="inert_exit" || e.name=="ricochet";
        const int slot=hit?e.target:e.actor;
        const auto& panel=e.resonator;
        int part=panel.part;
        const auto* tank=external_tank(e.weapon);
        if(slot>=0 && slot<int(world.slots.size()) && (part>=0 || tank) && part<part_count && panel.mass_kg>0.){
            const auto& actor=*world.slots[slot];
            const auto material=tank?tank->skin:section_material(actor.spec,part);
            result["resonator"]={{"part",part},{"half",vector(panel.half)},{"massKg",rounded(panel.mass_kg,10000.)},
                {"impact",vector(panel.strike)},{"fractureJ",rounded(panel.fracture_j,100.)},
                {"density",material.density},{"youngPa",material.young},{"yieldPa",material.yield},
                {"ductility",material.ductility},{"plastic",rounded(panel.plastic)}};
            if(tank){
                result["resonator"]["liquidKg"]=rounded(panel.liquid_kg,1.e4);
                result["resonator"]["openingM2"]=rounded(panel.aperture_m2,1.e8);
            }
        }
    }
    return result;
}

// Keep the regular JSON API and split local recorder on the exact same
// builders. Each worker owns a different JSON tree. Visibility, terrain,
// packet-side effect buffers and contact ordering stay on the session thread.
void flight_readings(json& frame,World& w,int id){
    const auto& a=w.at(id);
    frame["state"]=instruments(a);
    frame["state"]["time"]=rounded(w.time(),1000000.);
    frame["state"]["environmentTime"]=rounded(w.time()*w.mission.environment_rate,10000.);
    frame["state"]["lifeHours"]=rounded(a.hours_at_start+w.time()/3600.);
    frame["state"]["serviceLife"]=a.spec.service_hours;
    frame["state"]["initialHealth"]=rounded(a.condition_at_start);
    frame["state"]["wearMode"]=w.mission.wear_mode;
    frame["state"]["assistLevel"]=w.mission.assist_level;
    const auto gust=a.air_sample?*a.air_sample:
        wind_across(w.mission,a.geo(),w.time(),a.frame(),a.spec.span_m,a.spec.length_m);
    auto& state=frame["state"];
    if(a.surface_work.part>=0)state["surfaceWork"]=surface_meter(a.surface_work);
    if(strut_instrumented(a.spec) && a.end!=End::shattered){
        auto& groups=state["tyres"]=json::array();
        auto& struts=state["struts"]=json::array();
        for(int i=0;i<a.spec.leg_count;++i){
            const auto& wheel=a.flight.wheels[i];
            const auto* fit=gear_leg(a.spec.id,i);
            struts.push_back({{"pistonM",rounded(wheel.piston_m,1.e6)},{"strokeM",fit?fit->stroke:0.},
                {"tyreM",rounded(wheel.tyre_m,1.e6)},{"bufferM",rounded(wheel.buffer_m,1.e6)},
                {"springJ",rounded(wheel.elastic_j,100.)},{"lossW",rounded(wheel.dissipation_w,100.)},
                {"bufferN",rounded(wheel.buffer_n,100.)}});
            auto& rows=groups.emplace_back(json::array());
            for(int k=0;k<wheel.count;++k){
                const auto& patch=wheel.tyres[k];
                rows.push_back({{"point",vector(patch.point)},{"force",vector(patch.force)},
                    {"loadN",rounded(patch.load_n,100.)},{"stroke",rounded(patch.compression_m,1.e6)},
                    {"speed",rounded(patch.speed_mps)}});
            }
        }
    }
    const auto& flight=a.flight;
    const double rh=moisture(w.mission,gust,flight.altitude_m);
    state["airC"]=rounded(flight.static_air_c,100.);
    state["soundMps"]=rounded(flight.sound_mps,100.);
    state["staticPa"]=rounded(flight.static_pressure_pa,1.);
    state["humidity"]=rounded(rh);
    // Only report a cloud where the surviving strip is actually loaded.
    // Local suction peaks and the optical water scale are fitted.
    auto& mist=state["vapor"]=json::array();
    for(int side=0;side<2;++side){
        const auto& wing=a.structure.wing_state(side);
        for(int i=0;i<section_count;++i){
            const auto& strip=wing.strip[i];
            if(strip.area<=0. || strip.fraction<=0. || flight.wow || a.end!=End::flying)continue;
            const bool tip=i==section_count-1 || wing.strip[i+1].fraction<.01;
            const auto suction=std::min(flight.qbar_pa*1.9,(tip?1.48:.92)*std::abs(strip.normal)/strip.area);
            const auto liquid=condensate(flight.static_air_c,flight.static_pressure_pa,rh,suction);
            if(liquid>1.e-6)mist.push_back({side,i,vector(strip.point),rounded(liquid*1000.),tip});
        }
    }
    // Aft expansion at the wing/body junction. Estimate the local
    // pressure deficit from the dynamic head and the transonic peak.
    // Only water that actually condenses contributes to opacity.
    const double ratio=flight.tas_mps/std::max(1.,flight.sound_mps);
    if(!flight.wow && a.end==End::flying && ratio>.76){
        const double peak=std::exp(-std::pow((ratio-1.)/.171,2.));
        const double drop=flight.qbar_pa*(.046+.157*peak);
        const double water=condensate(flight.static_air_c,flight.static_pressure_pa,rh,drop);
        state["expansionWater"]=rounded(1000.*water,1.e4);
        // Share of the deficit at which this air first saturates. It sets
        // how far from the wing the cloud can reach.
        double dry=0.,wet=1.;
        for(int i=0;water>0. && i<10;++i){
            const double mid=.5*(dry+wet);
            (condensate(flight.static_air_c,flight.static_pressure_pa,rh,mid*drop)>0.?wet:dry)=mid;
        }
        state["expansionOnset"]=rounded(wet);
    }
    const auto ice=ice_saturation(flight.static_air_c,rh);
    state["iceSaturation"]=rounded(ice);
    if(ice>1. && flight.static_air_c< -35.){
        auto& trails=state["contrails"]=json::array();
        for(int i=0;i<a.spec.engine_count;++i){
            const auto& motor=a.structure.part(engine_part(i));
            if(!motor.active || motor.detached || flight.engines[i].fuel_kg_h<=0.)continue;
            const Vec exhaust=motor.center+Vec{0.,0.,motor.half.z};
            const double rate=flight.engines[i].fuel_kg_h/3600.;
            const double opacity=(1.-std::exp(-rate*2.))*(1.-std::exp(-4.*(ice-1.)));
            trails.push_back({i,vector(exhaust),rounded(opacity)});
        }
    }
    frame["state"]["wind"]={rounded(gust.north+a.initial.wind_north_mps),rounded(gust.east+a.initial.wind_east_mps),rounded(gust.up)};
    frame["state"]["atmosphere"]={{"base",rounded(gust.base)},{"top",rounded(gust.top)},
        {"cover",rounded(gust.cover)},{"density",rounded(gust.condensate)},{"convection",rounded(gust.convection)},
        {"rain",rounded(gust.rain)},{"msl",rounded(gust.pressure_hpa)},{"shear",rounded(gust.shear)},
        {"wingWindDelta",rounded(2.*gust.shear)},{"cooling",rounded(gust.cooling)}};
    // The part of that air which wings have set in motion: at the centre, from
    // one wing tip to the other, and the circulation of the own wing.
    const auto& wake=a.wake_air;
    frame["state"]["wingWake"]={{"north",rounded(-wake.centre.z)},{"east",rounded(wake.centre.x)},{"up",rounded(wake.centre.y)},
        {"across",rounded(a.spec.span_m*wake.gradient.lateral.y)},{"circulation",rounded(a.circulation)}};
    frame["state"]["surgeHeatJ"]=rounded(a.systems.state().surge_heat_j);
}
void flight_visuals(json& frame,World& w,int id,bool remote){
    frame["own"]=pose(w.at(id),true,remote);
    if(id==0 && w.mission.livery)frame["own"]["livery"]=w.mission.livery;
    if(!w.wake.parcels.empty()){
        auto& plumes=frame["plumes"]=json::array();
        for(const auto& gas:w.wake.parcels){
            if(gas.thermal<.0005 && gas.rate<.002)continue;
            plumes.push_back({{"id",gas.id},{"owner",gas.owner},{"part",gas.part},{"source",gas.source},
                {"position",location(gas.position)},{"velocity",vector(gas.velocity)},
                {"age",rounded(gas.age,1.e5)},{"radius",rounded(gas.radius,1.e4)},
                {"thermalKg",rounded(gas.thermal,1.e6)},{"burnW",rounded(gas.rate*jet_fuel_heat_j_kg,1.)}});
        }
        if(plumes.empty())frame.erase("plumes");
    }
    if(!w.flashes.empty()){
        auto& flashes=frame["lightning"]=json::array();
        for(const auto& flash:w.flashes){
            auto channel=json::array();
            for(const auto& p:flash.channel)channel.push_back(location(p));
            flashes.push_back({{"id",flash.id},{"channel",std::move(channel)},{"excitation",rounded(flash.excitation,1.e6)},
                {"age",rounded((w.tick-flash.tick-flash.fraction)*w.step_dt,1.e5)}});
        }
    }
}

json view(World& w,int id,bool director,int since,FragmentView& visible,bool remote=false,std::vector<double>* sites=nullptr,bool split=false) {
    const auto& a=w.at(id);
    json frame{{"ok",true},{"tick",w.tick},{"hz",w.hz},{"slot",a.id},
               {"objective",w.objective},{"practice",location(w.practice)},{"hit",w.practice_hit}};
    if(!w.mission.participants.empty()){
        frame["allAI"]=w.observing();
        director|=w.observing();
    }
    if(!split){
        flight_readings(frame,w,id);
        flight_visuals(frame,w,id,remote);
    }
    auto& peers=frame["peers"]=json::array();
    auto& debris=frame["debris"]=json::array();
    auto& objects=frame["objects"]=json::array();
    auto& decoys=frame["decoys"]=json::array();
    auto& events=frame["events"]=json::array();
    auto& rubble=frame["wreckage"]=json::array();
    const auto can_see=[&](Geo target) {
        return director || w.visible_from(id,target);
    };
    for(const auto& other:w.slots){
        if(other->id==a.id || !can_see(other->geo()))continue;
        json entry=pose(*other,director || Vec::between(a.geo(),other->geo()).squared()<2500.*2500.,remote);
        if(other->id==0 && w.mission.livery)entry["livery"]=w.mission.livery;
        if(director)entry["state"]=instruments(*other);
        peers.push_back(std::move(entry));
    }
    // Signs, lights and wind cones that were struck. The rest stands as charted.
    // Each length as its turn about the foot and the shift that goes with it,
    // in the axes of the strip, and whether it still stands on its base.
    json struck=json::array();
    for(const auto& [id,item]:w.fittings.active)if(item.disturbed){
        json moved=json::array();
        for(std::size_t i=0;i<item.pieces.size();++i){
            const auto& p=item.pieces[i];
            const auto& b=p.body.basis;
            Motion turned;
            turned.basis.right=item.axes.body(b.right);turned.basis.up=item.axes.body(b.up);turned.basis.back=item.axes.body(b.back);
            const Vec shift=item.axes.body(p.place)-turned.basis.world(p.rest),turn=turned.attitude();
            if(p.tied && shift.squared()<1.e-6 && turn.squared()<1.e-6)continue;
            moved.push_back({i,p.tied?1:0,rounded(shift.x),rounded(shift.y),rounded(shift.z),
                             rounded(turn.x,1.e5),rounded(turn.y,1.e5),rounded(turn.z,1.e5)});
        }
        if(moved.empty())continue;
        const auto& r=runways()[std::size_t(item.strip)];
        struck.push_back({{"strip",std::string(r.airport)+"-"+std::string(r.number)},{"kind",int(item.kind)},{"row",item.row},{"pieces",std::move(moved)}});
    }
    if(!struck.empty())frame["fittings"]=std::move(struck);
    const auto around=[&](Geo place,int owner){return air_at(w.mission,place,w.time(),w.at(owner).initial.ground_m);};
    for(const auto& part:w.debris)if(can_see(part.pos)){
        debris.push_back({{"serial",part.serial},{"pivot",vector(part.source_center)},{"mass",rounded(part.mass,10.)},{"half",vector(part.half)},{"owner",part.owner},{"part",part.part},{"rest",part.stopped},{"position",location(part.pos)},
                          {"angles",vector(part.attitude)},{"velocity",vector(part.vel)},{"age",rounded(part.age)}});
        if((part.part==RootL || part.part==RootR) && part.cluster.empty()){
            debris.back()["shift"]=vector(part.removed_center);
            debris.back()["fuelKg"]=rounded(part.fuel,1.e5);
        }
        if(gear_part_id(part.part))debris.back()["wheelTurn"]=rounded(part.wheel_turn,1.e5);
        if(part.part==Nose){
            const auto& owner=w.at(part.owner);
            debris.back()["seatedMask"]=seat_attachments(owner,[&](int tile){
                if(part.cluster.empty())return part.material.strain[tile]<1.f;
                return std::any_of(part.cluster.begin(),part.cluster.end(),
                    [tile](const auto& entry){return entry.tile==tile;});
            });
        }
        if(part.rotor.inertia>0.){
            const auto& r=part.rotor;
            auto& rotor=debris.back()["rotor"];
            rotor={rounded(r.phase,1.e5),rounded(r.speed,1.e3),rounded(r.pitch,1.e2)};
            if(r.paired)rotor.push_back(r.tips);
        }
        if(part.surface_work.part>=0)debris.back()["surfaceWork"]=surface_meter(part.surface_work);
        if(part.carrier){
            auto& item=debris.back();
            item["carrier"]=part.carrier;
            item["ties"]=part.fasteners.size();
            item["jointN"]=rounded(part.joint_load,10.);
        }
        if(part.spray.fire>.001 || part.spray.mist_kg>.0001 || part.spray.plume_w>=.5){
            auto& item=debris.back();
            item["vent"]=vector(part.leak_point-part.removed_center);
            item["fire"]=rounded(part.spray.fire);
            item["burnW"]=rounded(part.spray.burn_kg_s*jet_fuel_heat_j_kg,1.);
            item["plumeW"]=rounded(part.spray.plume_w,1.);
            item["hotGasKg"]=rounded(part.spray.hot_products_kg,1.e5);
            item["airDensity"]=rounded(around(part.pos,part.owner).density,1.e5);
            item["mistKg"]=rounded(part.spray.mist_kg,1.e5);
        }
        if(part.store!=Weapon::none){
            debris.back()["store"]=int(part.store);
            debris.back()["fuelKg"]=rounded(part.fuel,1.e5);
            debris.back()["station"]=part.station;
            if(part.store_hi>part.store_lo)
                debris.back()["storeSlice"]={rounded(part.store_lo,1.e5),rounded(part.store_hi,1.e5)};
            if(const auto* fit=external_tank(part.store)){
                auto& item=debris.back();
                const auto air=around(part.pos,part.owner);
                const double v2=(part.vel-air.wind).squared();
                item["qbar"]=rounded(.5*air.density*v2,10.);
                item["recoveryHeat"]=recovery_heat(air.temperature_c,v2);
                item["capacityKg"]=fit->capacity()*part.wall.remaining;
                item["leakKgS"]=rounded(part.leak_kg_s,1.e5);
                item["openingM2"]=rounded(part.wall.area_m2,1.e8);
                item["vent"]=vector(part.leak_point-part.removed_center);
                item["mistKg"]=rounded(part.spray.mist_kg,1.e5);
                item["burnW"]=rounded(part.spray.burn_kg_s*jet_fuel_heat_j_kg,1.);
                item["burnedKg"]=rounded(part.spray.burned_kg,1.e5);
                item["ventedKg"]=rounded(part.spray.vented_kg,1.e5);
            }
        }
        if(!part.sheet_rails.empty()){
            auto& item=debris.back();
            item["shift"]=vector(part.removed_center);
            // Each row is an index and twelve membership bits. No
            // vertex arrays or mesh names need to travel with the tape.
            std::array<unsigned,span_cells> rows{};
            for(const auto& cell:part.cluster)rows[cell.tile/depth_cells]|=1u<<(cell.tile%depth_cells);
            item["panelRails"]=part.sheet_rails;
            auto& sheet=item["panel"]=json::array();
            for(int i=0;i<span_cells;++i)if(rows[i])sheet.push_back((i<<depth_cells)|rows[i]);
        }else if(!part.cluster.empty() || part.material.changed){
            auto& item=debris.back();
            item["shift"]=vector(part.removed_center);
            const bool cluster=!part.cluster.empty();
            std::array<bool,MaterialGrid::size> available{};
            if(cluster){
                const auto& member=w.at(part.owner).structure.part(part.part);
                item["axis"]=MaterialGrid::axis(member.half);
                item["cellOrigin"]=vector(member.center);
                item["cellHalf"]=vector(member.half);
                for(const auto& cell:part.cluster)available[cell.tile]=true;
            }else item["axis"]=MaterialGrid::axis(part.half);
            auto& cuts=item["cells"]=json::array();
            for(int i=0;i<MaterialGrid::size;i+=4){
                unsigned bits=0;
                for(int j=0;j<4;++j){
                    float v=cluster?(available[i+j]?0.f:1.f):part.material.strain[i+j];
                    bits|=(v>=1.f?15u:static_cast<unsigned>(v*14))<<(4*j);
                }
                cuts.push_back(bits);
            }
        }
    }
    for(const auto& o:w.objects)if(can_see(o.pos)){
        const auto air=around(o.pos,o.owner);
        const double v2=(o.vel-air.wind).squared();
        objects.push_back({{"id",o.serial},{"owner",o.owner},{"type",int(o.type)},{"position",location(o.pos)},
                          {"velocity",vector(o.vel)},{"age",rounded(o.age)},{"fault",o.fault},{"remaining",rounded(o.reserve)},
                          {"ambientPa",rounded(air.pressure_pa,1.)},
                          {"qbar",rounded(.5*air.density*v2,10.)},{"recoveryHeat",recovery_heat(air.temperature_c,v2)},
                          {"battery",rounded(o.charge)},{"attached",o.attached_to},{"part",o.attachment},
                          {"axis",vector(o.attached_to>=0?w.at(o.attached_to).frame().world(o.axis):(o.test_body?(o.vel-w.at(o.owner).velocity()).normalized():o.forward()))},{"power",rounded(o.motor)},{"smoke",rounded(o.plume)}});
        if(o.type==Weapon::gun){
            objects.back()["gun"]=o.gun;
            objects.back()["tracer"]=o.tracer;
            objects.back()["traceLight"]=rounded(tracer_light(o));
            objects.back()["roundKind"]=int(o.round_kind());
            if(o.barrel>=0){
                objects.back()["barrel"]=o.barrel;
                objects.back()["feed"]=o.feed;
            }
            if(o.shell_work_j>0.)objects.back()["shellJ"]=rounded(o.shell_work_j,100.);
            objects.back()["airDrag"]=!o.test_body || w.mission.test.gun_air;
            objects.back()["airLossJ"]=rounded(o.drag_j,100.);
            objects.back()["windWorkJ"]=rounded(o.wind_j,100.);
            objects.back()["pathM"]=rounded(o.path_m,100.);
            objects.back()["kineticJ"]=rounded(.5*o.mass_kg()*o.vel.squared(),100.);
            if(o.crossed>=0)objects.back()["crossed"]=o.crossed;
            objects.back()["boreMm"]=gun_type(o.gun).bore_mm;
            objects.back()["massKg"]=o.mass_kg();
        }
        if(payload(o.type)){
            objects.back()["fuze"]=o.isolated_load()?"inert":!o.test_body && o.age<Effector::safe_seconds?"safe":
                o.test_body && w.mission.test.contact_only?"contact":"proximity";
        }
        if(!o.test_body && motor_fit(o.type).fraction>0.){
            const auto jet=exhaust_jet(o,air);
            auto& obj=objects.back();
            obj["jet"]={rounded(jet.depth),rounded(jet.width),rounded(jet.particles),rounded(jet.mist)};
            obj["jetAxis"]=vector(jet.axis);
            obj["aftM"]=Avionics::envelope(o.type).z+Avionics::axial_offset(o.type);
            obj["jetWind"]=vector(air.wind);
            obj["motorSeconds"]=rounded(o.drive.elapsed,1.e6);
            obj["thrustN"]=rounded(o.thrust_n,10.);
            obj["radiusM"]=Avionics::body_radius(o.type);
            if(o.drive.jet_j>0.){
                obj["jetJ"]=rounded(o.drive.jet_j);
                obj["onSkinJ"]=rounded(o.drive.on_skin_j);
                obj["ingestedJ"]=rounded(o.drive.inlet_j);
            }
            if(o.type==Weapon::r73 || o.type==Weapon::aim9x)obj["vane"]=vector(o.vane_deflection);
        }
        if(const auto* phase=o.observation()){
            auto& item=objects.back();
            item["trackState"]=phase;
            item["massKg"]=rounded(o.mass_kg());
            item["thrustN"]=rounded(o.thrust_n,10.);
            if(!o.test_body && motor_fit(o.type).fraction>0.){
                item["motorC"]=rounded(o.drive.temperature(o.type),10.);
                item["motorImpulseNs"]=rounded(o.drive.impulse_ns,10.);
            }
            item["signalSource"]=o.sample.name();
            if(o.sample.gap!=SignalGap::none)item["signalGap"]=o.sample.cause();
            item["signalLevel"]=rounded(o.sample.strength);
            if(!o.test_body && receiver(o.type)!=Receiver::none && o.attached_to<0)
                item["detector"]=receiver_meter(o.detector,!o.offline() && o.charge>0.);
            if(o.load_g>=0. && std::isfinite(o.load_g) && o.attached_to<0)
                objects.back()["loadG"]=rounded(o.load_g,100.);
        }
        if(o.damage.work_j>0.){
            auto& item=objects.back();
            item["storeWorkJ"]=rounded(o.damage.work_j,100.);
            item["finWorkJ"]=rounded(o.damage.fin_j,100.);
            item["storeStrain"]=o.damage.strain;
            item["unitLoss"]=o.damage.loss;
            item["spin"]=vector(o.spin);
            item["motorFailed"]=o.stopped_motor();item["inert"]=o.isolated_load();
        }
        if(o.up.squared()>.5)objects.back()["up"]=vector(o.attached_to>=0?
            w.at(o.attached_to).frame().world(o.up):o.up);
        if(o.type==Weapon::r73 && o.attached_to<0 && o.motor>0.)
            objects.back()["directionRate"]=vector(o.direction_rate);
    }
    for(const auto& d:w.decoys)if(can_see(d.pos))
        decoys.push_back({{"hot",d.hot},{"position",location(d.pos)},{"age",rounded(d.age)}});
    int shown=0,owner=-1,consecutive=0;
    // Local clients already transfer each piece in a packed array. Collapse
    // adjacent, effect-free runs without changing the order of any piece.
    auto flush=[&](){
        if(consecutive>0)rubble.push_back({{"owner",owner},{"count",consecutive},{"rangeOnly",true}});
        consecutive=0;
    };
    visible.collect(w,id,director);
    for(const auto& range:visible.ranges){
        const auto& cloud=w.wreckage[range.index];
        const int count=range.count;
        if(sites){
            for(size_t i=0;i<cloud.marks.size();++i){
                const auto& m=cloud.marks[i];
                const double radius=m.radius();
                if(radius<1.1 && m.hot_mass<2.5)continue;
                sites->insert(sites->end(),{
                    double(cloud.serial)*64.+double(i),rounded(cloud.origin.lat,1.e8),rounded(cloud.origin.lon,1.e8),rounded(cloud.origin.alt,1000.),
                    rounded(m.point.x,100.),rounded(m.point.y,100.),rounded(m.point.z,100.),
                    rounded(radius,100.),rounded(m.burning(cloud.age),1000.),rounded(cloud.age)});
            }
        }
        const bool dust=(cloud.wet || cloud.ground_contact) && cloud.work>=109999.;
        if(sites && (cloud.age>14.751 || (!dust && cloud.spray.hot_products_kg<.001))){
            if(cloud.owner!=owner)flush();
            owner=cloud.owner;
            consecutive+=count;
            continue;
        }
        flush();
        json group{{"at",location(cloud.origin)},{"owner",cloud.owner},{"id",cloud.serial},{"count",count},
                   {"wet",cloud.wet},{"age",rounded(cloud.age)},{"fuel",rounded(cloud.fuel,10.)},
                   {"groundContact",cloud.ground_contact},{"hotGasKg",rounded(cloud.spray.hot_products_kg,1.e5)},
                   {"burnW",rounded(cloud.spray.burn_kg_s*jet_fuel_heat_j_kg,1.)},
                   {"work",rounded(cloud.work,1.)}};
        auto& marks=group["marks"]=json::array();
        if(!sites)for(unsigned i=0;i<cloud.marks.size();++i){
            const auto& mark=cloud.marks[i];
            if(mark.radius()<1.1 && mark.hot_mass<2.5)continue;
            marks.push_back({i,rounded(mark.point.x,100.),rounded(mark.point.y,100.),
                            rounded(mark.point.z,100.),rounded(mark.radius(),100.),
                            rounded(mark.burning(cloud.age),1000.)});
        }
        if(remote && shown<128 && count>0){
            auto& batch=group["instances"]=json::array();
            const int n=std::min({count,72,128-shown});
            std::vector<float> sample(size_t(count)*16);
            cloud.write(sample.data(),Vec::between(a.geo(),cloud.origin),count);
            for(int i=0;i<n;++i)for(int k=0;k<16;++k)
                batch.push_back(rounded(sample[16*(i*count/n)+k],1000.));
            shown+=n;
        }
        rubble.push_back(std::move(group));
    }
    flush();
    if(sites && !sites->empty())frame["siteCount"]=sites->size()/10;
    // A pressure train can continue after the first receipt was delivered.
    // Publish its new cumulative data under the same sequence number.
    for(const auto& e:w.history){
        const bool involved=director || e.actor==a.id || e.target==a.id;
        const bool visible_effect=!remote && !involved && e.weapon!=Weapon::none &&
            (e.surface || e.metal || e.name=="gun" || e.name=="direct" || e.name=="proximity") &&
            (std::max(e.tick,e.contact_until)>=since || (e.metal && (w.tick-e.tick)*w.step_dt<.19)) && can_see(e.point);
        if(std::max(e.tick,e.contact_until)>=since && (involved || visible_effect || e.name=="lightning" ||
          ((e.name=="impact" || e.name=="breakup" || e.name=="water_breakup" ||
            e.name=="collision" || e.name=="separation") && can_see(e.point))))
            events.push_back(event_json(e,w.step_dt,w));
        if(!e.metal || (!involved && !visible_effect))continue;
        const auto& r=*e.metal;
        const double age=(w.tick-e.tick-e.fraction)*w.step_dt;
        // Store only luminous faces in a short interval. In particular a
        // seek need not visit earlier ticks to recreate the same glints.
        auto show=[&](Vec offset,Vec axis,double work,double delay,const RoundContact::Facing& paint,
                      bool rear,int slot=0,double diameter=0.,double heat=0.){
            const double t=age-delay;
            if(!(work>=.005) || t<0. || t>=.18)return;
            auto reference=json::array();
            if(paint.part>=0)
                reference={e.target,paint.part,vector(paint.rest),rounded(paint.axis.x),rounded(paint.axis.y)};
            frame["metal"].push_back({e.sequence,rounded(t,1.e6),
                location((offset+r.carrier*delay).added_to(e.point)),vector(r.carrier),
                vector(axis),rounded(work,100.),gun_type(e.gun).bore_mm,std::move(reference),rear});
            if(slot){
                auto& sample=frame["metal"].back();
                sample[6]=rounded(diameter,100.);
                sample.push_back(slot);sample.push_back(rounded(heat,100.));
            }
        };
        show({},r.normal,r.near_j,0.,r.near_sheet,false);
        if(r.far_j>0.)show(r.back,r.travel,r.far_j,r.delay_s,r.far_sheet,true);
        int slot=0;
        for(const auto& g:r.glints)
            show(g.offset,g.axis,g.work,g.delay_s,g.sheet,g.outward,++slot,g.diameter_mm,g.heat);
    }
    return frame;
}

struct Session {
    std::string model_root;
    Terrain terrain;
    int plan_runway=-1;
    std::unique_ptr<Scenery> plan_scene;
    std::unique_ptr<World> world;
    std::unique_ptr<AircraftSlot> stand;
    int bench_tick=0;
    Mission bench_environment{};
    bool in_scene=false, service_bay=false;
    Vec reference_ground_speed{},bench_wind{};
    AirGradient bench_gradient{};
    double bench_alpha=0.,bench_lift=0.,bench_flaps=0.,bench_pitch=0.;

    // The display rig fixes the reference pose. Weather and airspeed are
    // taken at the displayed site, without advancing a flight or a tape.
    void sample_approach_air(AircraftSlot& a,double time){
        auto& f=a.flight;
        const auto basis=a.frame();
        const auto weather=wind_across(bench_environment,a.geo(),time,basis,a.spec.span_m,a.spec.length_m);
        bench_wind=Vec{a.initial.wind_east_mps,0.,-a.initial.wind_north_mps}+weather.velocity();
        bench_gradient=weather.gradient;
        const auto air=basis.body(reference_ground_speed-bench_wind);
        f.tas_mps=air.length();
        f.alpha_deg=std::hypot(air.y,air.z)>.0001?std::atan2(-air.y,-air.z)/radians:0.;
        f.beta_deg=f.tas_mps>.0001?std::atan2(air.x,std::hypot(air.y,air.z))/radians:0.;
        const double rho=air_density(f);
        f.qbar_pa=.5*rho*air.squared();
        f.mach=f.tas_mps/std::max(1.,f.sound_mps);
        f.cas_mps=f.tas_mps*std::sqrt(rho/1.225);
        f.east_mps=reference_ground_speed.x;
        f.climb_mps=reference_ground_speed.y;
        f.north_mps=-reference_ground_speed.z;
    }

    void bench_forces(AircraftSlot& a,const Actuators& drive){
        if(!in_scene)return;
        auto& f=a.flight;
        const auto& spec=a.spec;
        const double pressure_area=f.qbar_pa*spec.area_m2;
        const double cl=spec.plan.lift(f.alpha_deg);
        // Transfer control increments to the same equilibrium as the
        // trimmed flight. The stand reacts to any unbalanced resultant.
        const double clean=a.initial.airborne?bench_lift+cl-spec.plan.lift(bench_alpha):cl;
        const double high_lift=.51*(drive.flaps-bench_flaps);
        const double pitch=-.078*(drive.pitch-bench_pitch);
        f.aero_normal_n=pressure_area*(clean+high_lift+pitch+drive.aero.lift_delta);
        f.aero_roll_nm=pressure_area*spec.span_m*(drive.aero.roll_delta+drive.aero.roll_bias*cl);
        f.aero_drag_n=pressure_area*(.02+spec.plan.induced*clean*clean+drive.aero.drag);
        f.aero_force={0.,f.aero_normal_n,f.aero_drag_n};
        f.aero_pitch_nm=pressure_area*spec.plan.mean_chord*drive.aero.pitch_bias;
        f.aero_yaw_nm=pressure_area*spec.span_m*drive.aero.yaw_bias;
        f.nz=std::cos(f.pitch_deg*radians);
        f.acceleration={0.,gravity*f.nz,0.};
    }
    FragmentView visible;
    std::vector<double> sites;
    std::string result,record_members;
    std::vector<int> record_slots;
    std::unique_ptr<FrameWorkers> encoders;
    bool encoded=false;

    FrameWorkers* workers(){
        if(!encoders){
            const unsigned actors=world?unsigned(world->slots.size()):1u;
            encoders=std::make_unique<FrameWorkers>(frame_worker_count(actors));
        }
        return encoders.get();
    }
    void encode_frame(World& w,int id,bool director,int since,bool pack){
        std::string measurements,visuals;
        workers()->run<4>([&](unsigned lane){
            if(lane==0){
                encode_components(w.at(id),record_members);
            }else if(lane==1){
                json state;
                flight_readings(state,w,id);
                measurements=state.dump();
            }else if(lane==2){
                json model;
                flight_visuals(model,w,id,false);
                visuals=model.dump();
            }else{
                auto rest=view(w,id,director,since,visible,false,pack?&sites:nullptr,true);
                record_slots.clear();
                record_slots.push_back(id);
                for(const auto& peer:rest.at("peers"))record_slots.push_back(peer.at("slot").get<int>());
                result=rest.dump();
            }
        });
        // All three objects have at least one fixed key. Join only at
        // their outer braces, never search for delimiters in string data.
        result.reserve(result.size()+measurements.size()+visuals.size());
        result.back()=',';
        result.append(measurements,1,measurements.size()-2);
        result+=',';
        result.append(visuals,1);
        encoded=true;
    }

    explicit Session(const std::string& root,const std::string& map={}):model_root(root+"/fdm"),
        terrain(map.empty()?root+"/terrain/strait.acd":map){}

    // A single engine for the handbook. Leaves the world and the aircraft
    // on the stand alone. The reply is also a complete acoustic packet.
    std::unique_ptr<EngineBench> engine_rig;
    json engine_bench(const json& request){
        if(request.contains("aircraft"))
            engine_rig=std::make_unique<EngineBench>(model_root,request.at("aircraft").get<std::string>());
        if(!engine_rig)throw std::invalid_argument("Choose an engine first");
        auto& rig=*engine_rig;
        BenchSetting cell;
        cell.speed=scalar(request.value("speed",0.),0.,1.);
        cell.reheat=scalar(request.value("reheat",0.),0.,1.);
        cell.altitude_m=scalar(request.value("altitude",0.),0.,12000.);
        cell.warm_c=scalar(request.value("warm",0.),-50.,50.);
        cell.mach=scalar(request.value("mach",0.),0.,2.);
        cell.recovery=scalar(request.value("recovery",1.),.5,1.);
        rig.run(cell,scalar(request.value("seconds",0.),0.,1.));
        const auto& e=rig.engine();
        const auto& air=rig.air();
        const json motor={rounded(e.n1/100.),rounded(e.nozzle),rounded(e.afterburner?rig.reheat():0.),rounded(e.n2/100.),
            int(EngineStage::running),rounded(e.fuel_kg_h,10.),1.,rounded(e.thrust_n,10.),rounded(e.shaft_rpm,10.),
            rounded(e.blade_deg,10.),rounded(e.prop_angle),rounded(e.egt_c,10.),rounded(rig.casing_m()),false};
        const json still=json::array({0.,0.,0.});
        const json pose={{"id",rig.type().id},{"slot",0},{"position",still},{"velocity",still},{"angles",still},
                         {"motors",json::array({motor})},{"canopy",0.}};
        return {{"ok",true},{"hz",int(std::lround(1./fixed_dt))},{"tick",rig.ticks()},{"own",pose},
                {"state",{{"airC",rounded(air.static_air_c)},{"staticPa",rounded(air.static_pressure_pa,1.)},
                          {"soundMps",rounded(air.sound_mps)},{"tas",rounded(air.tas_mps)},{"qbar",0.},
                          {"humidity",.5},{"agl",1.5},{"wind",still}}},
                {"mount",vector(rig.type().units[0].point)},{"idle",rounded(rig.idle())},{"limit",rounded(rig.limit())},
                {"augmented",rig.type().units[0].augmented},{"shaft",rig.type().shafts()},{"leastMach",rig.least_mach()},{"mostMach",rig.most_mach()},{"ceiling",rig.ceiling_m()}};
    }

    json exercise(const json& request){
        if(request.contains("config")){
            const auto m=parse_mission(request.at("config"),terrain.chart());
            Start s;
            s.aircraft=m.aircraft;s.fuel=m.fuel;s.starting_power=0.;
            s.airborne=!request.value("parked",false);
            if(s.airborne && request.value("approach",false)){
                s.gear_down=true;
                s.initial_flaps=.5;
            }
            Avionics fit;
            fit.set_loadout(m,airframe(s.aircraft));
            s.mounts_kg=fit.suspended();
            s.stores_cd=fit.drag(airframe(s.aircraft));
            s.store_kg=fit.weight()[0]+fit.weight()[1];
            s.latitude_deg=runways()[m.runway].threshold.lat;
            s.longitude_deg=runways()[m.runway].threshold.lon;
            s.ground_m=runways()[m.runway].threshold.alt;
            s.altitude_m=s.ground_m+3.+airframe(s.aircraft).gear_height_m;s.heading_deg=0.;
            in_scene=request.contains("site");
            service_bay=request.value("maintenance",false) && !in_scene;
            bench_environment=m;
            bench_gradient={};bench_wind={};
            if(in_scene){
                const auto& site=request.at("site");
                s.latitude_deg=scalar(site.at("lat"),-90.,90.);
                s.longitude_deg=scalar(site.at("lon"),-180.,180.);
                s.ground_m=scalar(site.at("ground"),-500.,12000.);
                s.altitude_m=scalar(site.at("altitude"),-500.,32000.);
                s.heading_deg=wrap_deg(scalar(site.at("heading"),-720.,720.));
                s.temperature_c=m.temperature;
                s.pressure_hpa=m.pressure_msl;
                s.observed_air=m.measured;
                const Vec breeze=prevailing_wind(m);
                s.wind_north_mps=-breeze.z;
                s.wind_east_mps=breeze.x;
                s.hot=s.airborne || !site.value("cold",false);
                if(s.airborne){
                    s.tas_mps=scalar(site.at("speed"),1.,600.);
                    s.starting_power=.485;
                    if(s.gear_down)s.climb_mps=-.052336*s.tas_mps;
                    if(s.fuel>.01)if(auto trimmed=Dynamics::trim(model_root,s,balanced_air))s=*trimmed;
                }else s.tas_mps=0.;
            }
            auto next=std::make_unique<AircraftSlot>(0,0,Control::computer,model_root,s,m);
            auto& f=next->flight;
            // The ground start has already placed the body on the actual
            // tyre support line. A level stand would bury an extended nose
            // strut and lift the main gear on nose-high aircraft.
            f.p_rad_s=f.q_rad_s=f.r_rad_s=0.;
            f.nz=1.;f.wow=false;
            if(!in_scene || !s.airborne){
                f.tas_mps=f.mach=f.qbar_pa=f.cas_mps=f.alpha_deg=f.beta_deg=f.roll_deg=0.;
                if(s.airborne)f.pitch_deg=0.;
                f.north_mps=f.climb_mps=f.east_mps=0.;
                f.aero_normal_n=f.aero_roll_nm=f.aero_pitch_nm=f.aero_yaw_nm=f.aero_drag_n=0.;
                f.aero_force={};
            }
            if(service_bay){
                next->commands.run.fill(false);
                next->systems.connect_service_cart(true);
                for(auto& engine:f.engines){engine={};engine.egt_c=f.static_air_c;}
            }
            reference_ground_speed=next->velocity();
            bench_alpha=f.alpha_deg;
            bench_lift=f.qbar_pa>1.?f.aero_normal_n/(f.qbar_pa*next->spec.area_m2):0.;
            if(in_scene && s.airborne && std::abs(bench_lift)<.001)
                bench_lift=next->spec.plan.lift(bench_alpha);
            if(in_scene)sample_approach_air(*next,0.);
            auto controls=next->systems.state().controls;
            controls.mounts_kg=s.mounts_kg;
            bench_flaps=controls.flaps;bench_pitch=controls.pitch;
            if(in_scene || service_bay){
                next->structure.aerodynamics(f,next->systems.state(),next->elastic.state(),controls,bench_gradient,0.);
                bench_forces(*next,controls);
            }
            next->structure.settle_wings(f,controls,next->elastic,next->sweep);
            // A static display does not run the JSB suspension transient.
            // Resolve the same support compression at the selected mass.
            const double stroke=s.airborne?0.:next->spec.static_compression(f.mass_kg);
            next->strut_travel.fill(stroke);
            // A leg that hangs higher at full extension is pushed in less.
            if(!s.airborne)for(int j=0;j<next->spec.leg_count;++j)if(!outrigger(gear_leg(next->spec.id,j)))
                next->strut_travel[j]=std::max(0.,stroke+parked_travel(next->spec,j)-next->spec.reference_compression_m);
            for(int j=0;j<next->spec.leg_count;++j)rest_on(next->spec,j,next->strut_travel[j],f.wheels[j]);
            next->commands.assist=false;
            next->equipment.align(f,true);
            stand=std::move(next);
            bench_tick=0;
            world.reset();
        }
        if(!stand)throw std::invalid_argument("Open an aircraft on the stand first");
        auto& a=*stand;
        if(request.contains("axes"))a.input=parse_input(request.at("axes"),a);
        if(request.contains("buttons")){
            const auto& keys=request.at("buttons");
            if(!keys.is_array() || keys.size()>24)throw std::invalid_argument("Invalid preview controls");
            for(const auto& b:keys){
                const std::string k=b.at(0).get<std::string>();
                if(k=="gear" || k=="airbrake" || k=="flaps" || k=="trim" || k=="roll_trim" ||
                   k=="yaw_trim" || k=="nav_lights" || k=="landing_lights" || k=="taxi_lights" || k=="panel_lights" || k=="lamp_test" || k=="silence"){
                    a.command(k,scalar(b.at(1),-1.,1.));
                }else if(k=="canopy")a.canopy_target=scalar(b.at(1),0.,1.);
            }
        }
        // A fixed maintenance cradle supplies hydraulic pressure. Use the
        // actual surface dynamics, while the six rigid-body axes are held.
        set_physics_hz(default_physics_hz);
        const int steps=optional_index(request,"steps",1,48);
        for(int i=0;i<steps;++i){
            a.life=a.flight.time=(++bench_tick)*fixed_dt;
            if(a.input.center){a.mobile.recenter();a.input.center=false;}
            if(a.input.pose){
                auto observation=*a.input.pose;
                observation.time_s=a.life;
                a.mobile.observe(observation);
                a.input.pose.reset();
            }
            a.commands.stick=a.mobile.update(a.life,fixed_dt,a.input.touch);
            a.commands.stick.throttle=in_scene && a.initial.airborne?a.initial.starting_power:0.;
            if(in_scene)sample_approach_air(a,a.life);
            a.canopy+=std::clamp(a.canopy_target-a.canopy,-.224*fixed_dt,.224*fixed_dt);
            a.commands.landing_selection=a.landing_lights;
            a.commands.taxi_selection=a.taxi_lights;
            auto drive=a.systems.update(a.flight,a.commands,a.structure.effects());
            drive.mounts_kg=a.avionics.suspended();
            a.structure.aerodynamics(a.flight,a.systems.state(),a.elastic.state(),drive,bench_gradient,a.sweep);
            bench_forces(a,drive);
            a.align_stores(drive);
            a.elastic.step(a.flight,drive,a.structure.wing_integrity());
            a.leg_travel.fill(a.systems.state().controls.gear);
            if(!a.initial.airborne)for(int j=0;j<a.spec.leg_count;++j){
                const auto* leg=gear_leg(a.spec.id,j);
                if(!leg || !leg->support.active() || leg->support.clearance<=0.)continue;
                // The static stand does not impose the fuselage stroke
                // on a wingtip wheel hanging above the ground.
                const auto& wing=a.structure.wing_state(leg->pivot.x>0.);
                const double shift=wing.offset(a.spec.plan,leg->pivot).y;
                const double stroke=a.spec.static_compression(a.flight.mass_kg);
                a.strut_travel[j]=std::clamp(stroke-leg->support.clearance-shift,0.,leg->stroke);
                rest_on(a.spec,j,a.strut_travel[j],a.flight.wheels[j]);
            }
            a.condition_crew();
            a.structure.update(a.flight,a.systems.state(),a.elastic.state());
            a.advance_fans();
            a.advance_scanners();
            a.equipment.update(a.flight,a.systems.state(),a.structure,a.commands.gear_down);
        }
        json out={{"ok",true},{"tick",bench_tick},{"own",pose(a)},{"state",instruments(a)}};
        if(service_bay)out["state"]["hydraulics"]["serviceCart"]=true;
        if(!a.initial.airborne)out["own"]["parkedSupport"]=true;
        if(in_scene){
            out["state"]["wind"]={-bench_wind.z,bench_wind.x,bench_wind.y};
            out["state"]["wow"]=!a.initial.airborne;
        }
        if(a.escape.fitted && request.contains("config")){
            const auto fit=fit_for(a.spec);
            out["seat"]={{"label",fit.label},{"mass",fit.chair},{"boost",fit.sustain>0.?fit.burn_time:0.},
                         {"rail",fit.rail_speed},{"canopy",fit.canopy},{"lines",fit.lines},
                         {"drogues",fit.drogues},{"crew",fit.pack},{"hood",fit.hood}};
        }
        if(request.contains("config")){
            if(const auto* radar=installation(a.spec.id,"radar"))
                out["scanner"]={{"size",vector(radar->half*2.)},{"center",vector(radar->center)},
                                {"sweep",Avionics::sweep_deg},{"rate",Avionics::sweep_rad_s}};
        }
        return out;
    }

    TrialReference reference;
    // Buildings around the runway of the plan being edited.
    Scenery& planned_scene(int runway){
        if(!plan_scene || plan_runway!=runway){
            plan_scene=std::make_unique<Scenery>(model_root,runway,terrain.city());
            plan_runway=runway;
        }
        return *plan_scene;
    }

    bool rehearse(const Mission& m,const json& config,bool initial_only=false){
        // Timed test fixtures opt in. In-flight stores and legacy recordings
        // never pass through this path. Key only on aircraft/environment:
        // a new camera, slider, material sample or marker can reuse the run.
        if(m.test.kind<TestConditions::Kind::cannon || (!initial_only && !config.value("testRunIn",false)))return false;
        auto identity=config;
        for(const auto key:{"trialSpeed","testRange","testOffset","testVertical","testAlong","testRelative",
                "testDirection","testAzimuth","testElevation","testRoundCount","testRoundDensity","testWeapon","testGun","testRoundKind",
                "testContact","testGunAir","trialPreset","sandbox"})identity.erase(key);
        identity["physicsHz"]=m.physics_hz;
        const double duration=initial_only?1./m.physics_hz:m.test.path(airframe(m.aircraft)).duration;
        return reference.measure(identity.dump(),m,model_root,terrain,duration);
    }

    json process(const json& request,bool recording) {
        encoded=false;
        visible.slot=-1;
        sites.clear();
        if(!request.is_object())throw std::invalid_argument("Expected request object");
        auto op=request.at("op").get<std::string>();
        if(op=="stand"){reference.clear();return exercise(request);}
        if(op=="engine_bench")return engine_bench(request);
        if(op=="trial_path"){
            const auto m=parse_mission(request.at("config"),terrain.chart());
            const auto path=m.test.path(airframe(m.aircraft));
            // The aircraft was checked when its pose was solved. The editor
            // moves the body beside it without solving that pose again.
            if(m.test.kind>=TestConditions::Kind::cannon){
                const auto lead=departure(m,terrain);
                check_trial_bodies(m,lead.point,lead.heading,planned_scene(m.runway));
            }
            json result={{"ok",true},{"start",vector(path.start)},{"velocity",vector(path.velocity)},
                         {"duration",path.duration},{"model",int(path.model)}};
            if(path.model==Weapon::gun){
                result["gun"]=m.test.gun;
                result["roundKind"]=int(gun_type(m.test.gun).resolve(m.test.round_kind));
                result["massKg"]=gun_type(m.test.gun).projectile_kg;
            }
            if(m.test.rounds>1)for(Vec v:m.test.pattern())result["offsets"].push_back(vector(v));
            if(m.test.kind>=TestConditions::Kind::cannon && request.at("config").value("testRunIn",false)){
                const bool measured=rehearse(m,request.at("config"));
                result["rehearsed"]=measured;
                if(measured){
                    // The last sample is the operator's requested marker,
                    // even for a deliberate miss. Keep the nominal line for
                    // unambiguous editing in both orthographic projections.
                    auto& samples=result["samples"]=json::array();
                    const auto drift=reference.at(path.duration);
                    result["start"]=vector(path.start+drift);
                    result["marker"]=vector(path.start+path.velocity*path.duration);
                    for(size_t i=0;i<=TrialReference::segments;++i){
                        const double t=path.duration*(double(i)/TrialReference::segments);
                        samples.push_back(vector(path.start+path.velocity*t+drift-reference.at(t)));
                    }
                }
            }
            if(path.model==Weapon::gun && m.test.gun_air){
                const bool moved=result.value("rehearsed",false);
                if(!moved && !rehearse(m,request.at("config"),true))
                    throw std::invalid_argument("Cannot establish air-trial reference frame");
                const auto air=reference.gun_track(m,terrain,path,moved);
                if(moved)result["baseline"]=std::move(result["samples"]);
                else result["marker"]=vector(path.start+path.velocity*path.duration);
                auto& samples=result["samples"]=json::array();
                auto& loss=result["airLossJ"]=json::array();
                auto& wind=result["windWorkJ"]=json::array();
                for(size_t i=0;i<air.samples.size();++i){
                    samples.push_back(vector(air.samples[i]));
                    loss.push_back(rounded(air.loss[i],100.));
                    wind.push_back(rounded(air.wind[i],100.));
                }
                result["airDrag"]=true;
            }
            return result;
        }
        if(op=="store_exhibit")return store_exhibit(request);
        if(op=="store_curve"){
            const auto type=Weapon(integer(request.at("type"),2,int(Weapon::count)-1));
            const auto fit=motor_fit(type);
            if(receiver(type)==Receiver::none || !fit.fraction)
                throw std::invalid_argument("No powered flight exhibit for this store");
            // Sample only on opening the exhibit. This is a fresh bench
            // article without a target. No sortie clock or state is touched.
            Effector body{0,-1,-1,type,{},{0.,0.,-1.}};
            if(request.value("failed",false))body.fault=2;
            if(request.contains("height") && !request.at("height").is_number())
                throw std::invalid_argument("Expected a numeric exhibit height");
            const double height=request.contains("height")?scalar(request.at("height"),0.,15000.):0.;
            Mission background;
            background.weather=Weather::clear;
            const auto air=air_at(background,{25.,119.,height},0.,0.);
            constexpr int points=80;
            const double dt=fit.duration()/points;
            auto rows=json::array(),wall=json::array(),impulse=json::array();
            auto jets=json::array(),heating=json::array();
            const int probe=optional_index(request,"heatProbe",0,3);
            std::unique_ptr<Structure> receiver;
            std::vector<SkinCell> skin;
            Vec nozzle{};
            if(probe){
                receiver=std::make_unique<Structure>(airframe("F-20"));
                skin=receiver_skin(*receiver,{},0.);
                const auto target=receiver->part(Keel).center;
                const auto face=sweep_skin(skin,target+Vec{0.,8.,0.},target);
                if(face.part<0)throw std::runtime_error("No exposed trial surface");
                nozzle=face.surface+Vec{0.,probe==2?3.:.65,0.};
            }
            double jet_j=0.,absorbed=0.;
            for(int i=0;i<=points+5;++i){
                if(i)advance_motor(body,air,dt);
                auto jet=exhaust_jet(body,air);
                jets.push_back({rounded(jet.depth),rounded(jet.width),rounded(jet.particles),rounded(jet.mist)});
                if(probe){
                    receiver->cool_exhaust(0.,air.density,dt);
                    jet.axis={0.,probe==3?1.:-1.,0.};
                    const auto receipt=expose_jet(*receiver,skin,jet,nozzle,dt);
                    jet_j+=receipt.incident;absorbed+=receipt.skin;
                    double stored=0.,loss=0.,peak=0.,scorch=0.;
                    for(int k=0;k<part_count;++k){
                        const auto& patch=receiver->part(k).exhaust;
                        if(!patch.received_j)continue;
                        stored+=patch.stored_j;loss+=patch.lost_j;scorch+=patch.char_m2;
                        peak=std::max(peak,patch.rise(section_material(receiver->spec(),k).density));
                    }
                    heating.push_back({{"jetJ",rounded(jet_j)},{"skinJ",rounded(absorbed)},{"storedJ",rounded(stored)},
                        {"lostJ",rounded(loss)},{"riseK",rounded(peak)},{"charM2",rounded(scorch,1.e6)}});
                }
                wall.push_back(rounded(body.drive.temperature(type),100.));
                impulse.push_back(rounded(body.drive.impulse_ns,100.));
                rows.push_back({rounded(i*dt,1.e6),rounded(body.motor),rounded(body.reserve),
                    rounded(body.plume),rounded(body.mass_kg()),rounded(body.thrust_n,10.)});
            }
            return {{"ok",true},{"type",int(type)},{"duration",rounded(fit.duration())},
                    {"propellantKg",rounded(Avionics::weight_of(type)*fit.fraction)},{"samples",std::move(rows)},
                    {"wallC",std::move(wall)},{"impulseNs",std::move(impulse)},
                    {"jets",std::move(jets)},{"heating",std::move(heating)},
                    {"transition",rounded(fit.transition())},{"pressurePa",rounded(air.pressure_pa)},
                    {"ambientC",rounded(air.temperature_c)}};
        }
        if(op=="loadout"){
            auto m=parse_mission(request.at("config"),terrain.chart());
            const auto& spec=airframe(m.aircraft);
            Avionics v;
            v.set_loadout(m,spec);
            json options=json::array(),stations=json::array(),weights=json::array();
            json dry=json::array(),capacity=json::array(),center=json::array({0}),wing=json::array({0});
            for(int w=0;w<int(Weapon::count);++w){
                const auto type=Weapon(w);
                const auto* tank=external_tank(type);
                const double kg=Avionics::weight_of(type);
                const double full=tank?tank->capacity():0.;
                weights.push_back(kg+m.external_fuel*full);
                dry.push_back(kg);
                capacity.push_back(full);
                if(!tank)continue;
                if(Avionics::accepts(spec,spec.center_index(),type))center.push_back(w);
                if(spec.center_index()>spec.station_count() && Avionics::accepts(spec,spec.station_count(),type))
                    wing.push_back(w);
            }
            for(int i=0;i<spec.station_count();++i){
                stations.push_back(int(v.mounts[i].store));
                json allowed=json::array();
                for(int w=0;w<int(Weapon::count);++w)
                    if(Avionics::accepts(spec,i,Weapon(w)))allowed.push_back(w);
                options.push_back(std::move(allowed));
            }
            auto feeds=json::array();
            for(const auto& feed:v.feeds)if(feed.type)
                feeds.push_back({{"gun",feed.type},{"name",feed.label()},{"rounds",feed.rounds},
                                 {"belt",int(feed.belt)},{"roundKind",int(feed.round_kind())},
                                 {"standardKind",int(gun_type(feed.type).kind)},{"barrels",gun_type(feed.type).barrels},
                                 {"boreMm",gun_type(feed.type).bore_mm},{"rpm",gun_type(feed.type).rpm},
                                 {"massKg",gun_type(feed.type).projectile_kg},
                                 {"muzzle",vector(feed.muzzle)},{"halfSpacing",vector(feed.half_spacing)},{"support",feed.support}});
            return {{"ok",true},{"options",options},{"stations",stations},{"weights",weights},{"mass",v.weight()},
                    {"guns",std::move(feeds)},
                    {"dryWeights",dry},{"capacity",capacity},{"externalFuel",m.external_fuel},
                    {"centerOptions",center},{"centerTank",int(m.center_tank)},{"wingOptions",wing},
                    {"wingTanks",{int(m.wing_tanks[0]),int(m.wing_tanks[1])}},{"storesCd",v.drag(spec)}};
        }
        if(op=="departure"){
            const auto m=parse_mission(request.at("config"),terrain.chart());
            const bool trial=m.test.kind!=TestConditions::Kind::off;
            const bool placed=!trial && m.airborne && m.airborne->location.has_value();
            const bool roster=!m.participants.empty() && request.value("includeParticipants",false);
            if(roster || placed)planned_scene(m.runway);
            const auto first=departure(m,terrain,plan_scene.get());
            const auto& model=airframe(m.aircraft);
            const double speed=trial?m.test.speed:
                m.airborne?std::min(m.airborne->speed,model.reference_speed*1.48):
                std::min(m.scenario==Scenario::approach?115.:170.,model.reference_speed*1.058);
            json preview={{"ok",true},{"position",location(first.point)},{"heading",first.heading},{"speed",speed},
                    {"ground",first.ground},{"along",first.along},{"allowed",first.allowed()},
                    {"requestedMSL",first.requested_m},{"minimumMSL",first.required_m},
                    {"checkedDistance",first.distance_m},{"hazardDistance",first.first_hazard_m},
                    {"obstacle",first.obstructed}};
            if(trial)preview["water"]=first.ground<=0. || terrain.river(first.point.lat,first.point.lon);
            // The editor previews the same slot origins as the live world.
            // Do not instantiate or replace a world during editing.
            if((roster || placed) && first.allowed()){
                const auto poses=placed?mapped_starts(m,first,terrain,*plan_scene):
                                        participant_starts(m,first,terrain,*plan_scene);
                if(request.value("includeParticipants",false) && !poses.empty()){
                    auto& starts=preview["participantStarts"]=json::array();
                    for(const auto& site:poses)
                        starts.push_back({{"position",location(site.point)},{"heading",site.heading},
                            {"speed",site.speed},{"leader",site.leader}});
                }
            }
            return preview;
        }
        if(op=="info"){
            json aircraft=json::array();
            Registry registry;
            register_initial_aircraft(registry);
            for(const auto& entry:registry.all())
                aircraft.push_back({{"id",entry.id},{"player",entry.seat==Seat::player},{"modes",entry.modes}});
            json trial_stores=json::array();
            for(int id=0;id<int(Weapon::count);++id){
                const auto* item=payload(Weapon(id));
                if(!item)continue;
                const auto kind=item->kind==PayloadKind::rod?"rod":item->kind==PayloadKind::fragment?"fragment":"unknown";
                trial_stores.push_back({{"id",id},{"kind",kind},{"family",item->family},
                    {"massKg",item->assembly_kg},{"massVerified",item->assembly_kg>0.},
                    {"source",item->source},{"default",item->model==default_trial(item->kind)}});
            }
            auto guns=json::array();
            for(int id=0;id<gun_type_count();++id){
                const auto& gun=gun_type(id);
                guns.push_back({{"id",id},{"name",gun.label},{"boreMm",gun.bore_mm},
                    {"rpm",gun.rpm},{"massKg",gun.projectile_kg},{"speedMps",gun.speed_mps},{"roundKind",int(gun.kind)},{"barrels",gun.barrels}});
            }
            return {{"ok",true},{"version",protocol},{"hz",live_physics_hz},{"aircraft",std::move(aircraft)},
                    {"guns",std::move(guns)},
                    {"trialStores",std::move(trial_stores)}};
        }
        if(op=="start"){
            auto m=parse_mission(request.at("config"),terrain.chart());
            set_physics_hz(m.physics_hz);
            const bool measured=rehearse(m,request.at("config"));
            if(!measured)reference.clear();
            if(m.test.kind>=TestConditions::Kind::cannon && request.at("config").value("testRunIn",false) && !measured)
                throw std::invalid_argument("Trial rehearsal unavailable for this starting state");
            world=std::make_unique<World>(model_root,terrain,m);
            if(measured)reference.place(*world,m.test.path(world->at(0).spec).duration);
            encoders.reset();
            stand.reset();
            auto result=view(*world,0,!m.participants.empty() && request.value("director",false),0,visible);
            if(request.value("archive",false))result["members"]=inspect_components(world->at(0));
            return result;
        }
        if(!world) throw std::invalid_argument("Start a mission first");
        auto& w=*world;
        const int id=optional_index(request,"slot",0,int(w.slots.size())-1);
        auto& a=w.at(id);
        if(op=="inspection"){
            auto rows=inspect_components(a);
            return {{"ok",true},{"tick",w.tick},{"members",std::move(rows)}};
        }
        int since=optional_index(request,"since",w.tick,w.tick+1);
        auto advance=[&](unsigned count){
            // Reuse idle packet threads between snapshots. Non-recording
            // sessions remain a single-threaded reference path.
            w.advance(count,recording?workers():nullptr);
        };
        if(op=="frame" && w.observing()){
            // The camera can follow any slot without becoming a pilot.
            // Keep ordinary local frame and recording requests usable.
            advance(optional_index(request,"steps",1,7200));
        }else if(op=="frame" && id==0 && !a.modes && w.mission.test.kind!=TestConditions::Kind::off){
            // A laboratory subject has no pilot seat. Observe the solved
            // trajectory without applying live cockpit actions to an AI rig.
            advance(optional_index(request,"steps",1,7200));
        } else if(op=="frame" || op=="input") {
            if(a.control==Control::computer || !a.modes)
                throw std::invalid_argument("Not a player seat");
            const bool has_axes=request.contains("axes");
            const bool has_prev=has_axes && request.contains("prevAxes") && request.at("prevAxes").is_object();
            InputFrame curr_in=has_axes?parse_input(request.at("axes"),a):a.input;
            InputFrame prev_in=has_prev?parse_input(request.at("prevAxes"),a):curr_in;
            struct PendingBtn {int sub;double phase;std::string name;double value;};
            std::vector<PendingBtn> pending_btns;
            const int steps=op=="frame"?optional_index(request,"steps",1,7200):1;
            // A recording requests one snapshot per tick. Carry the
            // original ramp endpoints and integer cursor across packets
            // to avoid repeatedly interpolating already-rounded samples.
            int cursor=0,span=std::max(1,steps);
            const bool sample=request.contains("axisTicks");
            if(sample){
                const auto& range=request.at("axisTicks");
                if(!has_prev || op!="frame" || !steps || !range.is_array() || range.size()!=2)
                    throw std::invalid_argument("Expected an axis ramp and [elapsed,total] ticks");
                span=integer(range[1],1,7200);
                if(steps>span)throw std::invalid_argument("Frame extends beyond axis ramp");
                cursor=integer(range[0],0,span-steps);
            }
            if(request.contains("buttons")){
                const auto& buttons=request.at("buttons");
                if(!buttons.is_array() || buttons.size()>32)throw std::invalid_argument("Invalid command list");
                for(const auto& payload:buttons){
                    if(!payload.is_array() || (payload.size()!=2 && payload.size()!=3) || !payload[0].is_string())
                        throw std::invalid_argument("Expected [name,value] or [name,value,subtick]");
                    const double frac=payload.size()==3?scalar(payload[2],0.,1.):0.;
                    const int count=std::max(steps,1);
                    const double stamp=frac*count;
                    // Undo only floating-point noise at integral tick
                    // boundaries. In particular, 1 is after the last step.
                    const double nearest=std::round(stamp);
                    const double at=std::abs(stamp-nearest)<1.e-10?nearest:stamp;
                    const int sub=std::clamp(int(std::floor(at)),0,count-1);
                    pending_btns.push_back({sub,at-sub,payload[0].get<std::string>(),scalar(payload[1],-180.,180.)});
                    w.validate_button(id,pending_btns.back().name,pending_btns.back().value);
                }
            }
            if(op=="input"){
                if(has_axes)w.issue(id,curr_in);
                for(const auto& b:pending_btns)w.schedule(id,b.name,b.value,b.phase);
                return {{"ok",true},{"tick",w.tick}};
            }
            if((steps<=1 && !sample) || (!has_prev && pending_btns.empty())){
                if(has_axes)w.issue(id,curr_in);
                for(const auto& b:pending_btns)w.schedule(id,b.name,b.value,b.phase);
                advance(steps);
            } else {
                // Split only the ticks that contain a stamped transition.
                // A held axis need not be resent. A command can move
                // the lever itself, for instance on an engine start.
                const bool changing=has_prev && request.at("axes")!=request.at("prevAxes");
                for(int sub=0;sub<steps;++sub){
                    if(has_axes && (!sub || changing || curr_in.pose)){
                        const double u=double(cursor+sub+1)/span;
                        InputFrame step_in=curr_in;
                        if(cursor+sub>0)step_in.center=false;
                        if(has_prev){
                            if(prev_in.touch.roll && curr_in.touch.roll)
                                step_in.touch.roll=std::lerp(*prev_in.touch.roll,*curr_in.touch.roll,u);
                            if(prev_in.touch.pitch && curr_in.touch.pitch)
                                step_in.touch.pitch=std::lerp(*prev_in.touch.pitch,*curr_in.touch.pitch,u);
                            step_in.touch.yaw=std::lerp(prev_in.touch.yaw,curr_in.touch.yaw,u);
                            step_in.touch.throttle=std::lerp(prev_in.touch.throttle,curr_in.touch.throttle,u);
                            step_in.brakes=std::lerp(prev_in.brakes,curr_in.brakes,u);
                            step_in.brake_left=std::lerp(prev_in.brake_left,curr_in.brake_left,u);
                            step_in.brake_right=std::lerp(prev_in.brake_right,curr_in.brake_right,u);
                            if(prev_in.differential_levers && curr_in.differential_levers)
                                step_in.lever_split=std::lerp(prev_in.lever_split,curr_in.lever_split,u);
                        }
                        w.issue(id,step_in);
                    }
                    for(const auto& b:pending_btns)if(b.sub==sub)w.schedule(id,b.name,b.value,b.phase);
                    advance(1);
                }
            }
        } else if(op=="advance") {
            advance(optional_index(request,"steps",1,7200));
            return {{"ok",true},{"tick",w.tick}};
        } else if(op=="fault"){
            w.fault(id,integer(request.at("part"),0,part_count-1),scalar(request.at("severity"),0,2),
                    request.value("fire",false));
        } else if(op=="assign"){
            w.assign(id,Intent(integer(request.at("intent"),0,int(Intent::land))),request.value("duration",20.));
        } else if(op=="control"){
            w.set_control(id,Control(integer(request.at("mode"),0,2)));
        } else if(op!="observe")throw std::invalid_argument("Unsupported operation");
        const bool pack=op=="frame" && request.value("packedDebris",false);
        if(recording && op=="frame" && request.value("archive",false)){
            encode_frame(w,id,request.value("director",false),since,pack);
            return nullptr;
        }
        auto snapshot=view(w,id,request.value("director",false),since,visible,op=="observe",pack?&sites:nullptr);
        if(op=="frame" && request.value("archive",false))snapshot["members"]=inspect_components(a);
        return snapshot;
    }
};
} // namespace
} // namespace aircombat

extern "C" AC_API void* ac_open(const char* data_root) {return ac_open_with(data_root,nullptr);}
extern "C" AC_API void* ac_open_with(const char* data_root,const char* terrain_file) {
    if(!data_root)return nullptr;
#ifdef _WIN32
    _putenv_s("JSBSIM_DEBUG","0");
#else
    setenv("JSBSIM_DEBUG","0",0);
#endif
    try {return new aircombat::Session(data_root,terrain_file?terrain_file:"");}
    catch(...){return nullptr;}
}
extern "C" AC_API void ac_close(void* session){delete static_cast<aircombat::Session*>(session);}
extern "C" AC_API int ac_skin_field(void* opaque,int slot,float* dst,int floats){
    const auto* session=static_cast<const aircombat::Session*>(opaque);
    if(!session || slot<0)return 0;
    const aircombat::AircraftSlot* object=nullptr;
    if(session->stand && slot==0)object=session->stand.get();
    if(session->world && slot<int(session->world->slots.size()))object=session->world->slots[slot].get();
    if(!object)return 0;
    constexpr int n=aircombat::Structure::surface_width*aircombat::Structure::surface_height*4;
    if(dst && floats>=n)object->structure.field(dst,object->flight);
    return n;
}
extern "C" AC_API int ac_recorded_slots(void* opaque,int* dst,int capacity){
    auto* s=static_cast<aircombat::Session*>(opaque);
    if(!s || !s->encoded)return 0;
    const int count=int(s->record_slots.size());
    if(!dst)return count;
    if(capacity<count)return 0;
    std::copy(s->record_slots.begin(),s->record_slots.end(),dst);
    return count;
}
extern "C" AC_API int ac_burn_sites(void* opaque,double* dst,int capacity){
    const auto* session=static_cast<const aircombat::Session*>(opaque);
    if(!session)return 0;
    const int n=int(session->sites.size());
    if(!dst)return n;
    if(capacity<n)return 0;
    std::copy(session->sites.begin(),session->sites.end(),dst);
    return n;
}
extern "C" AC_API int ac_fragments(void* opaque,int slot,float* dst,int capacity){
    auto* session=static_cast<aircombat::Session*>(opaque);
    if(!session || !session->world || slot<0 || slot>=int(session->world->slots.size()))return 0;
    const auto& w=*session->world;
    try {
        auto& view=session->visible;
        if(view.slot!=slot || view.tick!=w.tick)view.collect(w,slot);
        return view.copy(w,dst,capacity);
    }catch(...){session->visible.slot=-1;return 0;}
}
static const char* dispatch_frame(void* opaque,const char* input,const char** members){
    if(members)*members=nullptr;
    auto* session=static_cast<aircombat::Session*>(opaque);
    if(!session || !input)return "{\"ok\":false,\"error\":\"Invalid simulator handle\"}";
    session->encoded=false;
    try {
        if(std::strlen(input)>65536)throw std::invalid_argument("Oversized request");
        auto parsed=nlohmann::json::parse(input);
        auto reply=session->process(parsed,members!=nullptr);
        if(members && session->encoded){
            *members=session->record_members.c_str();
            return session->result.c_str();
        }
        if(members && reply.contains("members")){
            // Rendering needs the current pose, not every archive-only
            // stress / wear entry. Never send these through the scene
            // tree's JSON decoder just to serialize them again.
            session->record_members=reply.at("members").dump();
            reply.erase("members");
            *members=session->record_members.c_str();
        }
        session->result=reply.dump();
    } catch(const std::exception& e) {
        session->result=nlohmann::json{{"ok",false},{"error",e.what()}}.dump();
    } catch(...) {
        session->result="{\"ok\":false,\"error\":\"Flight model rejected input\"}";
    }
    return session->result.c_str();
}

extern "C" AC_API const char* ac_request(void* opaque,const char* input){
    aircombat::prefer_fast_core();
    return dispatch_frame(opaque,input,nullptr);
}
extern "C" AC_API const char* ac_recorded_frame(void* opaque,const char* input,const char** members){
    aircombat::prefer_fast_core();
    return dispatch_frame(opaque,input,members);
}
