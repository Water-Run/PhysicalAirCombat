// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <array>
#include <cstddef>

namespace aircombat {
enum class Weapon;

// Normalised museum optics. The display and the flying article use the
// same wheel, array, thermal nodes and readout clock. These are educational
// patterns, not manufacturer reticles or measured electronics.
struct OpticalBand {
    double inner=0.,outer=0.;
    int apertures=0;
    double fraction=0.,offset=0.;
};
struct ReceiverLayout {
    enum Pattern { radial,staggered,striped,interleaved,external,active,imaging,none };
    // A visible spot has a compact bright core and a diffuse skirt.
    // Both are smaller than a vane gap at the demonstration radius.
    static constexpr double hub=.070,core=.045,skirt=.090;
    Pattern pattern=none;
    int cooling=0;
    std::array<OpticalBand,3> bands{};
    bool radio()const{return pattern==external || pattern==active;}
    bool wheel()const{return pattern<external;}
    double mask(double x,double y,double phase) const;
};
const ReceiverLayout& receiver_layout(Weapon);
constexpr int detector_grid=13;
using DetectorPixels=std::array<double,detector_grid*detector_grid>;

struct LightSpot {
    double x=0.,y=0.,intensity=0.;
};
struct DetectorField {
    // A single exhibition point or the luminous parts visible in flight.
    static constexpr size_t max_points=32;
    std::array<LightSpot,max_points> points{};
    size_t count=0;
    bool powered=true,uncovered=true,cooler=true,external_power=false;
    double ambient=22.;
    void add(double x,double y,double intensity);
};
// Optional per-source receipts for the current exposure only. Do not
// attach this buffer to the persistent rail or replay state.
using ReceivedLight=std::array<double,DetectorField::max_points>;
struct DetectorReading {
    double input=0.,transmitted=0.,response=0.;
    double x=0.,y=0.; // optical centre in the simulated image
    double gain=1.;
};
struct DetectorState {
    static constexpr double step_s=1./120.;
    static constexpr double capacity_j=240.,cooling_j=440.;
    static constexpr double housing_capacity=10.,element_capacity=2.5;
    double housing=22.,element=22.;
    double energy=capacity_j,cold_store=cooling_j;
    double phase=0.,angular_speed=0.,output=0.,draw_w=0.;
    double spent_j=0.,external_j=0.,ambient_j=0.,pumped_j=0.,pending_s=0.;
    DetectorReading reading{};
    double heat_error() const;
    double battery_error() const;
    bool powered(const DetectorField&) const;
    DetectorReading expose(const ReceiverLayout&,const DetectorField&,DetectorPixels* image=nullptr,
                           ReceivedLight* received=nullptr) const;
    void step(const ReceiverLayout&,const DetectorField&,DetectorPixels* image=nullptr,ReceivedLight* received=nullptr);
    void advance(const ReceiverLayout&,const DetectorField&,double dt,ReceivedLight* received=nullptr);
};
} // namespace aircombat
