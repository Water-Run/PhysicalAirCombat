// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <aircombat/aircraft.hpp>
#include <aircombat/airfields.hpp>
#include <aircombat/atmosphere.hpp>
#include <aircombat/wing_wake.hpp>
#include <aircombat/windscreen.hpp>
#include <aircombat/motion.hpp>
#include <aircombat/water.hpp>
#include <aircombat/receiver.hpp>
#include <aircombat/breakup.hpp>
#include <aircombat/scenery.hpp>
#include <aircombat/frangible.hpp>
#include <aircombat/instruments.hpp>
#include <aircombat/jack.hpp>
#include <functional>
#include <memory>
#include <optional>

namespace aircombat {

// Values are persisted in plans and ACR headers. Append new scenarios.
enum class Scenario { free, cold, runway, approach, formation, intercept, range, damage, duel,
                      bvr=9, formation_bvr=10, acm=11 };
constexpr bool paired_encounter(Scenario s) {
    return s==Scenario::intercept || s==Scenario::formation_bvr;
}
constexpr bool air_encounter(Scenario s) {
    return paired_encounter(s) || s==Scenario::duel || s==Scenario::bvr || s==Scenario::acm;
}
enum class Control { pilot, computer, remote };
enum class End { flying, wreck, water, ejected, outside, invalid, shattered };
enum class Intent { automatic, join, follow, patrol, observe, evade, return_home, land };
// Persistent IDs in tapes and saved loadouts. Append before count.
enum class Weapon { none, gun, aim9l, aim9m, r60, r73, aim7, r27, pod, practice, aim9b, r3s, pl2, pl5e, pl8, r27t,
    aim120, eagle_tank, fulcrum_tank, tiger_tank, freedom_tank, j7_belly, j7_wing, j12_tank,
    j10_belly, j10_wing, pl12, j8_belly, idf_tank, tc1, tc2, aim9p4, hq9, patriot2, s300, mica,
    red_top_training, aim120b, aim120c5, mica_ir, magic2, aim9x, aim7f, pl2b, count };
static_assert(int(Weapon::aim120)==16 && int(Weapon::s300)==34 && int(Weapon::mica)==35 && int(Weapon::red_top_training)==36);
static_assert(int(Weapon::aim120b)==37 && int(Weapon::aim120c5)==38 && int(Weapon::mica_ir)==39 && int(Weapon::magic2)==40 && int(Weapon::aim9x)==41);
static_assert(int(Weapon::aim7f)==42 && int(Weapon::pl2b)==43);
constexpr bool ground_exhibit(Weapon w){
    return w==Weapon::hq9 || w==Weapon::patriot2 || w==Weapon::s300;
}
enum class Receiver { none, thermal, imaging, reflected, active };
constexpr Receiver receiver(Weapon w){
    switch(w){
    case Weapon::aim7:case Weapon::aim7f:case Weapon::r27:return Receiver::reflected;
    case Weapon::aim120:case Weapon::aim120b:case Weapon::aim120c5:
    case Weapon::pl12:case Weapon::tc2:case Weapon::mica:return Receiver::active;
    case Weapon::mica_ir:case Weapon::aim9x:return Receiver::imaging;
    case Weapon::aim9b:case Weapon::aim9l:case Weapon::aim9m:case Weapon::aim9p4:
    case Weapon::r3s:case Weapon::r60:case Weapon::r73:case Weapon::r27t:
    case Weapon::pl2:case Weapon::pl2b:case Weapon::pl5e:case Weapon::pl8:case Weapon::tc1:case Weapon::magic2:
        return Receiver::thermal;
    default:return Receiver::none;
    }
}
constexpr bool radio_store(Weapon w){
    return receiver(w)==Receiver::active || receiver(w)==Receiver::reflected;
}
constexpr bool infrared(Weapon w){
    return receiver(w)==Receiver::thermal || receiver(w)==Receiver::imaging;
}
// Variant metadata shared by live stores, the trial editor and its solver.
// A zero mass denotes unpublished or conflicting data, never an inert round.
enum class PayloadKind { unknown, fragment, rod };
struct Payload {
    Weapon model;
    PayloadKind kind;
    std::string_view family;
    double assembly_kg;
    std::string_view source;
};
const Payload* payload(Weapon model);
// Forward guns only. A feed owns one magazine and a mechanical cycle.
// Type zero retains the generic round in older independent trials.
// Zero is a request for the catalogue setting. Events retain the
// resolved value even when a later build changes its catalogue.
enum class RoundKind { standard, solid, fragment, incendiary };
struct GunType {
    std::string_view label;
    int bore_mm,rpm;
    double projectile_kg,speed_mps;
    RoundKind kind=RoundKind::solid;
    int barrels=1;
    RoundKind resolve(RoundKind requested)const{
        return requested==RoundKind::standard?kind:requested;
    }
};
const GunType& gun_type(int);
struct GunFeed {
    int type=0,rounds=0;
    double cycling_s=0.;
    Vec muzzle{};
    int support=Keel;
    Vec half_spacing{};
    std::string_view installed_name{};
    RoundKind belt=RoundKind::standard;
    RoundKind round_kind()const{return gun_type(type).resolve(belt);}
    bool connected=true;
    // One magazine clock for the entire mechanism. Rotating groups
    // index a new tube at the same aperture. A fixed pair alternates.
    int barrel=0;
    std::array<double,7> retained{};
    Vec lip()const{return muzzle+half_spacing*(barrel==0?-1.:1.);}
    std::string_view label()const{return installed_name.empty()?gun_type(type).label:installed_name;}
    // Retained heat over the local cooling bath. The old generic feed
    // provides the simulation scale; no gun temperature is inferred.
    double heat_j=0.,input_j=0.,released_j=0.,cooling_rate=0.;
    unsigned fired=0; // The luminous insert follows this belt, not the global object id.
    static constexpr double scale_j=.5*.102*641.*641.*.06/.012;
    double active_heat()const{return gun_type(type).barrels==1?heat_j:retained[barrel];}
    double level()const;
    void cool(double density,double speed,double dt);
    double ready_time(double dt)const;
    void cycle(double offset_to_end);
    void discharge(double dt,double at);
};
struct FeedEvent {int slot;double time;};
FeedEvent next_feed(const std::array<GunFeed,4>&,double dt);
void advance_feeds(std::array<GunFeed,4>&,double dt);
struct GunMount {
    std::string_view aircraft;
    std::array<GunFeed,4> feeds;
};
int gun_type_count();
const GunMount& gun_mount(std::string_view);
constexpr Weapon default_trial(PayloadKind kind){
    return kind==PayloadKind::rod ? Weapon::r27 : Weapon::aim9b;
}
struct ExternalTank {
    Weapon type;
    std::string_view aircraft;
    double litres,dry_kg,radius,length,clearance;
    bool paired,wing,center;
    static constexpr SectionMaterial skin{2700.,70.e9,265.e6,.12};
    static constexpr double density=fuel_density_kg_m3;
    double capacity() const {return .001*density*litres;}
    double shell_mass() const {return dry_kg*.63;}
    double drag_area() const;
};
const ExternalTank* external_tank(Weapon);

// Material coordinates and the state of the liquid survive separation.
// Fuel mass remains in exactly one owner: a station or a loose body.
struct TankWall {
    Vec apparent{0.,-1.,0.},aperture{};
    double area_m2=0.,work_j=0.,remaining=1.;
    void settle(Vec local);
    void dent(const ExternalTank&,Vec point,double joules);
    struct Spill {double mass=0.,mist=0.;};
    Spill discharge(const ExternalTank&,double fuel_kg,double qbar_pa)const;
};
enum class Rack { loaded, opening, departing, empty, damaged };
enum class Seeker { safe, standby, preparing, searching, acquiring, tracking, lost };

struct TestConditions {
    enum class Kind { off, flight, cannon, pressure, ring, inert };
    Kind kind=Kind::off;
    double height=35.,speed=160.,sink=15.,bank=0.,pitch=0.;
    double offset=0.,vertical=0.,relative_speed=130.;
    int direction=0;
    bool sea=false, gear=false, crossing=false, cold=false;
    bool on_final=false, touchdown=false;

