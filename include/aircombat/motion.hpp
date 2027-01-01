// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <aircombat/structure.hpp>
#include <optional>

namespace aircombat {

template<unsigned Count> class FrameJobs;
inline constexpr unsigned max_frame_workers=15; // plus the calling thread
using FrameWorkers=FrameJobs<max_frame_workers>;

// Mass, centre and second moments of a set of material boxes.
struct MassSum {
    double kg=0.,placed=0.; // placed: fuel and stores, whose centres are known
    Vec first{},second{},own{};
    void add(double mass,Vec center,Vec half,bool known=false);
    Vec center()const{return kg>0.?first/kg:Vec{};}
    Vec tensor()const; // about its own centre
    Vec reach()const;  // half sides of the uniform box with the same spread
};

// A body uses right/up/aft principal axes. Rates are relative to the moving
// body. Linear velocity and impulses are in east/up/south coordinates.
struct Motion {
    Geo pos{};
    Frame basis{0,0,0};
    Vec velocity{}, omega{}, inertia{1,1,1};
    double mass=1;
    Vec mass_center{}; // pos is the model origin, velocity is at the CG
    void remove_mass(double kg,Vec local,Vec half);
    // Everything that leaves in one step leaves the same rigid motion.
    // Returns the offset of the real centre of the metal from that of its
    // boxes. A flight model with its own mass table takes them off there.
    Vec reduce(const MassSum& whole,const MassSum& rest);
    void write_mass(FlightState&)const;
    Vec point_velocity(Vec local) const;
    double kinetic_energy() const;
    double inverse_mass(Vec local,Vec world_axis) const;
    void apply(Vec local,Vec world_impulse);
    void integrate(double h);
    bool turn(double h); // about the centre of mass, false at rest
    Vec attitude() const; // X pitch, Y negative heading, Z negative roll, radians
    static Motion flight(const FlightState&);
    static Vec box_tensor(double mass,Vec half);
};

struct Floor {
    double elevation=0;
    Vec normal{0,1,0};
    bool water=false;
    static Floor sample(Terrain&,Geo center);
    // Height of the same tangent plane under a moving reference point.
    Floor shifted(Vec displacement)const{
        if(water || normal.y<1.e-6)return *this;
        return {elevation-(normal.x*displacement.x+normal.z*displacement.z)/normal.y,normal,water};
    }
};

struct Patch {
    Vec point, impulse;
    double speed=0,penetration=0;
    bool wet=false;
    double dissipated=0.;
    double slide_j=0.,slide_mps=0.,fraction=0.;
    double blade_work=0.;
    double friction_heat_j=0.; // part of slide_j, never an extra sink
    void measure(Vec before,Vec after,Vec normal,Compaction law={},double depth=0.,double h=0.);
    double material_work()const{return std::max(0.,dissipated-friction_heat_j-blade_work);}
};

// Passive counters at the physical step rate. A display or replay frame
// may cover many contacts. Differencing counters preserves their work even
// when the last step of the interval happens to be airborne.
struct SurfaceWork {
    double sliding_j=0.,normal_j=0.,speed_work=0.,peak_j=0.;
    int part=-1;
    Vec point{};
    double friction_heat_j=0.;
    void sample(int id,const Patch& patch){
        if(patch.wet || patch.dissipated<=0.)return;
        sliding_j+=patch.slide_j;
        friction_heat_j+=patch.friction_heat_j;
        normal_j+=patch.dissipated-patch.slide_j;
        speed_work+=patch.slide_mps*patch.slide_j;
        if(patch.dissipated>peak_j){
            peak_j=patch.dissipated;
            part=id;
            point=patch.point;
        }
    }
};

// Ground interaction evaluated at a point on the deformed skin. Drag and
// buoyancy over water use submerged depth rather than an invisible runway.
// crushed is the travel that an earlier contact has already pressed in.
Patch strike_floor(Motion&,const Floor&,Vec local,double area,double depth,double h,Compaction={},double crushed=0.);
void airflow(Motion&,Vec local,Vec projected,Vec wind,double rho,double h);
// Lift of attached airfoils after handover to the free-body integrator.
// Pressure on broad faces is still handled by airflow, even in a tumble.
void surviving_airfoils(Motion&,const Structure&,Structure::AirLoads&,Vec wind,double density,double dt,
                        const FlightState* reference=nullptr);

struct Shape {
    Vec center,half;
    int part=-1;
    Vec corner(int i) const;
    static Shape deformed(const Structure&,int id);
};
// The short half-axis of the deformed sheet at the actual contact.
// A zero vector denotes a bulk surface with no thin-edge restriction.
struct BearingFace {
    Vec thickness{};
    int stock=-1;
};
struct ContactBand {
    double radius=0.,area=0.,width=0.;
};
struct Crossing {
    double fraction=2,depth=0;
    Vec normal,arm_a,arm_b; // normal from A to B, contact arms in local axes
    int id_a=-1,id_b=-1;
    int interval_a=-1,interval_b=-1,panel_a=-1,panel_b=-1;
    double duration_s=0.; // time shared by both faces during the sweep
    BearingFace face_a{},face_b{};
};
ContactBand contact_band(const Crossing&,Vec relative,double radius,double dt);

// Small deformed convex patches. Corner bits are the three material axes.
// For wings they are span, thickness, chord. Each patch is used by both
// aircraft/aircraft and aircraft/terrain contact.
// Matching longitudinal sections for the mounted store and its damage state.
inline constexpr std::array<double,4> store_stations{-1.,-.57,.64,1.};
inline constexpr std::array<double,4> store_widths{.06,.55,1.,.58};
struct SkinCell {
    Shape bounds;
    std::array<Vec,8> point{};
    double area=0.,depth=0.; // of the whole stack of intact slices
    int interval=-1,panel=-1;
    bool outside(int corner)const{return !(buried>>corner&1);}
    // A terrain corner can overhang a hole in a curved solid. Track
    // the material supporting the sampled face independently of the
    // wing panel and of an interpolated aircraft-to-aircraft contact.
    int bearing_cell=-1;
    int chord_bit=0; // convex sheet only, bit mask of a chordwise edge
    int8_t rotor=-1,blade=-1,segment=-1;
    uint8_t layers=1; // consecutive thickness slices backed by intact metal
    uint8_t buried=0; // corners on a face shared with the next intact slice
    int8_t store_band=-1; // Tapered load beneath the rail, from nose to tail.
    // Travel in metres by which the ground has flattened each corner, and the
    // material cell behind it. area and depth are those of the sound section.
    std::array<float,8> crushed{};
    std::array<uint8_t,8> stock{255,255,255,255,255,255,255,255};
    void fit(int id);
    void enclose(int id); // bounds only
    void flatten(const Structure&);
};
using MountReactions=std::array<Structure::Bearing,part_count>;
Patch ground_contact(Motion&,const Floor&,Structure&,const SkinCell&,Vec local,double h,MountReactions&,FlightState* state=nullptr,int corner=-1);
struct FlightSurface {
    int part=-1;
    double fraction=2.;
    Vec local{},surface{},normal{};
    int interval=-1,panel=-1;
};
// First contact along a swept path in body space, with optional clearance.
FlightSurface sweep_skin(const std::vector<SkinCell>&,Vec start,Vec end,double clearance=0.);
// Intersect a segment with the same posed cells that supply first contact.
// Distances include air gaps. Overlapping cells of one carrier count once.
struct SkinSpan {
    double start_m,end_m;
    int part,interval,panel,bearing_cell,store_band;
};
std::vector<SkinSpan> skin_spans(const std::vector<SkinCell>&,Vec start,Vec end);
// Equal gauge compliance approximation at a shared contact. The
// projectile and support pay from a single relative kinetic budget.
// Solid controls omit the second compliance entirely.
struct ShellStock {
    double young=0.,available_j=0.;
    struct Debit {
        double work=0.,shell=0.;
        bool fractured=false;
        double total()const{return work+shell;}
    };
    Debit debit(double kinetic,double capacity,double other_young)const;
};
// A moving sample entrains air at rest in the local exercise frame.
// Air, solid work and outward energy belong to one packet throughout.
struct WorkPacket {
    double remaining,kg,air_per_m;
    double distance=0.,age=0.,air_j=0.,air_kg=0.;
    void gap(double end);
    double lose(double work,double depth);
};
inline constexpr int round_packets=96;
std::array<Vec,round_packets> round_axes(Vec forward);

struct Passage {
    std::vector<ContactSample> samples;
    double remaining_j=0.,last_m=0.,last_s=0.;
    double shell_j=0.,carried_j=0.;
    bool fractured=false;
};
Passage cross_sections(Structure&,const std::vector<SkinCell>&,Vec start,Vec end,
                       double radius,double kinetic_j,double reduced_kg,ShellStock shell={});
std::vector<SkinCell> collision_skin(const Structure&,const FlightState&,double gear);
std::optional<Crossing> intersect(const Motion&,const SkinCell&,const Motion&,const SkinCell&,double dt);
std::vector<Crossing> manifold(const Motion&,const std::vector<SkinCell>&,
                              const Motion&,const std::vector<SkinCell>&,double dt,FrameWorkers* jobs=nullptr);

std::optional<Crossing> intersect(const Motion&,const Shape&,const Motion&,const Shape&,double dt);
Vec exchange_impulse(Motion&,Motion&,const Crossing&,double restitution,double friction,double limit=1.e30);
// A preloaded sliding patch can have zero closing speed. It remains a
// compressive, unilateral constraint, and cannot do work without slip.
// Normal work per square metre taken by the sheet that lies under a contact.
// Slip brings up sheet that has taken none yet. Work that arrives evenly gives
// the same sum however the time is divided.
struct BearingWork {
    double held=0.,reached=0.; // J/m2 after the interval before, and in this one
    double renewal=0.;         // 1/s, how often the sheet under the contact is new
    // Work arrives over dt, within an interval of h.
    double press(double work,double slip,double radius,double dt,double h){
        const double rate=slip/(2.*radius),x=rate*dt;
        const double sum=held*std::exp(-rate*h)+work*(x>1.e-9?-std::expm1(-x)/x:1.);
        if(sum>=reached){reached=sum;renewal=rate;}
        return sum;
    }
    // Once per interval, after all its contacts.
    void close(double h){
        held=reached>0.?reached:held*std::exp(-renewal*h);
        reached=0.;
    }
};
std::optional<Crossing> sliding_patch(const Motion&,const std::vector<SkinCell>&,
                                      const Motion&,const std::vector<SkinCell>&,double dt);
bool resolve_sliding(std::vector<Crossing>&,const Motion&,const std::vector<SkinCell>&,
                     const Motion&,const std::vector<SkinCell>&,double dt);
Vec slide_impulse(Motion&,Motion&,const Crossing&,double friction,double radius,
                  Compaction first,Compaction second,double dt);
} // namespace aircombat
