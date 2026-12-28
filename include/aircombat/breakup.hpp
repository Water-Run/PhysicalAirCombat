// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <aircombat/motion.hpp>

namespace aircombat {
class Scenery;

// The free material coordinates remain relative to origin (metres).
// Only presentation converts them into 32-bit instance matrices.
struct Shard {
    int part=-1;
    Vec center, velocity, half, omega;
    Frame axes{0,0,0};
    double mass=0.,heat=0.,dwell=0.,seed=0.;
    bool sleeping=false;
    bool struck=false;
    double inertia() const {return mass*half.squared()*(2./9.);}
};

struct GroundMark {
    Vec point{};
    double work=0.,hot_mass=0.,last=0.;
    double radius() const;
    double burning(double age) const;
};

struct FragmentSet {
    Geo origin{};
    int owner=-1;
    unsigned serial=0;
    double age=0., fuel=0., work=0.;
    bool wet=false,ground_contact=false;
    FuelSpray spray{};
    void disperse(double heat,double work_j,double area);
    std::vector<Shard> shards;
    std::vector<GroundMark> marks;
    // Aggregate statistics are also available to deterministic QA clients.
    double mass() const;
    Vec momentum() const;
    Vec angular_momentum() const;
    double energy() const;
    void advance(Terrain&,Vec wind,Scenery* world=nullptr);
    void write(float* buffer,Vec translation,int count) const;
};

FragmentSet disintegrate(const Structure&, const FlightState&,double gear,Vec site,
                         Vec normal,double work,bool wet,unsigned seed);
FragmentSet splinter(const Motion&,Vec half,int part,double work,bool wet,unsigned seed,double fuel=0.);
} // namespace aircombat