    // Optional so old recordings retain their same-type, head-on setup.
    struct Peer {
        std::string aircraft;
        double speed, sink, heading, bank, pitch, lead;
    };
    std::optional<Peer> peer{};
    std::optional<double> azimuth{};
    double elevation=0.,distance=0.;
    Weapon model=Weapon::none;
    bool contact_only=false;
    double along=0.,flaps=0.,power=.485;
    int rounds=1;
    double rounds_per_m2=4.;
    std::optional<bool> peer_gear{};
    std::optional<double> peer_flaps{},peer_power{};
    // Fixed mass for matched collision trials. Absent: use the mission
    // fraction of the peer's own usable fuel, as in existing recordings.
    std::optional<double> peer_fuel_kg{};
    int gun=0;
    RoundKind round_kind=RoundKind::standard;
    bool gun_air=false; // Historical material fixtures used a free-fall reference.

    // Both the editor and World consume this relative pose in metres.
    // Coordinates are runway aligned, with -Z pointing along the runway.
    struct Path {
        Vec start, velocity;
        double duration;
        Weapon model=Weapon::none;
    };
    Path path(const Airframe& own) const;
    std::vector<Vec> pattern() const;
};

// Optional air-start geometry, in local runway axes. The solver owns
// attitude and velocity from the first integration step onward.
struct AirStart {
    double height=2410.,speed=170.;
    double lateral=145.,trail=154.,step=9.;
    double separation=5025.,offset=475.;
    std::optional<Geo> location;
    double heading=0.;
    bool sea_level=false;
    bool fixed_altitude=true; // Old recordings used an automatic rise.
};

struct Mission;
// A local formation slot owns its fuel and installed load. Offsets are
// relative to its own leader, in right/up/aft metres.
struct Participant {
    std::string aircraft;
    int team=0,loadout=0;
    Control control=Control::computer;
    double fuel=.75,external_fuel=1.;
    std::optional<std::array<Weapon,max_stations>> fit;
    Weapon center_tank=Weapon::none;
    std::array<Weapon,2> wing_tanks{};
    std::array<RoundKind,4> gun_belts{};
    std::optional<double> right_m,trail_m,up_m,speed_mps;
    void configure(Mission&)const;
};
struct Mission {
    std::string aircraft="F-20";
    Scenario scenario=Scenario::free;
    bool wing_wakes=true; // Aircraft meet the wakes of each other's wings.
    bool original_duel=false; // Input reruns of recordings predating the wider start.
    Weather weather=Weather::scattered;
    double fuel=.75, hour=16.5;
    int physics_hz=default_physics_hz;
    int runway=0, players=1, loadout=0, opponent_loadout=0;
    int livery=0; // Visual only. Actual textures are optional assets in the client.
    std::optional<std::array<Weapon,max_stations>> fit;
    Weapon center_tank=Weapon::none;
    std::array<Weapon,2> wing_tanks{};
    std::array<RoundKind,4> gun_belts{};
    double external_fuel=1.;
    std::string opponent="MiG-29A", wingman="F-5A";
    // An empty value preserves the paired type in legacy intercepts.
    std::string opposing_wingman{};
    unsigned seed=20;
    std::optional<unsigned> weather_seed;
    double cover=-1.,humidity=-1.;
    bool assist=true;
    double initial_health=1.,life_hours=0.;
    int wear_mode=0;
    int reliability=0,assist_level=2;
    // Test bench only: no linkage, feel unit or flight computer on board.
    bool bare_controls=false;
    // Test bench only: a towing tank without waves has 0.
    double sea_share=1.;
    double environment_rate=1.,pilot_tolerance=1.;
    bool crew_injury=true;
    // Small conveniences outside the control laws, such as letting the parking
    // brake go when the throttle opens for take-off. Unset in recordings made
    // before the setting existed, where the keyboard assistance decided.
    std::optional<bool> convenience;
    double temperature_at(double seconds)const;
    bool measured=false;
    double wind_north=0.,wind_east=0.,temperature=15.,pressure_msl=1013.25;
    TestConditions test{};
    std::optional<AirStart> airborne;
    double final_distance_m=6800.;
    std::vector<Participant> participants;
    void validate_participants();
};

struct Departure {
    Geo point;
    double heading,ground,along;
    double requested_m=0.,required_m=0.,distance_m=0.,first_hazard_m=-1.;
    bool obstructed=false;
    bool allowed()const{return first_hazard_m<0.;}
};
AeroCondition balanced_air(const Start&,const FlightState&);
// The same on wings which have not bent yet.
AeroCondition sudden_air(const Start&,const FlightState&);
Departure departure(const Mission&,Terrain&,Scenery* scene=nullptr);

struct ReceivedWork {
    int part;
    double work, opening;
    double direct_j=0.,path_m=0.,heat_j=0.;
};

struct ResonatorSample {
    int part=-1;
    Vec half{},strike{}; // metres in the struck member's axes
    double mass_kg=0.,plastic=0.,fracture_j=0.;
    double liquid_kg=0.,aperture_m2=0.;
};

// A sparse receipt from a real material pass. The renderer uses this
// pose even if the aircraft has moved or the part has separated since.
struct RoundContact {
    // Only cylindrical airframe sections use the paint shader's radial
    // projection. Other surfaces use the actual world-space contact.
    struct Facing {int part=-1;Vec rest{},axis{};};
    Facing near_sheet{},far_sheet{};
    Vec normal{},travel{},carrier{},back{};
    double near_j=0.,far_j=0.,delay_s=0.;
    double air_j=0.,wind_j=0.,distance_m=0.;
    // Work in the projectile is separate from work in the receiver.
    // Only a ruptured round has a reserve, a drift and a thermal ledger.
    double shell_j=0.,carry_j=0.,recoil_j=0.,reserve_j=0.,thermal_j=0.,heat_j=0.;
    Vec release{};
    double release_s=0.;
    struct Glint {
        Facing sheet{};
        Vec offset{},axis{};
        double delay_s=0.,work=0.,heat=0.,diameter_mm=0.;
        bool outward=false;
    };
    std::vector<Glint> glints;
};
struct SurfaceStrike {
    const char* material="earth";
    Subsoil soil{};
    Vec normal{},velocity{};
    int solid=-1;
    double normal_j=0.,silt=0.,rain=0.;
};
struct FlightEvent {
    int tick=0, actor=0, target=-1, part=-1;
    std::string name;
    double value=0;
    Geo point{};
    Weapon weapon=Weapon::none;
    int sequence=0;
    double fraction=0.;
    Vec effect_axis{};
    double reach=0.,deposited=0.,source_energy=0.;
    unsigned sectors=0;
    std::array<double,32> arc{};
    Vec first_axis{};
    std::vector<ReceivedWork> received{};
    JointPulse sound{};
    ResonatorSample resonator{};
    // An operation the aircraft could not carry out, and the reason.
    std::string operation{},cause{};
    double sliding_j=0.,friction_heat_j=0.,wear_j=0.;
    int contact_until=-1;
    unsigned contact_patches=0;
    int gun=0;
    RoundKind ammunition=RoundKind::standard;
    int article_serial=0,other_serial=0,store_plate=0,feed=-1;
    int barrel=-1;
    Weapon struck=Weapon::none;
    std::shared_ptr<const RoundContact> metal{};
    double burst_work_j=0.;
    double case_j=0.,cloud_kg=0.,air_j=0.,escaped_j=0.,propagation_s=0.;
    TransferWindow transfer{};
    Vec to_surface{};
    double kinetic_j=0.,remaining_j=0.;
    std::optional<SurfaceStrike> surface{};
    Vec carrier{};
    bool tracer=false;
    std::shared_ptr<const std::array<double,32>> arc_seconds{};
    void account(int receiver_part,double joules,double opening,double direct_m=0.,double heat_j=0.);
};

// Stored work follows the article across the release joint.
struct StoreDamage {
    std::array<double,3> strain{};
    double split_z=0.,separation_j=0.;
    enum Part {receiver,controller,battery,load,motor,count};
    std::array<double,count> loss{};
    double fin_j=0.,work_j=0.;
    bool broken()const{return strain[0]>=1. || strain[1]>=1. || strain[2]>=1.;}
    bool disconnected()const{return loss[receiver]>=1. || loss[controller]>=1. || loss[battery]>=1.;}
    static double capacity(Weapon,const SectionMaterial&,int band);
    void deform(Weapon,const SectionMaterial&,Vec point,double work,int band);
};

struct Station {
    Weapon store=Weapon::none;
    Rack state=Rack::empty;
    int side=0;
    double phase=0;
    double preparation=0.;
    DetectorState detector{};
    double weight_kg=0;
    Vec location;
    double fuel_kg=0.,capacity_kg=0.,transfer_kg_s=0.,leak_kg_s=0.;
    TankWall wall{};
    // Localised accumulated plastic work on the three tapered store cells.
    // A failed cross section is released separately from its rail.
    StoreDamage damage{};
    bool broken() const {return damage.broken();}
    void dent_store(const Airframe&,int station,Vec point,double work,int band);
    bool attached() const {return state==Rack::loaded || state==Rack::opening;}
    bool tank() const {return capacity_kg>0.;}
    bool selectable() const {return attached() && !tank() && !broken() && store!=Weapon::red_top_training;}
    double drag_area(const Airframe&) const;
    void dent(Vec local,double joules);
};

struct Contact {
    int id;
    Geo position;
    Vec velocity;
    bool friendly=false, shared=false, visual=false;
    double signal=0, heat=0, age=0;
    bool infrared=false;
};

struct Avionics {
    static constexpr double sweep_deg=58.,sweep_rad_s=2.126;
    Mode mode=Mode::navigation;
    bool irst=false;
    double sensor_cooling=0.;
    bool radar=false, lock_request=false, locked=false, armed=false, trigger=false, cannon=false;
    int selected=-1, track=-1, gun_rounds=300, flares=24, chaff=30, rack=0;
    int initial_rack=-1;
    int supported=-1; // First-hand carrier illumination survives a selector change.
    Weapon initial_store=Weapon::none;
    bool in_view=false;
    double scan=0,irst_angle=0,quality=0,seek_time=0,heat_signal=0,release_wait=0,gun_heat=0;
    double cursor_x=0,cursor_y=0;
    double seeker_azimuth=0, seeker_elevation=0, sight_azimuth=0,sight_elevation=0;
    double last_shot=-100, last_flare=-100, cooling=0;
    Seeker seeker=Seeker::safe;
    std::vector<Contact> contacts;
    std::array<Station,max_stations> mounts;
    std::array<GunFeed,4> feeds{};
    static bool accepts(const Airframe&,int station,Weapon);
    static double weight_of(Weapon);
    static Vec envelope(Weapon);
    static double nose(Weapon);
    static double axial_offset(Weapon);
    static double body_radius(Weapon);
    Weapon selected_weapon() const;
    static int gun_capacity(const Airframe&);
    // Empty means that this trigger could be accepted in the current tick.
    std::string_view inhibit(bool powered,bool on_ground,bool gun_trigger) const;
    const Contact* target() const;
    void cycle_weapon();
    void cycle_type();
    void default_weapon();
    void after_release(Weapon prior);
    void prepare_stations(bool powered);
    void select_station(int index);
    std::string_view tracking_reason() const;
    void cycle_track();
    void set_loadout(const Mission&, const Airframe&);
    std::array<double,2> weight() const;
    std::array<double,max_stations> suspended() const;
    double drag(const Airframe&) const;
    int visible_count(const Airframe&) const;
    void power_down(bool clear_visual=true);
};

enum class InputSource { keyboard,mouse,stick,gamepad,touch,inertial,agent };
struct InputFrame {
    InputSource source=InputSource::keyboard;
    TouchControls touch;
    std::optional<MotionSample> pose;
    double brakes=0;
    double brake_left=0, brake_right=0, lever_split=0.;
    bool differential_levers=false, cannon=false, runup=false, overrule=false;
    bool center=false,trigger=false;
};

struct TaskState {
    Geo waypoint{};
    double hold_height=0, hold_heading=0;
    bool autopilot=false;
    std::array<bool,2> bottles{true,true};
    Intent intent=Intent::automatic;
    Intent assigned=Intent::automatic;
    double intent_until=0;
    std::string behavior="manual";
    double time_in_state=0;
    int leader=-1, waypoint_index=0;
    int planned_loadout=-1;
    std::optional<Vec> formation_offset;
    // Coming home: to the entry of the circuit, onto the extended centre
    // line, down the slope with wheels and flaps out, along the runway.
    enum class Circuit {entry,line,final,rollout};
    Circuit circuit=Circuit::entry;
    double unsettled=0.;  // seconds outside the limits of a stable approach
    double held=0.;       // steady part of the pull on the way down
    double lowering=0.;   // steady part of the pull that eases the nose down
    double set_power=0.;  // lever setting found on the way home, over the cruise one
    double leaning=0.,footing=0.; // steady aileron and rudder against a wing or an engine lost
    double tilt=0.;       // and the bank that keeps a straight path with them, degrees
    double course=0.;     // direction over the ground a moment ago, degrees
    double quicker=0.;    // m/s added for a wing that lifts less than it should
    double downwind=0.;   // side of the field that the circuit uses, from the chart
    double clearance=0.;  // highest ground under that side
    // Last own observation of an opponent, kept after the track expires.
    std::optional<Contact> sighting;
    double sighted=0;
    int hits=0, defeats=0, score=0;
    bool landed=false, assigned_target=false;
    double last_ground_speed=0;
};

struct Immersion {
    // Fraction of the floodable volume of each connected section.
    std::array<double,part_count> fill{};
    std::array<double,max_engines> ingestion{};
    double displaced=0.,flooded=0.,wet_time=0.,underwater=0.,impact=0.,surface=0.;
    SeaPatch sea;      // the waves around this aircraft
    double making=0.,since=1.; // drag of the waves the hull makes over speed squared, and its age, s
    double stream=0.; // how far water has run into the open end of the hull
    bool contact=false,bus_wet=false;
    double peak_pa=0.,crush_work=0.;
    // Water load on the bottom of each bay of the hull and the area it wets.
    std::array<double,HullDesign::bays> bed_n{},bed_m2{};
    int first=-1;
    // Power that the pressure of the hull, in thirds of a compartment, and of
    // every other part spends on the water near the surface, W. Mean over the
    // last few hundredths of a second, with the place and the velocity it came
    // from, both weighted by the power.
    struct Stir {
        double watt=0.,beam=0.;
        Vec at{},speed{};
        void fade(double keep){watt*=keep;beam*=keep;at*=keep;speed*=keep;}
        void add(double w,Vec where,Vec v,double half){watt+=w;beam+=w*half;at+=where*w;speed+=v*w;}
    };
    static constexpr int hull_stirs=12;
    std::array<Stir,hull_stirs+part_count> stir{};
};
// A sheet of water that leaves the side of a hull, an engine or a wing.
struct WaterJet {
    int key=0;
    Vec at{};      // body axes, at the edge of the wetted face
    Vec velocity{};// world axes, m/s
    Vec reach{};   // half length of the edge it leaves, body axes
    double kg_s=0.,level=0.; // flow and altitude of the water there
};

// Approximate game profiles, shared between the stand and live dynamics.
struct EscapeFit {
    const char *label;
    double chair,pack,hood,rail_speed,sustain,stabilizer,canopy,lines;
    double burn_time,righting;
    // Model sequencer settings, in seconds, metres and pascals.
    double low_release=.36,fast_release=.61,reef_delay=.0,barostat_m=6100.,switch_pa=7100.;
    int drogues=1;
    double extraction_speed=8.3; // Pilot chute extraction assist, m/s
    double timed_drogue_s=-1.; // separate mechanical sequence, if fitted
};
EscapeFit fit_for(const Airframe&);

// Phase describes an observed transition. It is never a survival roll.
enum class EscapePhase { seated, handle, clearing, riding, opening, canopy, landed, lost, jammed };
struct EscapeBody {
    Geo point{};
    Vec velocity{};
    bool resting=false;
};
struct Escape {
    EscapePhase phase=EscapePhase::seated;
    int presses=0,last_press=-500;
    double handle=0.,time=0.,chair_time=0.,line=0.,inflation=0.,stability=0.;
    double load=0.,peak=0.,touchdown=0.,opening_load=0.,injury=0.,burn=0.;
    double drogue=0.,release_time=0.;
    bool fitted=false,hood_lost=false,launched=false,separated=false,wet=false,stabilize=false;
    Vec initial_up{},axis{},right{},angles{};
    EscapeBody hood{},seat{},person{};
    Physiology crew{};
    bool terminal()const{return phase==EscapePhase::landed||phase==EscapePhase::lost||phase==EscapePhase::jammed;}
};

// Single-zone, isothermal cabin. The deployed state and relative cord
// displacement are carried on the same clock as the parent airframe.
struct PassengerCabin {
    double pressure_pa=0.,volume=0.,aperture=0.;
    double inlet_kg_s=0.,outlet_kg_s=0.,relief_kg_s=0.;
    bool pilot_bay=false,passenger_masks=true;
    bool released=false;
    Vec drop{},rate{};
    double target_pa(double ambient)const;
    void integrate(double ambient_pa,double opening_m2,double supply_kg_s,Vec proper,double dt);
};

struct AircraftSlot {
    int id,team;
    Control control;
    const Airframe& spec;
    const Start initial;
    Dynamics dynamics;
    Systems systems;
    ElasticAirframe elastic;
    Structure structure;
    PassengerCabin cabin;
    MobileControls mobile;
    Commands commands;
    bool manual_parking=false;
    InputFrame input;
    FlightState flight;
    Geo previous_position{};
    Frame previous_basis{0,0,0};
    Equipment equipment;
    Avionics avionics;
    TaskState task;
    End end=End::flying;
    double canopy=0,canopy_target=0,life=0,ground_time=0,impact_time=0,previous_sink=0;
    double sweep=0;
    double contact_energy=0.;
    // Extremes of the load factor within a step. Contacts run on a finer
    // clock, and the state holds the last of its intervals alone.
    double nz_high=1.,nz_low=1.;
    SurfaceWork surface_work{};
    std::array<double,part_count> contact_work{};
    std::array<BearingWork,part_count> bearing_work{};
    // Outflow leaves the rigid bodies as a continuum. Do not also
    // count the same kilograms in the mass of a loose tank.
    double fuel_released_kg=0.;
    // Part of the body tank that a wreck still encloses.
    double tank_support=1.;
    std::array<bool,3> venting{};
    std::array<unsigned,3> pool_serial{};
    double impact_kj_kg=0.;
    double crush_joules=0.,worst_patch=0.;
    Vec impact_site{},impact_normal{},entry_velocity{};
    // Preserve the sample that acted over the last integration interval.
    std::optional<WeatherSample> air_sample;
    // What the wings of other aircraft, and the own earlier path, do to that
    // air. Set by the world before the step.
    WakeAir wake_air{};
    double circulation=0.; // of the own wing, m2/s
    const WeatherSample& sample_air(const Mission&);
    Structure::AirLoads residual_flow{};
    Windscreen windscreen;
    int impact_part=-1;
    int last_scrape=-100, last_collision=-100, last_fitting=-100;
    int divided=1; // own intervals in the last step, beside a sign or a light
    bool water_contact=false;
    Immersion water;
    bool wheels=false;
    bool nav_lights=true, landing_lights=true, taxi_lights=false, panel_lights=true;
    std::array<double,max_legs> rotation{},wheel_rate{},strut_travel{},leg_travel{},impact_load{};
    // A release can be observed for the first time during a replay seek.
    // Preserve the linkage independently of the parent's zeroed contacts.
    struct ReleasedLeg {
        double travel=-1.,stroke=0.,steer=0.,rotation=0.,rate=0.;
        std::array<double,4> suspension{};
        std::vector<int> rails;
    };
    static constexpr double wheel_coast_rate=.29;
    std::array<ReleasedLeg,max_legs> released_legs{};
    const ReleasedLeg& release_leg(int index);
    std::array<double,max_legs> tire_temperature{},tire_wear{};
    double pitch_limit=1.,positive_g_limit=0.,negative_g_limit=0.;
    double truck_alignment_rad=0.;
    std::array<Physiology,5> additional_crew{};
    std::array<double,part_count> peak_load{};
    int crew_count=1;
    Escape escape;
    double hours_at_start=0.,condition_at_start=1.;
    double ambient=15.,pressure_msl=1013.25,prior_nz=1.,prior_dt=0.,average_rate=0.;
    void update_gear(Actuators& controls);
    void move_legs(Actuators& controls);
    std::array<LegJack,max_legs> leg_jacks{};
    void external_fuel(const DamageEffects&);
    void align_stores(Actuators&);
    std::array<double,max_engines> fan_phase{};
    std::array<double,max_engines> compressor_phase{};
    void advance_fans();
    void advance_scanners();
    double scanner_drive(bool infrared)const;
    void update_wheels();
    void condition_crew();
    std::optional<ModePanel> modes;

