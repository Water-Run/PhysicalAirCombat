// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/interface.h>
#include <aircombat/flight.hpp>
#include <json.hpp>
#include <algorithm>
#include <cmath>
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

Mission parse_mission(const json& j) {
    if(!j.is_object()) throw std::invalid_argument("Expected mission settings");
    Mission m;
    m.scenario=Scenario(optional_index(j,"scenario",0,8));
    m.weather=Weather(optional_index(j,"weather",1,3));
    m.runway=optional_index(j,"runway",0,int(runways().size())-1);
    m.loadout=optional_index(j,"loadout",0,3);
    m.players=optional_index(j,"players",1,8);
    m.seed=optional_index(j,"seed",20,10000000);
    m.aircraft=j.value("aircraft",m.aircraft);
    m.opponent=j.value("opponent",m.opponent);
    m.wingman=j.value("wingman",m.wingman);
    m.hour=j.value("hour",16.5);
    m.fuel=j.value("fuel",.75);
    m.assist=j.value("assist",true);
    if(m.players==0 || m.hour>=24 || m.hour<0 || m.fuel<0 || m.fuel>1)
        throw std::invalid_argument("Invalid scenario options");
    return m;
}
InputFrame parse_input(const json& frame,const AircraftSlot& a) {
    if(!frame.is_object())throw std::invalid_argument("Expected axis snapshot");
    InputFrame result;
    auto& t=result.touch;
    t.throttle=frame.contains("throttle")?scalar(frame["throttle"],0,1):a.input.touch.throttle;
    if(frame.contains("yaw"))t.yaw=scalar(frame["yaw"],-1,1);
    if(frame.contains("roll") && !frame["roll"].is_null())t.roll=scalar(frame["roll"],-1,1);
    if(frame.contains("pitch") && !frame["pitch"].is_null())t.pitch=scalar(frame["pitch"],-1,1);
    if(frame.contains("brake"))result.brakes=scalar(frame["brake"],0,1);
    result.center=frame.value("center",false);
    result.trigger=frame.value("trigger",false);
    if(frame.contains("pose") && !frame["pose"].is_null()){
        const auto& p=frame.at("pose");
        if(!p.is_array() || p.size()!=2) throw std::invalid_argument("Expected [bank,elevation] radians");
        result.pose=MotionSample{0.,scalar(p[0],-3.15,3.15),scalar(p[1],-3.15,3.15)};
    }
    return result;
}

