// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <aircombat/atmosphere.hpp>
#include <deque>
#include <vector>

namespace aircombat {
// Air set in motion by wings, over the airframe that meets it. Same meaning
// as the fields of a weather sample.
struct WakeAir {
    Vec centre{},carried{}; // world axes
    AirGradient gradient{};
};
// The rolled-up wake of one wing: a pair of counter-rotating vortices whose
// strength is the lift that made them. The wing itself closes the horseshoe,
// so the air ahead of, beside and above the aircraft moves too.
//   circulation  lift / (density * speed * spacing), spacing = pi/4 span
//   motion       the pair carried along by its own field, slowed and spread
//                by its mirror image near the ground, and the mean wind
//   decay        Sarpkaya's fit to lidar data, from the eddy dissipation
//   core         5 % of the spacing at roll-up, then Squire's growth
// Not included: jet blast, the lift of the tail, stratification, and the
// waves of an aircraft above the speed of sound.
// Positions are metres east, up and south of an anchor shared by all wakes.
class WingWake {
public:
    struct Source {
        Vec at,right,up;         // mid-span, unit vectors of the wing
        double lift_n=0.,speed=0.,density=1.225,span=10.,height=1.e4;
    };
    struct Station {
        Vec at,right,down,wind,motion;
        double spacing,first,strength,core,height,born,stamp;
        double turnover,life;    // spacing over descent speed, lifetime in turnovers
        bool joined;             // connected to the station before it
    };
    // Publish the wing at this moment, and leave a new station once it has
    // moved far enough. Time is in seconds since the start of the sortie.
    void advance(double now,const Source&,Vec wind,double dissipation);
    // No wing that lifts any more. The old stations drift on.
    void drift(double now);
    // The pieces that matter around one point. Pieces younger than `skip`
    // seconds are left out when an aircraft meets its own wake.
    struct Piece {Vec left[2],right[2];double strength[2],core,weight;bool wing;};
    void near(double now,Vec centre,double skip,std::vector<Piece>& out)const;
    static Vec velocity(const std::vector<Piece>&,Vec point);
    const std::deque<Station>& stations()const{return stations_;}
    double circulation()const{return circulation_;}
private:
    void age(double now);
    // Runs of stations with the sphere that holds their field until the next
    // ageing. Most of a trail is far from everybody.
    struct Run {size_t from,to;Vec centre;double radius;};
    std::deque<Station> stations_; // oldest first
    std::vector<Run> runs_;
    Source wing_{};
    double circulation_=0.,stamp_=0.;
    bool flying_=false,cut_=true;
};
// Mean over the span with elliptic weight, and the linear field that gives
// the same rolling moment.
WakeAir wake_across(const std::vector<WingWake::Piece>&,Vec centre,const Frame&,double span,double length);
// Eddy dissipation rate by weather, m2/s3. Typical magnitudes, not measured.
double eddy_dissipation(Weather);
} // namespace aircombat