    AircraftSlot(int id,int team,Control,const std::string& root,const Start&,const Mission&);
    const std::string& model() const {return initial.aircraft;}
    Vec seat_eye(int index) const;
    Geo geo() const {return {flight.latitude_deg,flight.longitude_deg,flight.altitude_m};}
    Vec velocity() const {return {flight.east_mps,flight.climb_mps,-flight.north_mps};}
    Frame frame() const {return {flight.heading_deg,flight.pitch_deg,flight.roll_deg};}
    bool alive() const {return end==End::flying;}
    // Whether the cabin around a seat is still part of the aircraft. The nose
    // can break behind the seats and leave its rear frames on the wing.
    bool aboard(int seat=0) const;
    bool escape_supported() const {
        return (alive() || end==End::wreck) && aboard() && !structure.exhausted();
    }
    bool escape_ready() const;
    bool keyboard_help() const {
        return commands.assist && control!=Control::computer &&
               (input.source==InputSource::keyboard || input.source==InputSource::mouse);
    }
    void steer(const Mission& mission,Terrain& atlas);
    void enter_wreck(End why);
    void absorb(int part,Vec point,Vec local_normal,double joules,int store_band=-2);
    // Loose material that a fresh opening lets into an occupied section.
    void enter_cabin(const ContactSample& hit);
    // The seats inside a piece that broke off, by its centre and half size.
    void ride(Vec center,Vec half,Vec change,Vec up);
    void ground_load(int part,const Patch&,Vec local_impulse);
    // Motion and contacts of a wreck, then its material and equipment.
    void advance_free_body(Terrain&,const Mission&);
    void resolve_free_body();
    void interact_water(Motion&,const Floor&,const std::vector<SkinCell>&,double h,bool live);
    // Impulse of the water on one length of the fuselage in a step.
    struct HullPatch {int part=0;Vec at,normal{},impulse{};double pressure=0.,area=0.,work=0.,entry=0.,speed=0.,beam=0.;int bay=-1;};
    bool sheltered(Vec)const;
    // The water under one point of the body: height of its tangent plane over
    // the origin of the body, its normal and how it moves.
    struct Swell {double level=0.;Vec up{0.,1.,0.},flow{};};
    Swell swell(const Motion&,double level,Vec up,Vec point)const;
    std::vector<WaterJet> water_jets()const;
    void plane_hull(const Motion&,double level,Vec up,double h,std::vector<HullPatch>& out);
    // Share of the hull bottom where the water has let air in, bay by bay.
    std::array<double,HullDesign::bays> hull_air=dry_hull();
    static constexpr std::array<double,HullDesign::bays> dry_hull(){
        std::array<double,HullDesign::bays> air{};air.fill(1.);return air;
    }
    DamageEffects failures() const;
    void command(std::string_view key,double value,bool apply=true);
    // Why an operation would have no effect now, or an empty string.
    std::string_view refusal(std::string_view key,double value) const;
private:
    friend class World;
    std::array<const Installation*,2> scanners_{};
    std::array<double,2> scanner_phase_{};
    FlightState arriving(double h)const; // where the forces of a step of h act
    void advance_motion(const Mission& mission,Terrain& atlas);
    void resolve_structure();
};

struct LooseCell {
    int tile;
    Vec center,half; // relative to the original sheet centroid
    double mass,capacity;
};

struct Debris {
    int owner,part;
    Geo pos;
    Vec vel, attitude, spin;
    double age=0;
    bool stopped=false;
    Vec half{.079,.079,1.27};
    double mass=78,rest_time=0;
    unsigned serial=0;
    Vec source_center{};
    double crush=0.;
    double fuel=0.;
    double work_capacity=0.;
    // The detached shell keeps its own material coordinates. Lost cells
    // cannot touch the ground again or be drawn at the next replay seek.
    MaterialGrid material{};
    Vec removed_center{};
    std::vector<LooseCell> cluster{};
    std::vector<int> sheet_rails{};
    Vec cluster_inertia{};
    SurfaceWork surface_work{};
    unsigned support_mask=0;
    FuelSpray spray{};
    Vec leak_point{};
    // A detached parent can still carry its own control surfaces. Each
    // constraint is solved once, on its child, keyed by the parent's serial.
    unsigned carrier=0;
    std::vector<Fastener> fasteners{};
    double joint_load=0.;
    // Detached bearings retain their phase. The two contra-rotating rows
    // are mechanically geared to one effective shaft.
    struct FreeRotor {
        double phase=0.,speed=0.,radius=0.,inertia=0.,pitch=0.,sense=1.;
        bool paired=false;
        std::array<double,8> tips{};
        void advance(double axial,double density,double rubbing,double dt);
    } rotor{};
    JointPulse constrain(Debris& support,double h);
    void advance_spray(double air,double density,double speed,bool submerged);
    Weapon store=Weapon::none;
    int station=-1;
    double store_lo=0.,store_hi=0.; // clipped segment in the baked model
    TankWall wall{};
    Vec tank_center{};
    double leak_kg_s=0.;
    double wheel_rate=0.,wheel_turn=0.;
    Vec inertia() const;
    void balance_discharge(Motion& body);
    void inherit_store(const Station&,int index,Vec center);
    void strike_tank(Vec local,double joules);
    void settle_tank(const Motion&);
    void measure_cluster();
    FragmentSet erode_cluster(Motion& body,Vec point,Vec normal,double work,bool water);
    Vec contact_corner(int corner) const;
    FragmentSet erode(Motion& body,Vec point,Vec normal,double work,bool water);
};

// Provenance of a sample, not a flight mode. An interrupted sample has
// no coordinates or strength. Older tapes simply lack these fields.
enum class SignalSource { none, external, echo, heat, imager, link, decoy };
enum class SignalGap { none, power, cue, illumination, view, terrain, contrast, aperture };
struct StoreSignal {
    SignalSource source=SignalSource::none;
    Vec offset{},velocity{};
    double strength=0.;
    SignalGap gap=SignalGap::none;
    const char* name() const;
    const char* cause() const;
};
struct StoreMotor {
    // Burn progress only advances while the motor consumes inventory.
    double elapsed=0.,impulse_ns=0.;
    // Sensible energy relative to 15 C, heat received and heat rejected.
    double wall_j=0.,supplied_j=0.,shed_j=0.;
    double jet_j=0.,on_skin_j=0.,inlet_j=0.;
    static double capacity(Weapon);
    double temperature(Weapon)const;
};
struct Effector {
    int serial,owner,target;
    Weapon type;
    Geo pos;
    Vec vel;
    double age=0;
    double grace=0;
    bool distracted=false;
    double motor=0., plume=0.;
    // Exercise-only condition state. No manufacturer failure-rate table.
    int fault=0,attached_to=-1,attachment=-1;
    double reserve=1.,charge=1.;
    Vec local{},axis{};
    double retained_kg=0.;
    bool test_body=false;
    // Display-only derivative of the actual flight direction. Include it
    // in each snapshot so a paused or reverse-seek view has the same pose.
    Vec direction_rate{};
    // Display telemetry derived after the world step. No feedback into flight.
    double load_g=-1.;
    bool tracking_sample=false;
    StoreSignal sample{};
    double thrust_n=0.;
    // Roll datum transported with the trajectory. In aircraft axes only
    // after embedding. A zero vector denotes no recorded orientation.
    Vec up{};
    int gun=0;
    double born_fraction=0.;
    DetectorState detector{};
    int crossed=-1; // Last material traversal already settled on this trajectory.
    StoreDamage damage{};
    StoreMotor drive{};
    int rail=-1;
    Vec free_axis{},spin{};
    int crossed_store=-1;
    double drag_j=0.,wind_j=0.,path_m=0.;
    RoundKind ammunition=RoundKind::standard;
    double shell_work_j=0.;
    int feed=-1,barrel=-1;
    bool tracer=false;
    Vec vane_deflection{};
    RoundKind round_kind()const{return gun_type(gun).resolve(ammunition);}
    Vec forward()const{return free_axis.squared()>.5?free_axis:vel.normalized();}
    bool offline()const{return fault==1 || damage.disconnected();}
    bool stopped_motor()const{return fault==2 || damage.loss[StoreDamage::motor]>=1.;}
    bool inert_load()const{return fault==3 || damage.loss[StoreDamage::load]>=1.;}
    // Existing exercise safety delay. Independent trials start released.
    static constexpr double safe_seconds=.42;
    bool isolated_load()const{return inert_load() || offline() || charge<=0. || attached_to>=0;}
    double mass_kg() const;
    const char* observation() const;
};

int exercise_fault(const Mission&,int serial,Weapon,double condition);

struct Decoy {
    int owner;
    bool hot;
    Geo pos;
    Vec vel;
    double age=0;
};

FlightSurface sweep_surface(const Structure&,Vec start, Vec end, double pad);

// A drifting control volume after liquid droplets have left their source.
// Masses of product are expressed as the fuel consumed, not fuel plus air.
struct AirborneFuel {
    int id=0,owner=0,part=0,source=0;
    Geo position{};
    Vec velocity{},wind{};
    double age=0.,mass=0.,air=0.,burned=0.,thermal=0.,rate=0.,heat=0.;
    double density=1.225,radius=0.,width=0.,travel=0.;
    void add(double kg,Geo site,Vec incoming,double temperature,double aperture);
    void advance(double dt);
};

struct FuelWake {
    std::vector<AirborneFuel> parcels;
    int serial=0;
    double incoming=0.,oxidized=0.,dispersed=0.;
    void release(int owner,int part,int source,Geo site,Vec velocity,Vec wind,double density,
                 double kg,double heat,double area);
    void advance(double dt,Terrain& ground);
};

class World {
public:
    World(std::string model_root,Terrain& terrain,const Mission& mission);
    void step(FrameJobs<max_frame_workers>* jobs=nullptr);
    void advance(unsigned steps,FrameJobs<max_frame_workers>* jobs=nullptr);
    Mission mission;
    Terrain& ground;
    int tick=0,serial=0,event_sequence=0;
    int hz=default_physics_hz;
    double step_dt=1.0/double(default_physics_hz);
    // Every interval again in this many equal parts. A reference for the
    // error of the step beyond the rates offered by the game.
    int divisions=1;
    std::vector<std::unique_ptr<AircraftSlot>> slots;
    std::vector<FlightEvent> history;
    std::vector<Discharge> flashes;
    std::vector<Debris> debris;
    std::vector<FragmentSet> wreckage;
    Fittings fittings;
    FuelWake wake;
    std::vector<WingWake> wing_wakes; // one for each slot
    std::vector<Effector> objects;
    std::vector<Decoy> decoys;
    Geo practice{};
    bool practice_hit=false;
    int objective=0;
    double time() const {return (tick+input_phase_)*step_dt;}
    // Whether more than this many seconds have gone by since a step.
    bool since(int then,double seconds)const{return (tick-then)*step_dt>seconds+1.e-9;}
    bool observing()const{
        return !mission.participants.empty() && !slots.empty() && slots.front()->control==Control::computer;
    }
    AircraftSlot& at(int id);
    void command(int id,std::string_view key,double value=1);
    // Fractions refer to the next outer step. The unstamped path is
    // immediate, including network set-up commands issued before a step.
    void schedule(int id,std::string_view key,double value,double fraction);
    void validate_button(int id,std::string_view key,double value);
    void issue(int id,const InputFrame& frame);
    void set_control(int id,Control mode);
    void fault(int id,int part,double severity,bool fire=false);
    void record(std::string name,const AircraftSlot&,int target=-1,int part=-1,double value=0,
                Weapon weapon=Weapon::none,std::optional<Geo> point={},double fraction=0.);
    void assign(int id, Intent intent, double duration=20.);
    bool terrain_masked(Geo a,Geo b) const;
    bool visible_from(int slot,Geo target) const;
    FlightSurface store_surface(Geo start,Vec path,double at,double seconds);
private:
    void stir_air();
    double wake_clock_=0.; // also runs inside a divided step
    std::optional<Geo> wake_anchor_;
    std::vector<WingWake::Piece> wake_pieces_;
    const std::string root_;
    Scenery scenery_;
    std::vector<StormCell> charge_;
    double storm_clock_=0.;
    unsigned flash_id_=0;
    void weather_step();
    std::vector<SkinCell> obstacles_;
    std::vector<unsigned char> encounters_;
    struct Button {int slot;std::string key;double value,fraction;};
    std::vector<Button> buttons_;
    double input_phase_=0.;
    void advance_interval(FrameJobs<max_frame_workers>* jobs,bool last);
    void static_contact(AircraftSlot&,FrameWorkers*);
    std::vector<int> near_;
    bool meets_fitting(const AircraftSlot&,double seconds);
    void fitting_contact(AircraftSlot&,FrameWorkers*);
    Fitting::Surroundings surroundings();
    void hasten_fittings();
    void strike_fittings(Debris&,Motion&);
    void update_fittings();
    struct LoadStep {
        FlightState previous;
        std::array<double,part_count> fires;
        double contact_work;
        bool masks,failed,loose;
    };
    std::vector<LoadStep> pending_;
    void advance_actor(AircraftSlot&,const LoadStep&);
    void airframe_step(bool interacting,FrameJobs<max_frame_workers>* jobs=nullptr);
    void examine_ground(AircraftSlot&, const FlightState& before);
    void update_debris(unsigned previous_serial);
    void finish_wreck(AircraftSlot&,double fraction);
    void update_wreckage(unsigned previous_serial);
    void separate(AircraftSlot&,double fraction=0.);
    void separate_stores(AircraftSlot&,double fraction);
    void fracture_store(AircraftSlot&,int,Geo center,Vec velocity,Vec attitude,double fraction);
    void trigger_escape(AircraftSlot&,bool held=false);
    void advance_escape(AircraftSlot&);
    void sense(AircraftSlot&);
    void decide(AircraftSlot&);
    void avionics(AircraftSlot&);
    void fire(AircraftSlot&);
    void fly_object(Effector&,double dt,bool preview=false);
    void store_crossings(std::vector<std::vector<SkinCell>>& posed);
    void update_objects();
    void update_objectives();
    void contact(AircraftSlot& a,AircraftSlot& b,FrameWorkers*);
};

// A single ordered view for the native instance buffer and the metadata
// used by the inspector. Empty burn sites remain entries of length zero.
struct FragmentView {
    struct Range {size_t index;Vec shift;int count;};
    static constexpr int limit=24576;
    std::vector<Range> ranges;
    int count=0,slot=-1,tick=-1;
    void collect(const World& world,int seat,bool director=false);
    int copy(const World& world,float* buffer,int capacity)const;
};
} // namespace aircombat
