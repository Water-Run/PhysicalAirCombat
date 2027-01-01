// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <aircombat/flight_controls.hpp>
#include <aircombat/inlet.hpp>
#include <aircombat/controls.hpp>
#include <aircombat/dynamics.hpp>
#include <aircombat/high_lift.hpp>
#include <aircombat/wing_feed.hpp>
#include <vector>

namespace aircombat {
inline constexpr double military_detent=.84;

inline constexpr double fuel_density_kg_m3=790.;
inline constexpr double delivery_velocity_mps=4.1; // representative velocity at rated flow
double design_fuel_flow(const EngineFit&);
inline double delivery_section(const EngineFit& engine){
    return design_fuel_flow(engine)/(fuel_density_kg_m3*delivery_velocity_mps);
}
// Equivalent pump flow, tube area and inventory use the same size fit.
constexpr double rated_pump_l_s=1.08; // one circuit at scale 1, fitted
inline double hydraulic_scale(const Airframe& spec){
    return std::clamp(std::sqrt(spec.area_m2/38.),.45,3.8);
}
double tank_level_at(Vec pull,Vec half,Vec point);
double surface_coordinate(Vec down,Vec half,double fill);
// Joined body cells use aircraft x/y and longitudinal distance from the
// cell's own frame. The wet side satisfies dot(down, point) >= this level.
double body_fuel_level(std::span<const FuelCell> cells,Vec down,double fill);
double body_fuel_fraction(std::span<const FuelCell> cells,Vec down,double level);

enum class EngineStage { off, cranking, ignition, running, winddown, failed };
enum class Inhibit { none, power, idle, fuel, damaged, timeout, waiting };
enum class GearLock { none, wheels, speed, pressure, broken };

// One opening in the simulated wet wall, relative to the installed tank.
// The liquid surface moves independently of this fixed material coordinate.
struct TankAperture {
    int tank;
    Vec offset;
    double area_m2;
    // A baffled wing bay has its own local level and exit location.
    // Empty extents retain the original single-cell model.
    Vec bay_center{},bay_half{};
    // Index into the actual hull or trim wall table. Older joined cells
    // use -1 and have a common liquid surface.
    bool connected=false;
    int chamber=-1;
    int wing_bay=-1; // index in the installed spar bays, including centre-tank roots
    int panel=-1; // index of the actual baffled wet panel
    int side=-1;
};

struct EngineConnection {
    double control=1.,delivery=1.,opening_m2=0.;
    Vec outlet{};
    int carrier=-1;
};

struct DamageEffects {
    std::array<EngineConnection,max_engines> engine_connection{};
    AeroCondition aero{};
    std::array<double,max_engines> engine_health{1,1,1,1,1,1,1,1,1,1};
    std::array<double,3> fuel_path{1,1,1};
    // Generators are separate machines. Only their downstream buses are paired.
    std::array<double,max_engines> generator_health{1,1,1,1,1,1,1,1,1,1};
    double distribution=1.,battery_health=1.,radar_health=1.,infrared_health=1.;
    std::array<double,3> battery_path{1.,1.,1.};
    std::array<double,32> transfer_health=[]{
        std::array<double,32> health{};health.fill(1.);return health;
    }();
    std::array<double,2> hydro_health{1,1};
    std::array<double,2> hydraulic_opening_m2{};
    std::array<double,3> leak_kg_s{};
    std::vector<TankAperture> apertures;
    bool bus_short = false, gear_fault = false;
    double roll_jam = 0, pitch_jam = 0;
};

struct Commands {
    PilotInput stick{};
    bool battery = false;
    std::array<bool,max_engines> run{};
    bool parking = true, gear_down = true, assist = true;
    bool limit_g = false;
    // Keyboard/mouse response law. Zero keeps the independent AI and
    // autopilot controller, direct input is distinguished by assist=false.
    int augmentation_law=0;
    double nz_rate=0.;
    double nz_gain=0.; // change of load factor within this step
    // The roll demand comes from a loop that already holds a bank of its own.
    bool steering=false;
    double max_g = 9., min_g = -3.;
    double brake = 0, flaps = 0, speed_brake = 0;
    double elevator_trim = 0, aileron_trim = 0, rudder_trim = 0;
    std::array<double,2> pedal{};
    bool runup = false;
    bool overrule = false;     // pull harder, or push through a stop
    bool augmentation = true;  // switch of the dampers or the CAS
    bool bare = false;         // test bench: the stick moves the valves itself
    bool afloat = false;       // the hull touches water, measured by its immersion
    bool ventilation = true;
    bool radar_load=false,light_load=false,infrared_load=false;
    bool landing_selection=false,taxi_selection=false;
    double glazing_amps=0.;
    std::array<double,2> stores_kg{};
    // A split throttle reduces one engine without moving the main lever.
    double split = 0;
};

struct Powerplant {
    EngineStage stage = EngineStage::off;
    Inhibit blocked = Inhibit::none;
    double time = 0;
    double augmentation = 0;
    double lever = 0; // individual throttle handle before engine limits
    double metering=0.,line_loss_kg_s=0.;
};

struct BodyBay {
    std::string_view name;
    int first,count,source;
    unsigned outlets,rank;
    Vec inlet,alternate;
    double radius_m;
    int screen_count()const{
        if((inlet-alternate).squared()<=1.e-12)return 1;
        return inlet.x!=alternate.x && inlet.z!=alternate.z?4:2;
    }
    Vec screen(int i)const{
        auto p=i%2?alternate:inlet;
        if(i>=2)p.x=-p.x;
        return p;
    }
};
struct BodyPlan {
    std::string_view id;
    int first,count,accumulator;
    double volume_m3,precharge_pa,air_bore_m,aft_margin_kg;
    std::array<int,2> wing_inlet{-1,-1}; // left / right storage destinations
    double combined_kg_s{};
    bool proportioned()const{return wing_inlet[0]>=0;}
    std::span<const BodyBay> bays()const;
    int zone(int wall)const;
};
const BodyPlan* body_plan(std::string_view id);

struct CellCharge {
    Vec center{};
    double kg{},capacity_kg{},volume_m3{},level_kg{};
    double last_loss_kg{},transfer_kg_s{};
    unsigned outlets{};
    double valve_m3{};
    Vec sampled_down{};
    double immersion{},available_kg{};
    // Both are parts of kg. Liquid already behind a check valve is
    // unavailable to a wall opening, transfer pump or another inlet.
    double column_kg{},column_capacity_kg{},stored_kg{};
    double pump_kg_s{},outlet_kg_s{};
    std::array<double,4> port_wet{},low{},high{};
    double mobile_kg()const{return std::max(0.,kg-column_kg-stored_kg);}
    double mobile_fraction()const{
        return volume_m3>0.?std::clamp(mobile_kg()/(fuel_density_kg_m3*volume_m3),0.,1.):0.;
    }
    double fill() const {return capacity_kg>0.?std::clamp(kg/capacity_kg,0.,1.):0.;}
    double wet_fraction() const {return volume_m3>0.?std::clamp(kg/(fuel_density_kg_m3*volume_m3),0.,1.):0.;}
};
struct BodySupply {
    const BodyPlan* plan{};
    Vec relaxed{0.,-1.,0.};
    bool primed=false,pack_low=false;
    double rated_kg_s{},column_kg{},capacity_kg{},unassigned_kg{},credit_kg{};
    double accumulator_kg{},gas_pa{},gas_charge_pa{},flow_kg_s{},dry_s{};
    double available_kg{},line_draw_kg{},air_in_kg_s{},standby_kg_s{};
    double seconds{},ambient_pa=101325.;
    double hydraulic{},transfer_drive{};
    std::array<double,2> received_kg{},metered_kg{}; // positive into fuselage
    std::array<Vec,2> wing_station{},body_station{};
    double gas_pressure(double stored_kg)const;
};

struct TankFeed {
    double last_loss_kg=0.;
    Vec apparent{0.,-1.,0.};
    double last_kg=-1.,collector=0.,wet=0.,pressure=0.;
    double vent_m2=0.,outflow_kg_s=0.;
    Vec exit_point{};
    std::array<double,2> ports{};
    bool open=false;
    WingFeed wing;
    BodySupply body;
    // The forward, aft, saddle, trim and wing-root compartments are
    // subdivisions of a JSBSim circuit. They never add mass to it.
    std::vector<CellCharge> charges;
    FuelTanks::FeedSequence sequence{};
    double early_capacity{};
    void inventory(const FuelTanks&,double capacity,double fuel);
    void settle(double fuel);
    Vec moment()const;
    void boost(double pump,double pneumatic,double demand,double ambient,double path=1.);
    void settle_outlets(double debit);
    void refresh_body();
    Vec transfer(const FuelTanks&,double rate,std::span<const double> health={});
    double at_collector(double fallback) const;
};
struct InletHeat {
    double pending_j=0.,received_j=0.,rise_k=0.,uneven=0.;
    void advance(double flow,double ambient_k,double seconds);
};
struct Inlet {
    // A row of auxiliary doors: passive spring hinges which duct pressure opens.
    struct Hinges {
        double suction=0.; // pressure deficit beside the doors, share of the outside pressure
        std::array<double,5> angle{},rate{};
        void step(const intake::Doors&,double outside_pa,double duct,double freedom);
    };
    double ramp=0.,depression=0.,delivery=1.;
    std::array<double,5> angle{},rate{};
    double valve=0.,bleed_kg_s=0.,jet_speed_mps=0.,bleed_pa=0.;
    // Compressor-face total pressure over free stream, and the same ratio in
    // the nominal state on which the engine map stands.
    double recovery=1.,nominal=1.;
    double distortion=0.; // NASA CR-144866 fan distortion factor
    double exhaust_rise=0.,exhaust_distortion=0.;
    double margin=1.;     // share of the tolerated distortion still unused
    double surge=0.;      // 1 while the compressor flow has broken down
    bool stalled=false;
    Hinges rated;         // the same doors in the nominal state
    double throat_kg_s=0.,door_kg_s=0.; // air through the main passage and the auxiliary doors
    double filling=0.;    // flow through the throat over its choked flow
    double share=.5;      // part of the engine flow through this one of two joined passages
    // rated is the scheduled pose. With two passages to one engine, other is
    // the right one and side is 0.
    void breathe(const intake::Fit&,const FlightState&,int side,const intake::Pose& pose,const intake::Pose& rated_pose,
                 Powerplant&,EngineCommand&,const intake::Doors* =nullptr,double door_freedom=1.,Inlet* other=nullptr);
    // MiG-29A: hydraulic ramps, the shutter against debris and five louvres.
    void shuttered(const FlightState&,int side,double gear,double hydraulic,double health,Powerplant&,EngineCommand&);
    // Su-15TM: one vertical ramp and one auxiliary door on each side.
    void side_ramp(const FlightState&,int side,double hydraulic,double health,Powerplant&,EngineCommand&);
    void powered_flap(const FlightState&,const EngineFit::Core&,int side,
                      double pressure,double health,double flaps,EngineCommand&);
};

// Voltages, currents, pressures and inventories describe the last
// sample. Power and flow rates are means over the whole published step.
// The electrical boundary is the regulated generator terminal. Hydraulic
// pressure is a fraction of regulator pressure, flows are in L/s.
struct ElectricalBalance {
    double source_v{}, battery_a{}, fault_a{}; // battery positive on discharge
    double stored_j{}, generator_w{}, load_w{};
    double cell_heat_w{}, feeder_heat_w{}, fault_heat_w{};
};
struct BatteryState {
    double capacity_ah{},charge{},current_a{},stored_j{},heat_w{};
    BatteryService service=BatteryService::main;
};
struct HydraulicBalance {
    std::array<double,2> stored_j{}, pump_w{}, actuator_w{}, return_w{};
    std::array<double,2> actuator_l_s{}, return_l_s{}, unmet_l_s{};
    // Inventory includes the charged accumulator. External loss is a subset
    // of the legacy return + bypass channel, not an additional load.
    std::array<double,2> inventory_l{}, opening_m2{}, leak_l_s{}, leak_w{};
};

struct SystemsState {
    std::array<Inlet,2> intake{};
    std::array<InletHeat,max_engines> exhaust{};
    double lamp_angle{},lamp_amps{};
    std::array<TankFeed,3> tanks{};
    std::array<double,max_engines> feed{};
    std::array<double,2> generator_load{};
    std::array<double,3> service_loss_kg_s{};
    std::array<double,max_engines> generator_current{},generator_drive{};
    std::array<BatteryState,3> batteries{};
    double bus_current=0.;
    Actuators controls{};
    std::array<Powerplant,max_engines> engines{};
    std::array<double,2> hydraulic{};
    std::array<double,2> reserve_l{}, pump_l_s{}, outlet_l_s{};
    ElectricalBalance electrical{};
    HydraulicBalance hydraulics{};
    unsigned supply_samples=1;
    double bus_volts = 0;
    double surge_heat_j=0.;
    double charge = 1;
    double trim = 0;
    // Positive pitch trim lowers the stabilizer leading edge. The servo
    // position survives a power loss. The full manual setting is worth this
    // share of the elevator. Both coefficients are model fits.
    static constexpr double stabilizer_gain=.38,elevator_power=.291;
    double trim_incidence=0.,trim_motor_a=0.;
    Vec manual_trim{},trim_hat{}; // manual setting and spring-loaded switch deflection
    Vec column{}; // equivalent roll, pitch and pedal deflection after manual trim
    GearLock gear_lock = GearLock::none;
    double gear_selected = 1, gear_least = 1; // selector valve, highest leg
    // The aircraft's own control path, apart from any help for the keyboard.
    struct ControlReport {
        ControlColumn column{};
        bool computing=false;   // a CAS or fly-by-wire law is in the loop
        bool dead=false;        // fly-by-wire without electrical power
        bool overruled=false;   // the pilot is past a stop, a pusher or the usual pull
        double most_g=0.;       // load limit of the computer in force, zero for none
        double roll_rate=0.;    // rad/s for the whole stick, zero when it moves the surfaces
        bool degraded=false;    // a computer of this kind has gone over to direct law
    } control_path{};
    bool powered = false;
    bool generator = false;
    bool stall = false;
    bool over_g = false;
    bool low_fuel = false;
};

class Systems {
public:
    explicit Systems(const Start& start);
    const Actuators& update(const FlightState& s, const Commands& in, const DamageEffects& damage = {});
    const SystemsState& state() const noexcept { return state_; }
    // Settle the authoritative measured debit, including wall and delivery
    // losses, before damage, display or recording read the new inventory.
    void settle_fuel(FlightState&,Dynamics* live=nullptr);
    void receive_surge(double joules);
    void ingest(int engine,double joules);
    // Isolated maintenance rig only. Never inferred from ground contact,
    // electrical power or an engine stopping in flight.
    void connect_service_cart(bool connected){service_cart_=connected;}
    // leg_rate stands for gear travel per second when no leg is simulated.
    void actuator_flow(double litres_per_s,double leg_rate=-1.) {
        actuator_flow_=litres_per_s;
        if(leg_rate>=0.)leg_flow_=1.9*hydraulic_scale(spec_)*leg_rate;
    }
    // Position of the lowest and the highest leg, oil taken by all jacks
    // (L/s) and whether a leg is held by its load at full pressure.
    void report_legs(double lowest,double highest,double litres_per_s,bool stalled){
        state_.controls.gear=lowest;
        state_.gear_least=highest;
        leg_flow_=litres_per_s;
        if(stalled && state_.gear_lock==GearLock::none)state_.gear_lock=GearLock::speed;
    }
    static constexpr double uplock_pressure=.14; // share of full supply, fitted
    double gear_pressure() const noexcept;
    static Commands initial(const Start& start);
    void retire(){state_=SystemsState{};state_.charge=0.;state_.controls.gear=0.;}
    // Passive integration over a subdivided step. Never feed an averaged
    // bus voltage, pressure or stored energy back into the next solve.
    struct StepMeter {
        struct Circuit {
            double pump_j{},actuator_j{},return_j{};
            double pumped_l{},actuator_l{},return_l{},unmet_l{},leaked_l{},leaked_j{};
        };
        std::array<Circuit,2> circuits{};
        std::array<double,3> service_kg{};
        std::array<double,max_engines> spray_kg{};
        double seconds{},generator_j{},load_j{},cell_heat_j{},feeder_heat_j{},fault_heat_j{};
        unsigned samples=0;
        void collect(const SystemsState&,double dt);
        void publish(Systems&)const;
    };
    void report_flow(int tank,double port,double total){
        state_.tanks.at(tank).outflow_kg_s=port;
        state_.controls.leak_kg_s.at(tank)=total;
    }
    void credit_transfer(int tank,double kg){
        auto& t=state_.tanks.at(tank);
        // The transfer is not negative engine consumption: keep the
        // collector's next balance referenced to the enlarged inventory.
        if(t.last_kg>=0.)t.last_kg+=kg;
        if(t.wing.plan)t.wing.credit_kg+=kg;
        if(t.body.plan)t.body.credit_kg+=kg;
    }
    void clamp_tank(int tank,double kg){
        if(tank<0 || tank>=3)return;
        auto& t=state_.tanks[tank];
        if(tank==2)state_.controls.fuel_shift={};
        if(kg<=1.e-6){t={};t.last_kg=0.;return;}
        if(!t.charges.empty())t.settle(kg);
        if(t.wing.plan)t.wing.settle(kg);
        t.collector=std::min(t.collector,kg);
        if(t.last_kg>kg)t.last_kg=kg;
    }

private:
    void fuel_network(const FlightState&,const Commands&,const DamageEffects&);
    void replenish(FlightState&,Dynamics*);
    void empty_pack(FlightState&,Dynamics*);
    void engine(int index, const FlightState&, const Commands&, const DamageEffects&, bool starter_busy);
    void surfaces(const FlightState&, const Commands&, const DamageEffects&);
    const Airframe& spec_;
    std::array<double,max_engines> delivery_area_{};
    const TailTrim tail_;
    std::array<const Installation*,max_engines> generators_{};
    int generator_count_=0;
    SystemsState state_;
    double pitch_integral_ = 0;
    ControlKit kit_{};
    double gain_=10.; // load in g from the whole travel of the pitch surface
    double frame_clock_=0.,grip_=0.,demand_=0.;
    double wish_=0.,held_grip_=0.; // what those two followed a step ago
    std::array<double,3> held_{}; // last output of the flight computer
    LateralControl lateral_;
    bool lateral_started_=false;
    double rudder_compensation_ = 0;
    double roll_hold_ = 0;
    bool pedal_coupling_=false;
    bool service_cart_=false;
    double actuator_flow_=-1.,leg_flow_=-1.,brake_flow_=0.,last_gear_=0.,last_brake_=0.;
    std::array<double,3> last_axes_{};
    void hydraulics(const DamageEffects&,std::array<double,2> rpm);
    void electrical(const Commands&,const DamageEffects&,double capacity_a,bool starter);
};

} // namespace aircombat
