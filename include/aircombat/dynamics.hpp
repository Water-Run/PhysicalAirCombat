// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <aircombat/math.hpp>
#include <array>
#include <cstdint>
#include <memory>
#include <optional>
#include <span>
#include <string>
#include <string_view>
#include <vector>

namespace aircombat {

// Menu stand / legacy solver fixtures use the historical 120 Hz clock.
// New interactive sessions use one fixed rate, old tapes retain their own.
inline constexpr int default_physics_hz = 120;
inline constexpr int live_physics_hz = 540;
inline constexpr int min_physics_hz = 30;
inline constexpr int max_physics_hz = 720;
// A world advances on its owner thread. The job pool forwards both
// values on dispatch: an input edge or contact may subdivide a tick.
extern thread_local int physics_hz;
extern thread_local double fixed_dt;
void set_physics_hz(int hz);
inline constexpr int max_engines = 10;
inline constexpr int max_legs=7, max_tyres_per_leg=6;
inline constexpr int standard_stations=6;
inline constexpr int max_stations=11; // eight legacy rails, two wing tanks and centreline

// The visible fan and the acoustic source must agree on one shaft speed.
// N1 and N2 are fractions of reference RPM. A nacelle envelope is not
// the fan disc. The calibrated series use their own reference geometry
// (EASA E.003/E.004, see docs/physical-audio.md).
// Single-spool reference speeds, distinct from the two internal control
// coordinates used by JSBSim's generic turbine. Zero keeps the legacy fit.
inline constexpr double single_spool_rpm(std::string_view id){
    if(id=="M53P2")return 10600.;
    if(id=="Avon301R")return 8000.;
    return 0.;
}
struct JetRotor {
    double low_hz,high_hz,fan_m;
    int blades;
};
inline JetRotor jet_rotor(std::string_view id,double sound_mps,double diameter_m) {
    constexpr double core=14460./60.;
    if(id.starts_with("CFM56-7B"))return {5175./60.,core,61.*.0254,24};
    if(id.starts_with("CFM56-5B"))return {5000./60.,core,68.3*.0254,36};
    if(id.starts_with("CFM56-5C"))return {4785./60.,core,72.3*.0254,36};
    const auto diameter=std::clamp(diameter_m,.39,3.8);
    if(const double shaft=single_spool_rpm(id)/60.;shaft>0.)
        return {shaft,shaft,diameter,0};
    const auto low=.92*sound_mps/(std::numbers::pi*diameter);
    return {low,low*1.61,diameter,0};
}
enum class PropulsionType { jet,piston,turboprop };
enum class Role { fighter,attack,liner,transport,recon,bomber };
struct EngineFit {
    std::string_view id;
    PropulsionType type=PropulsionType::jet;
    Vec point;    // right, up, aft
    bool augmented=false;
    double rated_kw=0, rpm=0, diameter=0;
    int blades=0;
    double ratio=1.;
    int sense=1;
    // Buried engine casing in metres (front, rear, radius). The nozzle
    // station alone cannot locate the staggered cores of a tandem pair.
    std::array<double,3> casing{};
    bool paired=false; // two contra-rotating propeller rows on one gearbox
    struct Core {
        double dry_kg{},air_kg_s{},pressure_ratio{};
    } core{};
};

// Material coordinates are shared with the asset compiler. Each rib goes
// from the leading edge to the trailing edge, with positive z pointing aft.
struct Rib {
    double span, leading, trailing, height, depth;
    double chord() const {return trailing-leading;}
    Vec point(int side,double u,double v=0.) const {
        return {(side?1.:-1.)*span,height+v*depth*.5,leading+u*chord()};
    }
};

struct Planform {
    int count=0, division=0;
    double hinge=.72, flap_angle=35., mean_chord=2., induced=.1;
    std::array<Rib,10> ribs{};
    struct Point {double alpha,cl;};
    int samples=0;
    std::array<Point,32> polar{};
    double moment_per_bend_n=0.; // fitted root N m per metre of wing-tip travel
    // Equivalent gauge, unsupported width (m), fraction carried by frames.
    struct Support { double gauge=0.,width=0.,framed=1.; };
    Support hull_support{},wing_support{};
    double flap_start_m=0.; // fixed trailing edge between the fuselage and the flap
    double slat_start_m=0.; // fixed inboard leading edge
    double aileron_end_m=0.; // optional fixed tip
    // Where the structural seam of the wing lies under the flaps. Zero
    // for flaps that end at the seam, with the ailerons outboard of it.
    double aileron_start_m=0.,flap_end_m=0.;
    double seam()const{return ribs[division].span;}
    double aileron_from()const{return aileron_start_m>0.?aileron_start_m:seam();}
    // Share of the span between two stations that carries the roll surface.
    double aileron_share(double a,double b) const {
        if(spoiler.count){
            double moving=0.;
            for(int k=0;k<spoiler.count;++k){
                const auto& panel=spoiler.range[k];
                moving+=std::max(0.,std::min(panel.to,b)-std::max(panel.from,a));
            }
            return saturate(moving/(b-a));
        }
        return saturate(((aileron_end_m>0.?std::min(b,aileron_end_m):b)-std::max(a,aileron_from()))/(b-a));
    }
    bool movable_tip(double span) const {
        return !spoiler.count && span>=aileron_from() && (aileron_end_m<=0. || span<aileron_end_m);
    }
    double flap_gap_inner_m=0.,flap_gap_outer_m=0.; // fixed aft wheel fairing
    struct RollSpoiler {
        struct Limits {double from,to;};
        double front{},rear{},stop{};
        int count{};
        std::array<Limits,8> range{};
    } spoiler{};
    // Span station, chordwise position, half width and adjacent blend
    // of a wheel bay carried on the outer spar. Distances in metres.
    struct Bay {double span=0.,aft=0.,half=0.,blend=0.;} reinforced{};
    // Two aerodynamically coupled elements. The track travels are
    // fractions of local chord per sine of the measured flap stroke.
    struct Slot {double split{},vane_ratio{},vane_track{},main_track{};} slot{};
    bool flap_at(double span)const{
        return span>=flap_start_m && span<(flap_end_m>0.?flap_end_m:seam()) &&
               (span<flap_gap_inner_m || span>=flap_gap_outer_m);
    }
    bool wheel_fairing(double span)const{
        return flap_gap_inner_m>0. && span>=flap_gap_inner_m && span<flap_gap_outer_m;
    }
    Rib at(double x) const;
    double lift(double alpha) const;
};

struct Airframe {
    constexpr bool elevons() const {return id=="Mirage-2000-5";}
    // Push limit as a share of the pull limit, a fit. A fighter reaches the
    // 3 g of its class, an airliner about 1 g.
    constexpr double push_limit() const {return limit_g*.44<3.?limit_g*.44:3.;}
    constexpr int station_count() const {return id=="F-15C" || id=="F-CK-1A"?8:standard_stations;}
    constexpr int center_index() const {return station_count()+(id=="F-15C"?2:0);}
    constexpr bool has_center() const {return stations[center_index()].y<0.;}
    constexpr int carrier_count() const {return center_index()+int(has_center());}
    constexpr bool body_station(int slot) const {
        return (id=="Lightning-F6" && (slot==0 || slot==1)) ||
            (elevons() && slot>=2 && slot<6) || (id=="Su-15TM" && (slot==4 || slot==5)) ||
            (id=="F-15C" && slot>=4 && slot<8) || (id=="F-CK-1A" && (slot==6 || slot==7))
            || (slot==center_index() && has_center());
    }
    std::string_view id;
    int engine_count;
    double length_m, span_m, area_m2, fuel_capacity_kg;
    double critical_aoa_deg, limit_g;
    // Coordinates of tyre contact at full strut extension. X aft, Y right.
    double gear_height_m, nose_x_m, main_x_m, main_y_m;
    double dry_mass;
    std::array<double,3> inertia;
    std::array<Vec,max_stations> stations{};
    std::array<EngineFit,max_engines> units{};
    Role role=Role::fighter;
    Vec eye{};
    double reference_speed=210, roll_power=.081,sweep_range=0;
    bool twin_fin=false,canard=false,player=false;
    Planform plan{};
    double service_hours=0.; // uncalibrated models have no assigned life
    double reference_compression_m=.112;
    double box_height_m=0.;
    int leg_count=3;
    int crew_stations=0; // additional occupied seats in model coordinates
    std::array<Vec,5> crew_eyes{};
    bool tailplane_fins=false,fixed_landing_lights=false;
    double pressure_volume_m3=0.;
    // Certified masses that size the wing. Zero keeps the older reference.
    double design_mass_kg=0.,zero_fuel_kg=0.;
    // Empty mass centre, metres aft of and above the model origin.
    double mass_x_m=0.,mass_y_m=0.;
    // Published travel of the struts from full extension to full compression,
    // for a type without its own leg table. Zero leaves it to strut_stroke().
    double nose_stroke_m=0.,main_stroke_m=0.;
    double cabin_pa=0.; // relief pressure over the ambient, zero for a cockpit alone
    // Half the width of the body alone. The first rib of a swing wing stands
    // at the edge of its glove, far outside. Zero leaves it to that rib.
    double body_radius_m=0.;
    double nose_m=0.; // station of the nose, zero leaves it to the overall length
    double body_radius()const{return body_radius_m>0.?body_radius_m:plan.ribs[0].span;}
    // Part of the weight on the nose leg when standing on three supports.
    double nose_load(double centre_m)const{return (main_x_m-centre_m)/(main_x_m-nose_x_m);}
    // Travel of tyre and strut of a main leg at rest under this mass.
    double static_compression(double mass_kg)const;
    bool shafts() const {return units[0].type!=PropulsionType::jet;}
    // An engine carried by the wing outside the body cut.
    bool wing_pod(int i) const {
        return role!=Role::fighter && std::abs(units[i].point.x)>plan.ribs[0].span+.02*span_m;
    }
    // Installed mass of one engine without its own weighed case. A share of
    // empty mass, not a manufacturer figure.
    double engine_mass() const {return .176*dry_mass/engine_count;}
    // Single installations and the unpaired centre engine of a trijet
    // may draw from either manifold. Paired engines, including tandem
    // Avon installations, retain their independent supply sides.
    bool shared_wing_feed(int engine)const{
        return engine_count%2 && engine==engine_count-1 && std::abs(units[engine].point.x)<1.e-6;
    }
};

const Airframe& airframe(std::string_view id);
// Load in g that the whole travel of the pitch surface gives at 850 km/h
// indicated at sea level, half fuelled, from the same polar and moment curve.
double control_gain(std::string_view id);
std::vector<std::string_view> airframe_ids();

enum class BatteryService { main, standby, apu, silver_zinc };

struct Installation {
    std::string_view model,key;
    int carrier;
    Vec center,half;
    // Mass is already present in the supporting part. Never add it to
    // JSBSim a second time. Feet and reaction loads use airframe axes.
    double mass_kg=0.,bolt_m=0.;
    std::array<Vec,4> feet{};
    unsigned drives=0; // contributing engine indices, not generator indices
    int bus=-1;
    double dc_ampere=0.,capacity_ah=0.;
    BatteryService service=BatteryService::main;
    int chamber=-1;
    std::array<Vec,4> sockets{}; // where the four wet posts meet the sump
    Vec union_point{},sump{};
    bool wet_mount()const{return union_point.y>sump.y;}
};
const Installation* installation(std::string_view model,std::string_view key);

// Internal tanks 0 left wing, 1 right wing, 2 body. The flight model, the
// feed system, the drain walls and the wing bending all read this table. It
// is generated from data/fuel-tanks.json by tools/fuel_tanks.py.
struct FuelVertex {
    std::int32_t x,y,z; // tenths of a millimetre in airframe coordinates
    Vec xyz() const {return {x*.0001,y*.0001,z*.0001};}
};
struct FuelTriangle {std::uint16_t a,b,c;};
struct FuelCell {
    enum Wall : unsigned {left=1,right=2,below=4,above=8,front=16,back=32};
    int carrier;
    Vec center,half; // volume centroid and conservative bounds
    unsigned walls; // parameter-only boxes use a six-face mask
    double volume_m3=0.;
    int first_vertex=0,vertex_count=0,first_face=0,face_count=0;
    std::string_view name{};
    unsigned outlets=0; // destination cell bits, zero for engine feed cells
    double valve_m3=0.; // receiver level valve, displaced liquid since filling
    Vec screen{}; // pickup above the local sump in body axes
    double inlet_radius_m=0.;
    double volume() const {return face_count?volume_m3:8.*half.x*half.y*half.z;}
    std::span<const FuelVertex> vertices() const;
    std::span<const FuelTriangle> faces() const;
    bool contains(Vec p) const;
    double volume_inside(Vec box_center,Vec half_size) const;
};
// Integral tank between two spars, in rib coordinates. The left wing mirrors it.
struct FuelBay {
    int tank;           // 0 for the tank of each wing, 2 for a part of the body tank
    double inner,outer,front,back,depth;
};
struct WetPanel {
    int bay,circuit;
    double inner,outer,front,back;
    enum Style {rib,fixed,flap} style;
    FuelCell wall; // starboard drawing, mirrored in x for the left side
    bool auxiliary=false;
    Vec center(int side)const{
        return {side?wall.center.x:-wall.center.x,wall.center.y,wall.center.z};
    }
    double level(int side,Vec down,double fraction) const;
    bool vertical_cut(double span,double z,double& bottom,double& top) const;
};
struct FuelTanks {
    struct Tank {
        double share;   // of the internal fuel mass
        Vec center;     // mass centre of the full tank
        Vec half;       // box with the same inertia as the full tank
        int order;      // 1 feeds first, equal numbers feed together
        Vec pump,bay;   // centre and half size of the bay around the pickup
        double volume_m3=0.;
        double hold=0.; // protected mass as a fraction of this circuit's capacity
    };
    std::string_view model;
    std::array<Tank,3> tank;
    int first,count;    // body cells
    int first_bay,bay_count;
    int first_panel=0,panel_count=0;
    struct FeedSequence {
        unsigned leading{}; // chamber mask, zero for a single manifold
        double initial_kg{},reserve_kg{};
        double withdraw(double kg,double early,double late,double limit)const;
    } sequence{};
    struct FuelGroup {
        double share{},transfer_at_kg{};
        Vec center{},half{}; // starboard for a wing group, body axes for a receiver
        unsigned mask{}; // receiving body cells
        bool overload=false; // wings share the first charge with the receivers
        double mass(double capacity,double kg)const;
    } auxiliary{},receiver{};
    bool measured()const{return !panels().empty() || (!cells().empty() && cells().front().face_count>0);}
    Vec wing_shift(int side,double capacity,double fuel)const;
    Vec spread(int circuit,double capacity,double kg)const;
    double panel_fraction(bool outer,double capacity,double fuel)const;
    Vec initial_shift(double capacity,double fuel)const;
    std::span<const FuelCell> cells() const;
    std::span<const FuelBay> bays() const;
    std::span<const WetPanel> panels() const;
    // Filled fraction of each tank for a part load of the whole aircraft.
    // The tanks that feed last are filled first.
    std::array<double,3> fill(double fraction) const;
};
const FuelTanks& fuel_tanks(const Airframe&);
// Mass in each tank when the aircraft carries this much internal fuel.
std::array<double,3> fuel_load(const Airframe&,double fuel_kg);
// Mass centre along the body with this internal fuel, before stores and gear.
double loaded_center(const Airframe&,double fuel_kg);

struct AeroCondition {
    double lift = 1, roll = 1, tail = 1, fin = 1;
    double drag = 0, roll_bias = 0, pitch_bias = 0, yaw_bias = 0;
    // Increments are evaluated in coefficient space before JSBSim applies
    // dynamic pressure and the aircraft's reference lengths and area.
    double lift_delta=0,roll_delta=0,side_delta=0;
    double roll_damping=1,pitch_damping=1,induced_scale=1;
    // The strip solution already contains the ailerons' rolling moment.
    bool sectional=false;
    std::array<double,2> twist_torque_nm{};
    std::array<double,2> pod_first_kg_m{},pod_modal_kg{};
    // Net air load and installed mass of each horizontal surface.
    std::array<double,2> tail_normal_n{},tail_kg{};
};

struct Start {
    std::string aircraft = "F-20";
    double latitude_deg = 24.4, longitude_deg = 118.4;
    double ground_m = 0, altitude_m = 2400, heading_deg = 90;
    double roll_deg = 0, pitch_deg = 1.9, tas_mps = 170, climb_mps = 0;
    double wind_north_mps = 0, wind_east_mps = 0;
    bool observed_air=false;
    double temperature_c=15.,pressure_hpa=1013.25;
    double fuel = .75, store_kg = 0, starting_power = .485, elevator_bias = 0;
    bool airborne = true, hot = true;
    bool gear_down = false;
    AeroCondition steady_air{};
    std::array<double,max_stations> mounts_kg{};
    double stores_cd=-1.; // mass-only callers retain their aggregate drag estimate
    double initial_flaps=0.;
    // Along the flight path, negative when full dry thrust cannot hold the
    // requested speed. Lift and pitch are balanced all the same.
    double unbalanced_mps2=0.;
    // Specific force of a steady flight initial condition. An untrimmed
    // launch has no such equilibrium and retains its specified loading.
    std::optional<Vec> settled_gravity{};
};

struct EngineCommand {
    bool starter = false, cutoff = true;
    // Engine command 0..1 = idle to military, 1..2 = afterburner.
    double power = 0;
    // Fraction of compressor flow diverted into the flap manifold.
    double bleed_fraction = 0.;
    // Thrust at the live compressor-face pressure and temperature over the
    // engine map, which stands for the nominal intake on a standard day.
    double inlet_factor = 1.;
};

struct Actuators {
    std::array<EngineCommand, max_engines> engines{};
    // Normalized surface authority. Positive commands roll right, pitch up,
    // yaw right. The JSBSim sign convention is applied in one place only.
    double roll = 0, pitch = 0, yaw = 0, steer = 0, brake = 0;
    bool overrule = false; // the pilot pulls through a spring stop
    std::array<double,2> pedal{};
    double gear = 0, flaps = 0, speed_brake = 0;
    AeroCondition aero;
    double left_store_kg = 0, right_store_kg = 0;
    std::array<double,max_stations> mounts_kg{};
    double stores_cd=-1.;
    std::array<Vec,max_stations> mount_shift{};
    std::array<double, 3> leak_kg_s{};
    std::array<int,3> tank_priority{1,1,2};
    Vec fuel_shift{}; // displacement of the central circuit's fuel centroid (m)
    std::array<Vec,2> wing_fuel_shift{}; // hydraulic redistribution in addition to the nominal loading
    bool fuel_measured=false;
    // One leg carries load while it is attached, its downlock is engaged and it
    // is fully down. Position runs from 0 stowed to 1 down. At -1 the leg moves
    // with `gear`, which otherwise only sets the drag shared by all legs.
    std::array<bool,max_legs> strut_connected{true,true,true,true,true,true,true};
    std::array<bool,max_legs> leg_locked{true,true,true,true,true,true,true};
    std::array<double,max_legs> leg_position{-1.,-1.,-1.,-1.,-1.,-1.,-1.};
    std::array<double,max_legs> strut_steer_rad{},strut_compression_m{-1.,-1.,-1.,-1.,-1.,-1.,-1.};
    std::array<Vec,max_legs> strut_shift_m{};
    Vec moving_cg{};
    double gust_north = 0, gust_east = 0, gust_up = 0; // gust relative to steady wind, m/s
};

struct EngineState {
    double n1 = 0, n2 = 0, egt_c = 0, oil_psi = 0;
    double thrust_n = 0, fuel_kg_h = 0, nozzle = 0;
    bool running = false, afterburner = false;
    double shaft_rpm=0,blade_deg=0,torque_nm=0,prop_angle=0;
    double manifold_inhg=0,head_temp_c=0,shaft_kw=0;
    double oil_k{},augment_fraction{},augment_in_kg_s{},augment_burn_kg_s{},augment_purge_kg_s{},header_kg{};
    void share_single_spool(std::string_view id){
        // A geared starter and accessories already follow the core state.
        // On one mechanical shaft the front stages share that speed.
        if(const double reference=single_spool_rpm(id);reference>0.){
            n1=n2;
            shaft_rpm=n2*.01*reference;
        }
    }
};

struct TyrePatch {
    Vec point{},force{}; // loaded contact in model axes (right, up, aft)
    double compression_m=0.,speed_mps=0.,load_n=0.;
};

struct Wheel {
    double compression_m = 0, speed_mps = 0, load_n = 0;
    bool down = false;
    double steer_rad = 0.;
    int count=0;
    std::array<TyrePatch,max_tyres_per_leg> tyres{};
    // Stroke components are averaged over tyre patches, work and force
    // are summed. Old single-resultant supports have no resolved parts.
    double piston_m=0.,tyre_m=0.,buffer_m=0.;
    double elastic_j=0.,dissipation_w=0.,buffer_n=0.;
    Vec point{},force{}; // resultant of a support without resolved tyres
};

struct FlightState {
    // Inertia divided by the reference moment for full pitch control.
    // Seconds squared, using the same representative effectiveness for
    // the rate damper and the pilot's short-term prediction.
    double pitch_response_s2(const Airframe& spec)const{
        return inertia_kg_m2[1]/std::max(1.,qbar_pa*spec.area_m2*spec.plan.mean_chord*.291);
    }
    bool strut_overload()const{
        if(!wow || mass_kg<=0.)return false;
        for(const auto& wheel:wheels)if(wheel.load_n>mass_kg*gravity)return true;
        return false;
    }
    double time = 0, latitude_deg = 0, longitude_deg = 0;
    double altitude_m = 0, agl_m = 0, ground_m = 0;
    double north_mps = 0, east_mps = 0, climb_mps = 0;
    double roll_deg = 0, pitch_deg = 0, heading_deg = 0;
    double p_rad_s = 0, q_rad_s = 0, r_rad_s = 0;
    Vec acceleration{},angular_accel{};
    double cas_mps = 0, tas_mps = 0, mach = 0, qbar_pa = 0;
    double static_air_c=15.,static_pressure_pa=101325.,sound_mps=340.29;
    double alpha_deg = 0, beta_deg = 0, nz = 0;
    Vec mass_center{}; // local offset of the remaining mass centre from the model origin
    Vec aero_force{}; // total applied aircraft-axis aerodynamic force, right/up/aft [N]
    double aero_normal_n = 0, aero_roll_nm = 0, aero_pitch_nm = 0;
    double aero_drag_n = 0, aero_yaw_nm = 0;
    double fuel_kg = 0, mass_kg = 0;
    std::array<double,3> inertia_kg_m2{};
    std::array<EngineState, max_engines> engines{};
    std::array<double,max_legs> leg_fraction{-1.,-1.,-1.,-1.,-1.,-1.,-1.};
    std::array<Wheel,max_legs> wheels{}; // one resultant per mechanical support
    std::array<double, 3> tanks_kg{};
    bool wow = false;     // any part of the aircraft rests on ground or water
    bool on_gear = false; // a landing gear strut carries load, as its switch reports
};

// Only this adapter may access the FlightGear property tree. Every instance
// owns a distinct FGFDMExec and physical state. Its lifetime is a sortie.
class Dynamics {
public:
    Dynamics(const std::string& model_root, const Start& start);
    ~Dynamics();
    Dynamics(const Dynamics&) = delete;
    Dynamics& operator=(const Dynamics&) = delete;
    const FlightState& state() const noexcept;
    // Loads on the strips at t=0 for a start without a trim solution. The
    // first step moves the aircraft by the accelerations they give.
    const FlightState& open(const AeroCondition&);
    const FlightState& step(const Actuators&, double ground_m);
    // Advance only a still-connected engine, using the residual body's
    // local air and tank inventory. Never advance a second rigid body.
    void residual_engine(int index,FlightState&,const Actuators&,Vec local_air,double density);
    // After separation the station is fixed in the original material
    // frame at the centroid of the fuel that left with the assembly.
    Vec tank_position(int index)const;
    void release_tank(int index,std::optional<Vec> carried_at=std::nullopt);
    double refill(int tank,double requested_kg);
    double transfer_fuel(int from,int to,double requested_kg);
    void release_engine(int index);
    void propeller_contact(int index,double rpm,std::array<double,2> rows);
    void impulse(Vec offset, Vec newton_seconds);
    void weather_pressure(double hpa);
    void weather_temperature(double temperature_c,double surface_m);
    void attach(double mass,Vec center,Vec half);
    void shed(double mass_kg, Vec center_m, Vec extent_m, int tank=-1);
    // Continuous surface erosion has no new connected body or release event.
    void erode(double mass_kg, Vec center_m, Vec extent_m);
    // Find an attainable steady airborne condition at the requested TAS,
    // height, climb rate, fuel and stores. Never alter a live pilot's state.
    using TrimProfile=AeroCondition (*)(const Start&,const FlightState&);
    static std::optional<Start> trim(const std::string& model_root,const Start&,TrimProfile profile=nullptr);

private:
    void transfer_mass(double mass,Vec center,Vec half,int tank);
    struct Impl;
    std::unique_ptr<Impl> impl_;
};

} // namespace aircombat