json pose(const AircraftSlot& a) {
    auto& f=a.flight;
    auto& s=a.systems.state();
    auto& ctrl=s.controls;
    auto& flex=a.elastic.state();
    auto& v=a.avionics;
    json mounts=json::array(), damage=json::array(), engines=json::array();
    for(const auto& m:v.mounts)mounts.push_back({int(m.store),int(m.state),rounded(m.phase)});
    for (int i=0;i<a.spec.engine_count;++i){
        engines.push_back({rounded(f.engines[i].n1/100.),rounded(f.engines[i].nozzle),
                           rounded(f.engines[i].afterburner?s.engines[i].augmentation:0.),
                           rounded(f.engines[i].n2/100.),int(s.engines[i].stage),
                           rounded(f.engines[i].fuel_kg_h,10.),rounded(a.structure.effects().engine_health[i]),
                           rounded(f.engines[i].thrust_n,10.)});
    }
    for (int i=0;i<part_count;++i) {
        const auto& p=a.structure.part(i);
        if(!p.active || (p.integrity()>.9999 && !p.bent && p.fire==0))continue;
        json section{{"id",i},{"health",rounded(p.integrity())},{"detached",p.detached},{"fire",rounded(p.fire)}};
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
    return {
        {"slot",a.id},{"id",a.model()},{"team",a.team},{"end",int(a.end)},
        {"position",location(a.geo())},{"velocity",vector(a.velocity())},
        {"angles",{rounded(f.roll_deg),rounded(f.pitch_deg),rounded(f.heading_deg)}},
        {"gear",rounded(ctrl.gear)},{"wheel",{rounded(a.rotation[0]),rounded(a.rotation[1]),rounded(a.rotation[2])}},
        {"compression",{rounded(f.wheels[0].compression_m),rounded(f.wheels[1].compression_m),rounded(f.wheels[2].compression_m)}},
        {"surfaces",{rounded(ctrl.steer),rounded(ctrl.roll),rounded(ctrl.pitch),rounded(ctrl.yaw),
              rounded(ctrl.flaps),rounded(ctrl.speed_brake)}},
        {"canopy",rounded(a.canopy)},{"sweep",rounded(a.sweep)},{"lamps",s.powered&&a.alive()},
        {"motors",std::move(engines)},{"mounts",std::move(mounts)},{"damage",std::move(damage)},
        {"flex",{mode(flex.wing[0]),mode(flex.wing[1])}},{"tailFlex",rounded(flex.tail_m)}
    };
}
json instruments(const AircraftSlot& a) {
    const auto& s=a.systems.state();
    const auto& f=a.flight;
    const auto& c=a.commands;
    const auto& v=a.avionics;
    const auto& task=a.task;
    const auto& crew=a.structure.pilot();
    json engines=json::array(),contacts=json::array();
    for(int i=0;i<a.spec.engine_count;++i){
        const auto& e=f.engines[i];
        engines.push_back({
            {"n1",rounded(e.n1)},{"n2",rounded(e.n2)},{"egt",rounded(e.egt_c,10.)},
            {"oil",rounded(e.oil_psi,10.)},{"flow",rounded(e.fuel_kg_h,10.)},{"thrust",rounded(e.thrust_n,10.)},
            {"stage",int(a.alive()?s.engines[i].stage:EngineStage::failed)},{"inhibit",int(s.engines[i].blocked)},
            {"health",rounded(a.structure.effects().engine_health[i])},{"fire",rounded(a.structure.part(engine_part(i)).fire)},
            {"run",c.run[i]}});
    }
    for(const auto& t:v.contacts) {
        const auto d=relative(a.geo(),t.position);
        contacts.push_back({
            {"id",t.id},{"bearing",rounded(d.bearing_deg(),100.)},
            {"elevation",rounded(std::atan2(d.up,d.horizontal())/radians,100.)},
            {"distance",rounded(d.distance(),10.)},{"friendly",t.friendly},
            {"shared",t.shared},{"visual",t.visual},{"age",rounded(t.age,10.)},
            {"selected",v.selected==t.id},{"locked",v.locked && v.selected==t.id}});
    }
    const auto waypoint=relative(a.geo(),task.waypoint);
    return {
        {"id",a.model()},{"time",rounded(a.life)},{"powered",a.alive() && s.powered},{"generator",s.generator},
        {"volts",rounded(s.bus_volts,10.)},{"pressure",{rounded(s.hydraulic[0]),rounded(s.hydraulic[1])}},
        {"roll",rounded(f.roll_deg)},{"pitch",rounded(f.pitch_deg)},{"heading",rounded(f.heading_deg)},
        {"qbar",rounded(f.qbar_pa,10.)},{"cas",rounded(f.cas_mps)},{"tas",rounded(f.tas_mps)},{"altitude",rounded(f.altitude_m)},
        {"agl",rounded(f.agl_m)},{"mach",rounded(f.mach)},{"alpha",rounded(f.alpha_deg)},
        {"beta",rounded(f.beta_deg)},{"climb",rounded(f.climb_mps)},{"nz",rounded(f.nz)},
        {"fuel",rounded(f.fuel_kg,100.)},{"mass",rounded(f.mass_kg,100.)},{"brake",rounded(s.controls.brake)},
        {"parking",c.parking},{"wow",f.wow},{"throttle",rounded(c.stick.throttle)},
        {"trim",rounded(s.trim)},{"stalls",s.stall},{"overload",s.over_g},{"lowFuel",s.low_fuel},
        {"mode",int(v.mode)},{"bearing",rounded(waypoint.bearing_deg())},{"range",rounded(waypoint.distance(),10.)},
        {"radar",v.radar},{"scanAngle",rounded(v.scan,10.)},{"tracks",std::move(contacts)},{"engines",std::move(engines)},
        {"battery",c.battery},{"gearDown",c.gear_down},{"gearLock",int(s.gear_lock)},{"flaps",c.flaps},
        {"airbrake",c.speed_brake},{"assist",c.assist},{"level",task.autopilot},{"armed",v.armed},
        {"weapon",int(v.selected_weapon())},{"rack",v.rack},{"rounds",v.gun_rounds},{"flares",v.flares},{"chaff",v.chaff},
        {"seeker",int(v.seeker)},{"signal",rounded(v.heat_signal)},{"quality",rounded(v.quality)},{"locked",v.locked},
        {"cue",{rounded(v.seeker_azimuth,100.),rounded(v.seeker_elevation,100.)}},
        {"waypoint",location(task.waypoint)},{"wp",task.waypoint_index},{"score",task.score},{"hits",task.hits},
        {"contactEnergy",rounded(a.contact_energy)},{"sink",rounded(a.previous_sink)},{"blackout",rounded(crew.blackout)},{"redout",rounded(crew.redout)},
        {"gLock",crew.incapacitated},{"broken",a.structure.broken_links()},{"behavior",task.behavior},
        {"control",int(a.control)},{"axes",{rounded(c.stick.roll),rounded(c.stick.pitch),rounded(c.stick.yaw)}}
    };
}

json event_json(const FlightEvent& e){
    return {{"tick",e.tick},{"key",e.name},{"actor",e.actor},{"target",e.target},{"part",e.part},
            {"value",rounded(e.value)},{"weapon",int(e.weapon)},{"position",location(e.point)}};
}

json view(World& w,int id,bool director,int since) {
    const auto& a=w.at(id);
    json frame{{"ok",true},{"tick",w.tick},{"slot",a.id},{"own",pose(a)},{"state",instruments(a)},
               {"objective",w.objective},{"practice",location(w.practice)},{"hit",w.practice_hit}};
    auto& peers=frame["peers"]=json::array();
    auto& debris=frame["debris"]=json::array();
    auto& objects=frame["objects"]=json::array();
    auto& decoys=frame["decoys"]=json::array();
    auto& events=frame["events"]=json::array();
    const auto can_see=[&](Geo target) {
        if(director)return true;
        const double d=relative(a.geo(),target).distance();
        return d<12000.*visibility(w.mission,a.geo(),target) && !w.terrain_masked(a.geo(),target);
    };
    for(const auto& other:w.slots){
        if(other->id==a.id || !can_see(other->geo()))continue;
        json entry=pose(*other);
        if(director)entry["state"]=instruments(*other);
        peers.push_back(std::move(entry));
    }
    for(const auto& part:w.debris)if(can_see(part.pos)){
        debris.push_back({{"serial",part.serial},{"pivot",vector(part.source_center)},{"mass",rounded(part.mass,10.)},{"half",vector(part.half)},{"owner",part.owner},{"part",part.part},{"position",location(part.pos)},
                          {"angles",vector(part.attitude)},{"velocity",vector(part.vel)},{"age",rounded(part.age)}});
    }
    for(const auto& o:w.objects)if(can_see(o.pos))
        objects.push_back({{"id",o.serial},{"owner",o.owner},{"type",int(o.type)},{"position",location(o.pos)},
                          {"velocity",vector(o.vel)},{"age",rounded(o.age)}});
    for(const auto& d:w.decoys)if(can_see(d.pos))
        decoys.push_back({{"hot",d.hot},{"position",location(d.pos)},{"age",rounded(d.age)}});
    for(const auto& e:w.history)if(e.tick>=since &&
        (director || e.actor==a.id || e.target==a.id || (e.name=="impact" && can_see(e.point))))
        events.push_back(event_json(e));
    return frame;
}

struct Session {
    std::string model_root;
    Terrain terrain;
    std::unique_ptr<World> world;
    std::string result;
    explicit Session(const std::string& root):model_root(root+"/fdm"),terrain(root+"/terrain/strait.acd"){}

    json process(const json& request) {
        if(!request.is_object())throw std::invalid_argument("Expected request object");
        auto op=request.at("op").get<std::string>();
        if(op=="info"){
            json aircraft=json::array();
            Registry registry;
            register_initial_aircraft(registry);
            for(const auto& entry:registry.all())
                aircraft.push_back({{"id",entry.id},{"player",entry.seat==Seat::player},{"modes",entry.modes}});
            return {{"ok",true},{"version",protocol},{"hz",120},{"aircraft",std::move(aircraft)}};
        }
        if(op=="start"){
            auto m=parse_mission(request.at("config"));
            world=std::make_unique<World>(model_root,terrain,m);
            return view(*world,0,false,0);
        }
        if(!world) throw std::invalid_argument("Start a mission first");
        auto& w=*world;
        const int id=optional_index(request,"slot",0,int(w.slots.size())-1);
        auto& a=w.at(id);
        int since=optional_index(request,"since",w.tick,w.tick+1);
        if(op=="frame" || op=="input") {
            if(a.control==Control::computer || !a.modes)
                throw std::invalid_argument("Not a player seat");
            if(request.contains("axes"))w.issue(id,parse_input(request.at("axes"),a));
            if(request.contains("buttons")){
                const auto& buttons=request.at("buttons");
                if(!buttons.is_array() || buttons.size()>32)throw std::invalid_argument("Invalid command list");
                for(const auto& payload:buttons){
                    if(!payload.is_array() || payload.size()!=2 || !payload[0].is_string())
                        throw std::invalid_argument("Expected [name,value]");
                    w.command(id,payload[0].get<std::string>(),scalar(payload[1],-180.,180.));
                }
            }
            if(op=="input")return {{"ok",true},{"tick",w.tick}};
            w.advance(optional_index(request,"steps",1,7200));
        } else if(op=="advance") {
            w.advance(optional_index(request,"steps",1,7200));
            return {{"ok",true},{"tick",w.tick}};
        } else if(op=="fault"){
            w.fault(id,integer(request.at("part"),0,part_count-1),scalar(request.at("severity"),0,2),
                    request.value("fire",false));
        } else if(op=="assign"){
            w.assign(id,Intent(integer(request.at("intent"),0,int(Intent::land))),request.value("duration",20.));
        } else if(op=="control"){
            w.set_control(id,Control(integer(request.at("mode"),0,2)));
        } else if(op!="observe")throw std::invalid_argument("Unsupported operation");
        return view(w,id,request.value("director",false),since);
    }
};
} // namespace
} // namespace aircombat

extern "C" AC_API void* ac_open(const char* data_root) {
    if(!data_root)return nullptr;
#ifdef _WIN32
    _putenv_s("JSBSIM_DEBUG","0");
#else
    setenv("JSBSIM_DEBUG","0",0);
#endif
    try {return new aircombat::Session(data_root);}
    catch(...){return nullptr;}
}
extern "C" AC_API void ac_close(void* session){delete static_cast<aircombat::Session*>(session);}
extern "C" AC_API const char* ac_request(void* opaque,const char* input){
    auto* session=static_cast<aircombat::Session*>(opaque);
    if(!session || !input)return "{\"ok\":false,\"error\":\"Invalid simulator handle\"}";
    try {
        if(std::strlen(input)>65536)throw std::invalid_argument("Oversized request");
        auto parsed=nlohmann::json::parse(input);
        session->result=session->process(parsed).dump();
    } catch(const std::exception& e) {
        session->result=nlohmann::json{{"ok",false},{"error",e.what()}}.dump();
    } catch(...) {
        session->result="{\"ok\":false,\"error\":\"Flight model rejected input\"}";
    }
    return session->result.c_str();
}
