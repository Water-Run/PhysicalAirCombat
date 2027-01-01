// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <aircombat/math.hpp>
#include <array>
#include <memory>
#include <span>
#include <string>
#include <string_view>

namespace aircombat::audio {
inline constexpr int sample_rate=48000;

struct Stereo {
    float left=0,right=0;
};

struct Observer {
    Vec offset, right, velocity; // metres from ownship, world right, world m/s
    bool inside=false;
    bool cockpit_feedback=false; // personal instrument bus, independent of world microphones
    double rain_mm_h=-1.; // sampled at the eye, independent of the distant aircraft
    double surface_m=-1.; // eye height above the ground or water under the visible drops
};

struct Path {
    Vec direction; // source towards receiver
    double age=0, distance=0, doppler=1, slope=1;
};

struct Paths {
    std::array<Path,2> wave{};
    int count=0;
};

// Intersect a piecewise-linear source trajectory with the past sound cone.
// 'origin' is source minus current observer at the youngest segment endpoint.
// Ages and returned delays are in seconds. Supersonic passes can have two roots.
Paths propagate(Vec origin,Vec velocity,Vec receiver,double c,double young,double old);

struct Metrics {
    unsigned booms=0, flybys=0;
    unsigned contacts=0, pressure_pulses=0, thunder_sources=0, dropped=0;
    unsigned loose_contacts=0,voice_replacements=0;
    int voices=0;
    double closest_m=0,doppler=0,peak=0;
    double impedance=0,mode_hz=0,plate_hz=0,plate_loss=0,pulse_s=0,wheel_w=0,actuator_w=0,burning_w=0;
    double sliding_w=0,normal_w=0,loose_sliding_w=0,slide_speed=0;
    double arrived_slide_j=0.; // mechanical drive newly reaching the air path this update
    double rain_glass=0.,rain_surface=0.; // incident rain power density, W/m²
    unsigned thunder_arrivals=0;
};

class Scene {
public:
    explicit Scene(const std::string& data_root);
    ~Scene();
    Scene(const Scene&)=delete;
    Scene& operator=(const Scene&)=delete;
    // The same immutable view as the renderer, including multiplayer visibility.
    void listen(std::string_view snapshot,const Observer&);
    void mix(std::span<Stereo>);
    Metrics metrics() const;
    void clear();
private:
    struct Impl;
    std::unique_ptr<Impl> impl_;
};
} // namespace aircombat::audio
