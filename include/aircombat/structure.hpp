// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <numbers>

#include <aircombat/ailerons.hpp>
#include <aircombat/flex.hpp>
#include <aircombat/high_lift.hpp>
#include <aircombat/hull.hpp>
#include <aircombat/atmosphere.hpp>
#include <aircombat/math.hpp>
#include <aircombat/spoilers.hpp>
#include <aircombat/systems.hpp>
#include <array>
#include <cstdint>
#include <memory>
#include <vector>

namespace aircombat {
struct Floor;
struct Motion;
struct Patch;
struct SkinCell;

// IDs are also the attachment points on the renderer. Additional engines are
// interleaved left/right, matching each AI propulsion file.
enum Part {
    Keel, Nose, Tail, RootL, RootR, WingL, WingR, MotorL, MotorR,
    StabL, StabR, FinL, FinR, NoseGear, GearL, GearR, ExtraMotor,
    Pylon0=ExtraMotor+max_engines-2, Pylon1, Pylon2, Pylon3, Pylon4, Pylon5, Pylon6, Pylon7,
    Pylon8, Pylon9, Pylon10, AuxGear0, AuxGear1, AuxGear2, AuxGear3, part_count
};
static_assert(AuxGear0-Pylon0==max_stations && part_count-AuxGear0==max_legs-3);
constexpr bool pylon(int part){return part>=Pylon0 && part<AuxGear0;}
constexpr bool engine(int part){return part==MotorL || part==MotorR || (part>=ExtraMotor && part<Pylon0);}
constexpr int gear_part(int index){return index<3?NoseGear+index:AuxGear0+index-3;}
constexpr int gear_index(int id){
    return id>=NoseGear && id<=GearR?id-NoseGear:id>=AuxGear0 && id<part_count?3+id-AuxGear0:-1;
}
constexpr bool gear_part_id(int id){return gear_index(id)>=0;}
// Rows 32..60 carry the wing grid, loads and thermal overlays. Preserve
// all existing row IDs, including tapes. A seventh leg shares station 7's
// row on transports with no such rail. Structure::station guards the pair.
constexpr int material_row(int id){return id==AuxGear3?Pylon7:id<32?id:id<AuxGear0?id+29:id+26;}

constexpr int engine_part(int i) { return i<2 ? MotorL+i : ExtraMotor+i-2; }

struct SectionMaterial {
    double density,young,yield,ductility; // SI, terminal plastic strain
    // Stress intensity in Pa m^.5 at which a through crack in sheet runs.
    double toughness=0.;
    double work_strain()const{return yield*.5/young+ductility;}
    double specific_work()const{return work_strain()*yield/density;}
    // Simply supported rectangular sheet, uniaxial compression. The sheet is
    // the skin alone; the framed share of the gauge stands on it as
    // stringers, which keep carrying load after the skin has buckled.
    double effective_width(Planform::Support panel) const {
        if(panel.width<=0. || panel.gauge<=0.)return 1.;
        const double ratio=panel.gauge*(1.-panel.framed)/panel.width;
        constexpr double nu=.33, pi=std::numbers::pi;
        const double elastic=4.*pi*pi*young*ratio*ratio/(12.*(1.-nu*nu));
        return std::lerp(std::sqrt(saturate(elastic/yield)),1.,panel.framed);
    }
};
SectionMaterial section_material(const Airframe&,int);

struct Compaction {
    double plateau_pa=0.,dense_pa=0.,stroke_fraction=0.;
};

struct ContactSample {
    int part;
    Vec point, impulse; // Body axes at the actual surface
    double work, opening; // J and newly lost sheet area (m²)
    double travel_m=0.; // Distinct material path in the collision grid.
    int store_band=-1;
    double arrival_s=0.; // Propagation within one resolved material pass.
    int sector=-1; // Projected angular receipt. Direct material contacts stay unbinned.
    double heat_j=0.; // Additional energy delivered to an existing material edge.
    bool outward=false; // Fragment reached a free face from inside the volume.
};
// A finite mass of virtual samples in the exercise. Its footprint is
// taken from the displayed module. A zero inventory is the legacy
// isolated pressure test which supplies work directly at the samples.
struct BurstMedium {
    double kg=0.,area_m2=0.,density=0.;
    // Translation in the receiver's frame, independent of radial motion.
    Vec drift{};
    bool discrete=false;
    double thermal_j=0.;
};
// Relative angular weighting of the finite game samples. A belt of
// fragments does not create a connected rod ring.
enum class Spread { uniform, annular, focused, rods, continuous };
// Arrival is measured from the release of the samples, independent
// of the approach time and of their eventual departure or exhaustion.
struct TransferWindow {
    double first_s=-1.,last_s=-1.;
    void include(double seconds){
        if(first_s<0. || seconds<first_s)first_s=seconds;
        if(seconds>last_s)last_s=seconds;
    }
};
struct BurstWork {
    TransferWindow transfer{};
    std::vector<ContactSample> samples;
    double work=0.;
    unsigned contacts=0;
    std::array<double,32> arc{};
    // Side-view histogram for the reader. Derived from the game samples.
    std::array<double,32> incident_j{},absorbed_j{},air_j{},escaped_j{};
    std::array<double,32> arc_s{};
    double air_work=0.,escaped=0.,mass=0.,entrained=0.,last_s=0.,heat_j=0.;
    Vec emitted_momentum{};
    Vec first_axis{};
    Vec impulse{},moment{};
};

// A passive measurement of the release of bending energy at a joint.
// It changes neither the mechanical work budget nor the departing velocity.
struct JointPulse {
    double frequency=0.,joules=0.,loss=0.;
    static JointPulse measure(double stiffness,double mass,double force,double damping){
        if(stiffness<=0. || mass<=0. || force<=0.)return {};
        const double natural=std::sqrt(stiffness/mass);
        const double zeta=std::clamp(damping,.003,.5);
        return {natural*std::sqrt(1.-zeta*zeta)/(2.*std::numbers::pi),
                .5*force*force/stiffness,natural*zeta};
    }
};
inline constexpr double jet_fuel_heat_j_kg=42.8e6;
// One control volume per wet location. The same mass balance follows
// a tank into a loose piece or a packet of smaller fragments.
struct FuelSpray {
    double mist=0.,heat=0.,fire=0.,scorch_m2=0.;
    // Released mass is already absent from the tank. Integrate dispersion
    // and oxidation separately so the renderer never spends it twice.
    double mist_kg=0.,vented_kg=0.,burned_kg=0.,burn_kg_s=0.,flash_kg=0.;
    double hot_products_kg=0.,lightoff_kg=0.,runoff_kg=0.,vent_area=0.;
    // Optical heat-release envelope [W], including the cooling part of
    // the same combustion energy. It never supplies a second ignition.
    double plume_w=0.;
    // A transfer receipt within vented_kg. Excludes liquid runoff, water
    // wash and already oxidised fuel. Consume at most once per substep.
    double expelled_kg=0.;
    double discharge(){const double kg=expelled_kg;expelled_kg=0.;return kg;}
    void react(double pressure_ratio,double density,double speed,double opening,double surface);
    void immerse(double fraction,double seconds);
    FuelSpray take(double fraction);
};

// Hardened strength at terminal strain over yield. A fitted bilinear curve.
inline constexpr double rupture_ratio=1.15;

// One exposed patch for the current footprint on a member. Heat which
// leaves this control volume remains in the loss ledger after cooling.
struct ExhaustPatch {
    Vec center{};
    double area=0.,stored_j=0.,received_j=0.,lost_j=0.,char_m2=0.;
    double rise(double density)const;
    void cool(double density,double speed,double air_density,double seconds);
    void absorb(Vec site,double footprint,double joules,double density);
};
struct PartState : FuelSpray {
    ExhaustPatch exhaust{};
    Vec center{}, half{};
    int parent=-1;
    double mass=0;
    double payload=0, load_factor=0, payload_drag_m2=-1., lug_area_m2=0.;
    Vec applied_load{},payload_half{};
    double payload_center_z=0.; // envelope centre measured from the rack datum
    Vec air_force{},air_moment{},incident{};
    // Load asked of the weakest section over its yield load, as an elastic
    // trial. It may exceed anything the metal could carry.
    double reference_area=0.,bending_ratio=0.;
    // Load carried over yield: by the part as a whole, up to rupture_ratio,
    // and by the ties alone, which slip at 1.
    double stress=0, tie_stress=0, fatigue=0, mount=1;
    Vec breach{};
    double local_work=0.;
    double frame_shear_j=0.; // cumulative share of contact work in pierced bulkheads
    double rub_heat_j=0.,rub_work_j=0.,wear_m3=0.;
    double residual_strain=0.,opened_m2=0.;
    double plastic_loss=0.; // Mass-weighted part of the surviving stock already yielded
    bool breached=false,contained=false,internal_engine=false;
    // Fitted sectional displacements of the forward and aft lattice rings.
    std::array<Vec,8> delta{};
    bool active=false, detached=false, bent=false;
    double integrity() const {return !active ? 1. : detached ? 0. : saturate((1.-fatigue)*mount);}
    double distance(Vec point) const;
};

struct Impact {
    Vec point, direction;
    double severity;   // nominal game impulse, not explosive performance
    bool fire=false;
    double footprint=0.; // distributed proof load, 0 for point contact
};

// A group of structural ties on one fastener location. Material-space
// anchors are measured before the carrier leaves the main body.
struct Fastener {
    Vec anchor{};
    double stiffness=0.,limit=0.,stroke=0.;
    int tile=-1; // material under the fitting on a released cluster
    Vec set{};   // stretch that yielding has made permanent, in the axes of the support
};

struct Separation {
    int part;
    Vec offset, impulse, spin;
    double mass;
    JointPulse release{};
    std::vector<Fastener> retained{};
    int island=-1; // first SkinLoss in the same transfer, or the whole parent
};

struct Physiology {
    double blackout=0, redout=0, reserve=1;
    bool incapacitated=false,dead=false;
    // Persistent injury and breathing debt are independent of the
    // optional transient visual/acceleration response.
    double injury=0.,hypoxia=0.,shock=0.;
    // Off, the body takes no harm. Load factor still acts through tolerance,
    // and an occupant is still lost with the cabin around the seat.
    bool vulnerable=true;
    Vec slip{};
    double authority()const;
    int condition()const;
    void trauma(double work_per_kg);
    // A change of the speed of the seat, and the load factor that goes with it.
    void jolt(Vec change,double nz);
    void wound(double joules);
    void exposure_step(double obstruction,double heat);
    double tolerance=1.,peak_positive=1.,peak_negative=1.,current=1.,exposure=0.;
    void update(double nz);
};

inline constexpr int ring_count=6;
inline constexpr int section_count=2*(ring_count-1);
inline constexpr int depth_cells=12;
inline constexpr int span_cells=section_count*5;
inline constexpr int patch_count=span_cells*depth_cells;

// Label surviving material through shared faces, never diagonal
// neighbours. On a wing the span index is continuous across mesh seams.
template<int width,int height,int depth=1>
std::array<int,width*height*depth> components(const std::array<bool,width*height*depth>& present){
    constexpr int slab=width*height,count=slab*depth;
    std::array<int,count> label{},queue{};
    label.fill(-1);
    for(int start=0;start<count;++start){
        if(!present[start] || label[start]>=0)continue;
        int tail=0;
        const auto add=[&](int tile){
            if(label[tile]<0 && present[tile]){
                label[tile]=start;
                queue[tail++]=tile;
            }
        };
        add(start);
        for(int head=0;head<tail;++head){
            const int tile=queue[head];
            if(tile%width)add(tile-1);
            if(tile%width<width-1)add(tile+1);
            if(tile%slab>=width)add(tile-width);
            if(tile%slab<slab-width)add(tile+width);
            if constexpr(depth>1){
                if(tile>=slab)add(tile-slab);
                if(tile+slab<count)add(tile+slab);
            }
        }
    }
    return label;
}

struct SkinLoss {
    int part;
    Vec center,half;
    double mass,work;
    Vec impulse{}; // relative momentum, paired with carrier recoil
    int island=-1, tile=-1;
    double capacity=0.; // remaining plastic work for a connected sheet
};

struct WingEdge {
    Vec front{},rear{};       // world-independent offsets in material frame
    double skin=1.,hinge=1.;  // remaining local load paths
};

struct Hinge {
    double angle=0.,rate=0.,moment=0.,torque=0.,pressure=0.,power=0.;
    bool jammed=false;
    double asked=0.; // demand at the end of the step before
    bool driven=false;
    void drive(double demand,double stop,double max_rate,double inertia,double capacity,
               double pressure,double integrity,double restoring,double flow_angle);
};

struct SpanLoad {
    double area=0., span=0., fraction=1., incidence=0., attached=1.;
    double normal=0., drag=0., moment=0., twist=0., velocity=0.;
    Vec point{}, airflow{};
    double previous=0.;
    bool valid=false;
};

struct LiftingSurface {
    std::array<WingEdge,section_count+1> edge{};
    std::array<SpanLoad,section_count> strip{};
    Hinge flap,aileron,slat,elevator,rudder;
    std::array<Hinge,AileronSet::most-1> inner_aileron{}; // the others from the root, aileron is the last one
    std::array<double,2> aileron_torque{};        // drives within and beyond the seam
    std::array<Hinge,SpoilerSet::most> spoiler{}; // from the root outwards, raised positive
    std::array<double,2> panel_torque{};          // drives of the panels within and beyond the seam
    std::array<double,section_count> panel_drag{};// square metres at unit dynamic pressure
    double fraction=1.,normal=0.,drag=0.,moment=0.,control=1.;
    double actuator_watts=0.;
    // Chordwise damage is stored in material space, independent of pose.
    std::array<float,patch_count> damage{};
    std::array<bool,span_cells> frame_lost{};
    std::array<double,section_count> area_loss{},trailing_loss{},leading_loss{};
    bool pierced=false;
    unsigned revision=0;
    bool hole(int row,int column)const{return damage.at(row*depth_cells+column)>=1.f;}
    // Conforming interpolation used for attachment points, obstacles and
    // GPU verification. No separate rigid hinge for an entire bent wing.
    Vec offset(const Planform&,Vec) const;
};

// 12 longitudinal cuts by 4 x 4 transverse samples in each carrier's
// unstressed material frame. Wing skins use their conformal rib grid.
struct MaterialGrid {
    static constexpr int length=12,across=4,size=length*across*across;
    std::array<float,size> strain{};
    int lost=0;
    bool changed=false;
    static int axis(Vec h){return h.x>h.y && h.x>h.z?0:h.y>h.z?1:2;}
    static Vec oriented(int axis,double a,double b,double c){
        return axis==0?Vec{a,b,c}:axis==1?Vec{c,a,b}:Vec{b,c,a};
    }
    static int index(int a,int b,int c){return 16*a+4*b+c;}
    static Vec point(const PartState&,double a,double b,double c);
    static int at(const PartState&,Vec p);
};

// Fitted pressure tube in material coordinates. The aircraft model does
// not encode OEM routes. Dimensions are bore radius and wall thickness (m).
struct HydraulicRun {
    int circuit,carrier;
    Vec start,end;
    double radius,wall;
    double section()const{return std::numbers::pi*radius*radius;}
};

// Electrical/mechanical command run and delivery hose do not share the
// same route. Stations are in the dry, undeformed material frame.
struct EngineRun {
    int engine,carrier;
    bool fuel;
    Vec start,end;
    double radius,wall;
    double section()const{return std::numbers::pi*radius*radius;}
};

struct InstalledUnit {
    const Installation* fit;
    double health=1.,exposure=0.,threshold=1.;
    std::array<double,4> fasteners{1.,1.,1.,1.};
    double attachment()const{
        return .25*(fasteners[0]+fasteners[1]+fasteners[2]+fasteners[3]);
    }
};

// Internal load of the fuselage at one cut: the resultant of everything that
// acts on the material ahead of it, inertia included. Moments are about the
// centreline of the hull at the cut. Right, up, aft, in N and N m.
struct HullSection {double station=0.;Vec force{},moment{};};
// Running totals in N s, vectors in east, up and south. What the recorded
// forces leave unexplained of the measured change of momentum is a load the
// sections do not know about. The recoil of parts that let go is separate.
struct MomentumAudit {double exchanged=0.,contact=0.;Vec missing{},released{};};

// Box around an engine or its nacelle.
struct EngineBox {Vec center{},half{};bool buried=false;};
EngineBox engine_box(const Airframe& spec,int engine);

class Structure {
public:
    explicit Structure(const Airframe&);
    double blade_tip(int engine,int blade)const{
        return blades_.at(engine).at(blade).tip;
    }
    std::array<double,2> propeller_load(int engine)const;
    Patch blade_ground(Motion& body,const Floor&,const SkinCell&,Vec local,double dt,FlightState&);
    void initialize_trim(double pitch,double stabilizer_rad=0.,double flaps=0.);
    void settle_wings(const FlightState&,Actuators,ElasticAirframe&,double sweep);
    const std::array<PartState,part_count>& parts() const { return parts_; }
    const Airframe& spec() const {return spec_;}
    const HighLiftWing& high_lift()const{return devices_;}
    const SpoilerBank& spoilers()const{return spoilers_;}
    const AileronBank& ailerons()const{return ailerons_;}
    // One roll surface of a wing, counted from the root.
    const Hinge& aileron(int side,int i)const{
        const auto& wing=lifting_.at(side);
        return i==ailerons_.last()?wing.aileron:wing.inner_aileron.at(i);
    }
    // Speed of the roll surfaces of a wing by their size, rad/s.
    double aileron_rate(int side)const;
    // Angles of the edges at a span station. The fixed parts stay at zero.
    double leading_angle(int side,double span)const;
    double trailing_angle(int side,double span)const;
    const PartState& part(int i) const {return parts_.at(i);}
    void hit(int part, Impact impact);
    void station(int index,double kg,Vec envelope={},double drag_m2=-1.,double tank_seat=0.,double center_z=0.);
    Vec station_point(int index) const;
    double rack_setback(int index) const; // from a mount back to its fittings on the spar
    double cowl(int side) const {return intake_.at(side);}
    double brake() const {return speed_brake_;}
    double tail_displacement() const {return tail_displacement_m_;}
    double tail_incidence() const {return tail_incidence_rad_;}
    // Summed contact force and moment for a single solver subdivision.
    // Reaction through one rack within a step, and the speed at which the
    // aircraft still moves on against a rack that is held. For an engine slip
    // is the sum of the forces on it and start the speed of its mounts.
    struct Bearing { Vec force{},moment{}; double slip=0.,start=0.; };
    // `inverse` is the inverse mass of the aircraft felt at the point, 1/kg.
    // `settled` if the whole demand has already changed the motion. The lugs
    // then run out at once the distance in which their own hold would have
    // stopped it.
    double contact_limit(int id,Vec point,Vec demand,Bearing& carried,double inverse,double h,bool settled=false);
    // The same for an engine against the ground, with the speed of approach.
    double mount_limit(int id,Vec point,Vec demand,Bearing& carried,double closing,double h);
    double mount_length(int id)const;
    double mount_strength(int id)const; // N, with its damage and fire
    Vec mount_open(int id)const{return mount_slide_[id].open;}
    double station_strength(int index) const;
    void age(double condition,double consumed,unsigned seed);
    struct Opening { Vec center; double radius; double rim_heat=0.; };
    static constexpr int openings_per_part=14;
    const std::vector<Opening>& openings(int id)const{return openings_.at(id);}
    const std::vector<InstalledUnit>& installed()const{return equipment_;}
    const std::vector<HydraulicRun>& hydraulic_runs()const{return hydraulic_runs_;}
    const std::vector<EngineRun>& engine_runs()const{return engine_runs_;}
    void release_line_fuel(const FlightState&,const SystemsState&,const DamageEffects&);
    void abrade(int part,Vec point,double radius,double wear_j,double heat_j);
    void exhaust_heat(int part,Vec point,double area,double joules);
    void cool_exhaust(double speed,double air_density,double seconds);
    void reliability(unsigned seed,int mode);
    void retire();
    void wet_section(int id,double submerged,double h);
    bool release_equipment(int id,double kg);
    const MaterialGrid& volume(int id)const{return volumes_.at(id);}
    // The ground has pressed the barrel flat up to a plane through each cell,
    // in body axes. Crushed metal does not spring back, so a second landing
    // meets the flattened belly. Moves the point and returns the travel.
    double flatten(int id,int cell,Vec& point)const;
    void press(int id,int cell,Vec normal,double offset);
    void press_slice(int id,int row,Vec normal,double offset,int cell=-1);
    double cycle_damage(int id)const;
    double max_strain(int id)const;
    double integrity() const;
    double section_health(int id) const;
    // The same without the wear of earlier sorties. Worn joints are weaker,
    // but the area they hold in the airflow is not smaller.
    double surface_share(int id) const;
    double soundness() const {return sound_;}
    double detached_mass() const;
    // Apply a local change of momentum. Distribution uses the cell geometry
    // and contact radius, not a damage percentage or an animation timer.
    void strike(int part, Vec point, Vec impulse, double radius);
    void crush(int part,Vec point,Vec impulse,double radius,double work,
               int interval=-1,int panel=-1,int bearing_cell=-1,bool facing=true);
    void warm_edge(const ContactSample&);
    double heat_edge(const ContactSample&,double joules);
    std::vector<SkinLoss> take_skin();
    Vec material_point(int part,Vec) const;
    static constexpr int surface_width=64,surface_height=64;
    void field(float* rgba,const FlightState& state)const;
    double missing(int part)const;
    double residual_work(int part)const;
    Compaction compaction(int part)const;
    // The same for a face pressed along `normal` at a point, body axes.
    Compaction compaction(int part,Vec point,Vec normal)const;
    double collapse_pressure(int part)const{return compaction(part).plateau_pa;}
    double compressive_fraction(int part)const;
    double collapse_work()const;
    void nearby(Vec point,double severity);
    BurstWork rod_slice(Vec origin,Vec axis,double radius,double energy_j,int skip_part=-1);
    BurstWork burst(Vec origin,Vec axis,double radius,double energy_j,double ring_fraction,Vec nearest={},
                    Spread distribution=Spread::uniform);
    BurstWork burst(const std::vector<SkinCell>& skin,Vec origin,Vec axis,double radius,
                    double energy_j,double ring_fraction,Vec nearest,Spread distribution,BurstMedium medium={});
    void breach_fuel(int part,Vec point,double mist,double heat,bool keep_site=false);
    void spill_external(int index,Vec point,double opening,double mass,double mist);
    int leak_carrier(int tank,Vec exit_point) const;
    FuelSpray release_spray(int id){return parts_.at(id).take(1.);}
    double discharge(int id){return parts_.at(id).discharge();}
    int closest(Vec point) const;
    struct AirLoads {
        AirGradient gradient{};
        std::array<Vec,part_count> force{}, moment{};
        std::array<double,max_engines> thrust_n{};
        void add(int part,Vec arm,Vec impulse){
            force[part]+=impulse/fixed_dt;
            moment[part]+=arm.cross(impulse)/fixed_dt;
        }
    };
    void update(const FlightState&, const SystemsState&, const ElasticState&,const AirLoads* residual=nullptr);
    void aerodynamics(const FlightState&, const SystemsState&, const ElasticState&,
                      Actuators&,const AirGradient&,double sweep);
    const LiftingSurface& wing_state(int side) const {return lifting_.at(side);}
    double fin_support(int index)const{
        const auto support=parts_[index].parent;
        const double plate=support==StabL || support==StabR?surface_share(support):1.;
        return surface_share(Tail)*plate*surface_share(index);
    }
    Vec surface_point(int side,Vec point,double hinge,double angle,double flap_section=0.) const;
    const DamageEffects& effects() const {return effects_;}
    const Physiology& pilot() const {return pilot_;}
    Physiology& pilot(){return pilot_;}
    void pilot_limit(double value,bool vulnerable=true){pilot_.tolerance=value;pilot_.vulnerable=vulnerable;}
    std::vector<Separation> take_detached();
    unsigned broken_links() const;
    unsigned node_count() const {return static_cast<unsigned>(nodes_.size());}
    unsigned link_count() const {return static_cast<unsigned>(links_.size());}
    bool lost() const;
    // Intervals of the lattice per second of flight.
    double solve_rate()const{return interval_>0.?1./interval_:0.;}
    // Diagnostics in J: motion of the lattice relative to the airframe, and
    // work done beyond yield in the ties of one part at their yield load.
    double lattice_motion()const;
    double plastic_work(int id)const;
    // Rate of the last solution of the lattice, zero before the first.
    double lattice_hz()const{return interval_>0.?1./interval_:0.;}
    bool transient_load()const{return awake_s_>0. || !fronts_.empty();}
    // Nothing is left to carry a load: every block of the body has gone, or
    // the last few have no sound tie between them. Those are loose chips.
    bool exhausted() const;
    void residual(const FlightState& f, const SystemsState& sys,const AirLoads&,ElasticAirframe* modes=nullptr);
    void water_impulse(int id,Vec point,Vec local);
    // Report an impulse that the rigid body has already received from the
    // ground, water, a building or another aircraft. Body axes, N s.
    void reaction(int part,Vec point,Vec impulse);
    static constexpr int hull_cuts=3*MaterialGrid::length-1;
    const std::array<HullSection,hull_cuts>& hull_sections()const{return hull_cut_;}
    // Contact impulse on each part during the last step.
    const std::array<Vec,part_count>& contact_impulses()const{return contact_seen_;}
    const MomentumAudit& momentum_audit()const{return audit_;}
    // Skin, stringers and strength at the same cuts, and how far each has
    // been stretched there beyond yield, as a share of what tears it.
    const HullShell& hull_shell()const{return *shell_;}
    const HullDesign& hull_form()const{return *form_;}
    // Share of the shell left in a bay. A tear runs around a cut and leaves
    // the bays on both sides of it as they are, so it does not count here.
    double hull_left(int bay)const{
        constexpr int slab=MaterialGrid::across*MaterialGrid::across;
        const auto& grid=volumes_[bay<MaterialGrid::length?Nose:bay<2*MaterialGrid::length?Keel:Tail];
        double stock=0.;
        for(int k=0;k<slab;++k)stock+=1.-double(grid.strain[bay%MaterialGrid::length*slab+k]);
        return stock/slab;
    }
    // Share of the cells of a bay that are there, dented or not. None once the
    // part has come off.
    double hull_kept(int bay)const{
        constexpr int slab=MaterialGrid::across*MaterialGrid::across;
        const int id=bay<MaterialGrid::length?Nose:bay<2*MaterialGrid::length?Keel:Tail;
        if(parts_[id].detached)return 0.;
        int there=0;
        for(int k=0;k<slab;++k)there+=volumes_[id].strain[bay%MaterialGrid::length*slab+k]<1.f;
        return double(there)/slab;
    }
    // Whether the hull still reaches this station, body axes in m.
    bool hull_at(double z)const;
    const std::array<double,hull_cuts>& hull_tears()const{return tear_;}
    void suppress(int engine);
    std::array<double,2> wing_integrity() const;
private:
    struct Node {
        Vec base, pos, previous, velocity, force;
        int part;
        double mass, inv_mass;
        bool connected=true;
        Vec accumulated_load{};
        double utilisation=0.;
    };
    struct Link {
        int a,b,part;
        double nominal, rest, compliance, strength;
        double accumulated=0, plastic=0, fatigue=0;
        bool joint=false,broken=false,releasing=false,yielding=false;
        // A tie can leave the main graph without breaking within a
        // detached structure. Resolved and cleared by connectivity().
        int backing=-1;
        // Shear strain and plastic offset in the rotating material frame.
        Vec tangent{},set{},shear{};
        double transverse=0.;
        // Reaction in N that the reference axes of the lattice cannot
        // carry. It uses part of the section all the same.
        Vec seat{};
        // State kept across a change to a shorter substep: the force in N
        // and the stretch that belonged to it. The few passes of a long
        // substep leave far more stretch than the elastic law gives, which
        // must not turn into stress. The solver adds its own answer to this
        // force while both fade.
        double held=0.,lag=0.;
        Vec grip{},drift{};
        // Multipliers of the interval before, to tell what the tie had
        // stretched beyond its force already.
        double carried=0.;
        Vec slid{};
        double softening()const{return 1.+plastic*8.+fatigue*3.;}
        double capacity(double fire)const{
            return strength*(1.-.79*fire)*std::max(.13,1.-.68*fatigue-1.16*plastic);
        }
        // Radial return of one solver correction to the yield surface.
        // Releasing the excess after the solve instead lets a held load
        // creep at a speed set by the length of the substep.
        void bound(double& dl,Vec& turn,double h2,double fire){
            const double along=seat.dot(tangent);
            const double pull=(along+held)*h2;
            const Vec web=(seat-tangent*along+grip)*h2;
            const double axial=accumulated+dl+pull;
            const Vec side=shear+turn+web;
            const double limit=capacity(fire)*(axial>0.?.81:1.)*h2;
            // Compare squares. Most ties stay elastic and need no root.
            const double load=axial*axial+1.4*side.squared();
            yielding=load>limit*limit;
            if(!yielding)return;
            const double keep=limit/std::sqrt(load);
            dl=axial*keep-pull-accumulated;
            turn=side*keep-web-shear;
        }
        // Load on the tie relative to its capacity, tension positive. The
        // magnitude is the equivalent stress used for yield. Cycles are
        // ranges between two of these states, not between signed scalars.
        struct Stress {
            double normal=0.;Vec shear{};
            double range(const Stress& b)const{
                const double along=normal-b.normal;
                return std::sqrt(along*along+(shear-b.shear).squared());
            }
        };
        Stress reversal{},extreme{};
        double excursion=0.,cycles=0.,cap_strain=0.;
        // Length over which the tie stretches before it tears, one row of
        // fasteners. plastic is strain over this length, so that a tie takes
        // strength * gauge * ductility in J, however long it is.
        double gauge=.1,ductility=.1;
    };
    static constexpr int rings=ring_count;
    static constexpr int cell_nodes=4*rings;
    const Airframe& spec_;
    HighLiftWing devices_;
    SpoilerBank spoilers_;
    AileronBank ailerons_;
    // Lock of each roll surface, for the way up and the way down.
    struct Lock {bool held=false;double shut=0.;};
    std::array<std::array<Lock,2>,AileronSet::most> locks_{};
    bool locks_set_=false;
    // Steady tail angle that the crew or the flight controls hold against the
    // moment of the flaps. Aircraft with a fixed stabilizer use the remaining
    // travel of their elevator for it, counted here as incidence. It follows
    // the flap panels themselves, so flaps that are blown back need less.
    TailTrim tail_trim_;
    double flap_incidence_=0.;
    struct BladeStock {
        double tip=1.;
        std::array<double,4> plastic{};
    };
    std::array<std::array<BladeStock,8>,max_engines> blades_{};
    std::array<PartState,part_count> parts_{};
    std::array<int,part_count> begin_{};
    std::array<int,part_count> joints_{};
    std::array<double,part_count> fatigue_load_{};
    std::array<double,2> bending_load_{},torsional_shear_{};
    // Twist in N m at which the box at the wing root yields without lift.
    std::array<double,2> box_torsion_{1.,1.};
    // Bending that the covers hold now, over the one in a pull-up.
    std::array<double,2> cover_hold_{1.,1.};
    std::array<double,part_count> ligament_{};
    std::vector<Node> nodes_;
    std::vector<Link> links_;
    // Each module builds its internal braces, then only ties to modules
    // already present. [first, joint) is independent of every other range.
    struct LinkRange {unsigned first,joint,end;int part;};
    std::vector<LinkRange> ranges_;
    // Largest tie load of the last solve relative to yield, and whether
    // that solve resolved a transient.
    double demand_=0.;
    double level_=0.,level_s_=0.; // demand the ties came to rest at, and for how long
    bool transient_=false;
    double interval_=0.; // last substep, zero before the first solve
    double lag_=0.; // share of the state above still present
    std::vector<Separation> debris_;
    std::array<LiftingSurface,2> lifting_{};
    std::array<std::array<double,cell_nodes>,part_count> continuity_{};
    // Share of their strength that the ties had left at the start of the
    // sortie. Mount and continuity carry it, the shape does not.
    double sound_=1.;
    std::array<double,part_count> removed_{};
    std::array<MaterialGrid,part_count> volumes_{};
    struct Flat {std::array<float,3> normal{};float offset=0.f;};
    std::array<std::array<Flat,MaterialGrid::size>,3> flats_{};
    std::array<bool,3> pressed_{};
    struct Element { int indices[4]; double rest,compliance,lambda=0.; int part; double held=0.,lag=0.; };
    std::vector<Element> solids_;
    void solid_elements(int id);
    void volume_projection(double inverse_dt2,bool collapse=false);
    void keep_volume(double inverse_dt2);
    void push_volume(double keep,double dt);
    // Small openings are located in the reference configuration. Store the
    // exposed area independently of the deeper load-bearing volume.
    std::array<std::vector<Opening>,Pylon0> openings_;
    // Energy that the sheet under a lasting blow already holds as a spring. It
    // is paid once for the whole blow, in however many steps that comes, and
    // the sheet springs back when nothing has pressed it for a step.
    struct Strained {int part;Vec at;double joules=0.;bool pressed=true;};
    std::vector<Strained> strained_;
    double shear_skin(int id,Vec hit,Vec impulse,double radius,double work,bool lasting=false);
    double crush_solid(int id,Vec hit,double radius,double work,Vec impulse={},double* motion_work=nullptr,
                       int bearing_cell=-1);
    void prune_span(int side,bool reload=false);
    double cover_gauge(const Rib&,const SectionMaterial&)const;
    double bearing_capacity(int index)const;
    void check_saddle(int id);
    void shed_solid(int id,const std::array<bool,MaterialGrid::size>& torn,double spent,
                    double kg,double joules,Vec axis={},double cut=0.);
    // A section that gives way: the metal beyond the cut leaves.
    struct Tear {int part;Vec outward;double cut;};
    // A section past its strength hands on no more than that strength. What
    // it cannot hold drives the two sides apart, and the metal stretches
    // until its elongation is used up. A short pulse and a sustained load
    // therefore spend the same work per metre at every step length.
    struct Parting {
        double rate=0.,travel=0.,grip=0.; // m/s, m, and the hold as m/s2
        // `pull` is the relative acceleration that the whole load would give.
        bool stretch(double ratio,double pull,double length,double h){
            if(ratio>1.){grip=pull/ratio;rate+=(pull-grip)*h;}
            else rate=std::max(0.,rate-(1.-std::max(0.,ratio))*grip*h);
            travel+=rate*h;
            return travel>=length;
        }
        bool moving()const{return rate>0.;}
    };
    std::array<std::array<Parting,span_cells>,2> span_open_{};
    std::array<std::vector<Parting>,part_count> band_open_{};
    std::array<double,max_stations> rack_open_{}; // m that the lugs have stretched
    // The same for the mounts of an engine, as a displacement in body axes,
    // and the speed at which they give way.
    struct Slide {Vec open{};double rate=0.;};
    std::array<Slide,part_count> mount_slide_{};
    void part_ways(int id);
    std::vector<Tear> load_damaged_sections();
    // Share of its own load that each part can still pass through its tears.
    std::array<double,part_count> passes_{};
    void count_cycle(Link& link,const Link::Stress& now);
    std::vector<SkinLoss> skin_loss_;
    AirGradient wind_gradient_{};
    std::array<double,part_count> gust_normal_{};
    bool aero_sampled_=false;
    double last_sweep_=0.;
    std::array<double,2> intake_{};
    double speed_brake_=0.;
    double tail_displacement_m_=0.,tail_incidence_rad_=0.;
    Physiology pilot_;
    std::array<double,part_count> baseline_mass_{};
    bool terminal_=false;
    DamageEffects effects_;
    double awake_s_=0.;
    double pending_s_=0.; // flight time the lattice has not answered yet
    bool topology_dirty_=false;
    std::vector<InstalledUnit> equipment_;
    std::vector<HydraulicRun> hydraulic_runs_;
    struct Scuff {int part,cell;Vec point{};double joules=0.;};
    std::vector<Scuff> scuffs_;
    std::vector<EngineRun> engine_runs_;
    std::array<EngineConnection,max_engines> engine_connections_{};
    void fit_engine_runs();
    double damage_engine_runs(int id,Vec hit,double radius,double work);
    void route_engine_runs();
    std::array<std::vector<Opening>,2> line_tears_;
    void fit_hydraulics();
    double damage_lines(int id,Vec hit,double radius,double work,double weights);
    double hazard_rate_=0.;
    void outfit();
    void transmit(int part, Vec point, Vec impulse, double radius, double budget=-1.);
    void transfer_work(int id,Vec impact,Vec direction,double work);
    void progress_crush();
    // Local stress fronts travelling into adjacent connected material.
    struct Front { int source,target; Vec point,axis; double energy,distance; };
    std::vector<Front> fronts_;
    bool propagating_=false;
    void damage_equipment(int id,Vec hit,double radius,double work);
    struct FeedLine {double charge=0.,temperature=0.,inhibitor=0.,requested_kg_s=0.;};
    std::array<FeedLine,max_engines> lines_{};
    std::array<Vec,2> water_moment_{};
    std::array<double,part_count> mount_hold_{};
    // Mass and its first and second moments about the model origin.
    struct Stock {
        double mass=0.;
        Vec first{},square{},cross{}; // square xx yy zz, cross xy yz zx
        void add(double kg,Vec at);
        void add(const Stock&);
        Vec spread(Vec v)const; // sum of m r (r.v)
    };
    struct Wrench {
        Vec force{},moment{}; // about the model origin
        void add(Vec at,Vec f){force+=f;moment+=at.cross(f);}
        void add(const Wrench& w){force+=w.force;moment+=w.moment;}
    };
    // Water on everything that hangs from the hull or the wing, in N s about
    // the model origin. It loads the ties of that part, and what an engine
    // passes on to the wing ends at the strength of its mount, N.
    std::array<Wrench,part_count> water_{};
    static constexpr int hull_bays=hull_cuts+1;
    // Bays of equal length between the nose, the two production joints and
    // the tail cone, with the share of each hull part that lies in them.
    struct HullLayout {
        std::array<double,4> joint{};
        std::array<double,hull_bays> middle{};
        std::array<std::array<double,hull_bays>,3> share{};
        std::array<double,hull_bays> tank{},fitted{};
        const FuelTanks* fuel=nullptr;
        int bay(double z)const;
    } hull_;
    std::array<Stock,part_count> stock_{};
    std::array<double,part_count> stocked_{};
    std::array<Vec,part_count> contact_{},contact_moment_{},contact_seen_{};
    std::array<Wrench,hull_bays> hull_contact_{};
    std::array<HullSection,hull_cuts> hull_cut_{};
    MomentumAudit audit_{};
    Vec last_velocity_{},last_spin_{},last_center_{};
    std::array<Vec,2> last_push_{}; // acceleration in the two steps before
    int audited_=0,departed_=0;
    double audit_mass_=0.;
    std::shared_ptr<const HullShell> shell_;
    // Each cut is a spring between the two halves of the hull. Water or
    // ground load sets them swinging, and the spring carries what the swing
    // asks for. Beyond its strength the cut opens like a stiff hinge.
    struct Crease {
        double rate=0.,slip=0.;    // opening beyond the elastic range
        HullSection load{},pace{}; // internal load and its rate of change
        double mass=0.,area=0.;    // stock for which the next line holds
        double turn=0.,cross=0.,along=0.; // answer of the two free halves
        double free=0.,give=0.,bend=0.,keep=1.,feed=0.,hold=1.;
        double swift=0.,span=0.; // rate of the swing, and the interval of the line above
        bool set=false,open=false;
        // The swing about a steady load, exact for an interval of any length.
        void swing(const HullSection& goal,double h);
    };
    std::array<Crease,hull_cuts> hinge_{};
    void spring(int cut,Crease&,const Stock& fore,const Stock& all);
    std::array<double,hull_cuts> tear_{}; // mean of the next line, 1 when apart
    // Stretch of each strip of skin over the one at which it tears. A section
    // rips from its stretched side on, and what still holds keeps its load.
    // The pressed side folds meanwhile, over the same length, and carries less.
    std::array<std::array<float,hull_fibres>,hull_cuts> rip_{},fold_{};
    // Share of the sheet left that carries a force across the body (x), an
    // upright one (y) and a twist (z).
    struct CutState {HullBending bending;Vec web{1.,1.,1.};HullMetal metal{};};
    std::array<CutState,hull_cuts> left_{};
    std::array<double,3> hull_mark_{}; // damage for which left_ holds
    // Largest load that each tail surface can develop, N.
    std::array<double,part_count> surface_limit_{};
    void limit_surfaces();
    void size_joints();
    HullDesign hull_design()const;
    std::shared_ptr<const HullDesign> form_;
    // Metal by volume in each bay, the body itself and the box of the wing.
    std::array<double,hull_bays> hull_stock_{},box_stock_{};
    void weigh_cuts();
    double bend_hull(const std::array<Stock,hull_bays>& stock,double span);
    void part_hull(int cut);
    void lay_out_hull();
    void stock_hull();
    void trace_hull(const FlightState&,const AirLoads*);
    void feed_fire(const FlightState&,const SystemsState&);
    void age_equipment(const FlightState&);
    void route_equipment();
    void route_wet_box(int side,const FuelBay& box,const WetPanel* moving=nullptr);
    void route_body_tank();
    void module(int id,int parent,Vec center,Vec half,double installed_kg=0.);
    void join(int a,int b,int part,bool joint);
    void remass(int part,double mass);
    double solve(double elapsed,bool free_body,const FlightState&);
    bool project_batches(double inv_h2,int iterations,bool awake);
    bool project_four(double inv_h2,int iterations,bool awake);
    void project_tie(Link& tie,double inv_h2,double h2);
    void fracture(Link&);
    void connectivity();
    void detach(int part);
    void load(const FlightState&, const ElasticState&, const AirLoads*);
    void distribute_air(const FlightState&,const ElasticState&,const AirLoads*);
    void recover_shape();
    void pod_loads(AeroCondition&) const;
    void frame_rails(int side,const ElasticState&,double sweep);
    void lock_ailerons(const FlightState&,const Actuators&);
    bool raise_panels(int side,const Actuators&,const FlightState&,const SystemsState&,double sweep,
                      const std::array<double,2>& bearing,HighLiftWing::Losses&);
    void refresh();
};
} // namespace aircombat
