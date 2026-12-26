// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <aircombat/flex.hpp>
#include <aircombat/math.hpp>
#include <aircombat/systems.hpp>
#include <array>
#include <cstdint>
#include <vector>

namespace aircombat {

// IDs are also the attachment points on the renderer. Additional engines are
// interleaved left/right, matching each AI propulsion file.
enum Part {
    Keel, Nose, Tail, RootL, RootR, WingL, WingR, MotorL, MotorR,
    StabL, StabR, FinL, FinR, NoseGear, GearL, GearR, ExtraMotor,
    part_count=ExtraMotor+max_engines-2
};

constexpr int engine_part(int i) { return i<2 ? MotorL+i : ExtraMotor+i-2; }

struct PartState {
    Vec center{}, half{};
    int parent=-1;
    double mass=0;
    double stress=0, fatigue=0, mount=1, fire=0;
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
};

struct Separation {
    int part;
    Vec offset, impulse, spin;
    double mass;
};

struct Physiology {
    double blackout=0, redout=0, reserve=1;
    bool incapacitated=false;
    void update(double nz);
};

class Structure {
public:
    explicit Structure(const Airframe&);
    const std::array<PartState,part_count>& parts() const { return parts_; }
    const PartState& part(int i) const {return parts_.at(i);}
    void hit(int part, Impact impact);
    // Apply a local change of momentum. Distribution uses the cell geometry
    // and contact radius, not a damage percentage or an animation timer.
    void strike(int part, Vec point, Vec impulse, double radius);
    void nearby(Vec point,double severity);
    int closest(Vec point) const;
    void update(const FlightState&, const SystemsState&, const ElasticState&);
    const DamageEffects& effects() const {return effects_;}
    const Physiology& pilot() const {return pilot_;}
    std::vector<Separation> take_detached();
    unsigned broken_links() const;
    unsigned node_count() const {return static_cast<unsigned>(nodes_.size());}
    unsigned link_count() const {return static_cast<unsigned>(links_.size());}
    bool lost() const;
    void residual(const FlightState& f, const SystemsState& sys);
    void suppress(int engine);
    std::array<double,2> wing_integrity() const;
private:
    struct Node {
        Vec base, pos, previous, velocity, force;
        int part;
        double mass, inv_mass;
    };
    struct Link {
        int a,b,part;
        double nominal, rest, compliance, strength;
        double accumulated=0, plastic=0, fatigue=0;
        bool joint=false,broken=false;
        // Shear strain and plastic offset in the rotating material frame.
        Vec tangent{},set{},shear{};
        double transverse=0.;
    };
    static constexpr int rings=6;
    static constexpr int cell_nodes=4*rings;
    const Airframe& spec_;
    std::array<PartState,part_count> parts_{};
    std::array<int,part_count> begin_{};
    std::array<int,part_count> joints_{};
    std::array<double,part_count> fatigue_load_{};
    std::vector<Node> nodes_;
    std::vector<Link> links_;
    std::vector<Separation> debris_;
    Physiology pilot_;
    DamageEffects effects_;
    int awake_=0;
    bool topology_dirty_=false;
    double g_wear_=0, negative_time_=0;
    void module(int id,int parent,Vec center,Vec half);
    void join(int a,int b,int part,bool joint);
    void solve();
    void fracture(Link&);
    void connectivity();
    void detach(int part);
    void load(const FlightState&, const ElasticState&);
    void recover_shape();
    void refresh();
};
} // namespace aircombat
