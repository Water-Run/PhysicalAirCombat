// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <array>
#include <memory>
#include <optional>
#include <string>
#include <string_view>

namespace aircombat {
struct Vec;

inline constexpr double fixed_dt = 1.0 / 120.0;
inline constexpr int max_engines = 10;

struct Airframe {
    std::string_view id;
    int engine_count;
    double length_m, span_m, area_m2, fuel_capacity_kg, gear_seconds;
    double critical_aoa_deg, limit_g;
    // Coordinates of tyre contact at full strut extension. X aft, Y right.
    double gear_height_m, nose_x_m, main_x_m, main_y_m;
    double dry_mass;
    std::array<double,3> inertia;
};

const Airframe& airframe(std::string_view id);

struct Start {
    std::string aircraft = "F-20";
    double latitude_deg = 24.4, longitude_deg = 118.4;
    double ground_m = 0, altitude_m = 2400, heading_deg = 90;
    double roll_deg = 0, pitch_deg = 1.9, tas_mps = 170, climb_mps = 0;
    double wind_north_mps = 0, wind_east_mps = 0;
    double fuel = .75, store_kg = 0, starting_power = .485, elevator_bias = 0;
    bool airborne = true, hot = true;
};

struct EngineCommand {
    bool starter = false, cutoff = true;
    // Engine command 0..1 = idle to military, 1..2 = afterburner.
    double power = 0;
};

struct AeroCondition {
    double lift = 1, roll = 1, tail = 1, fin = 1;
    double drag = 0, roll_bias = 0, pitch_bias = 0, yaw_bias = 0;
};

struct Actuators {
    std::array<EngineCommand, max_engines> engines{};
    // Normalized surface authority. Positive commands roll right, pitch up,
    // yaw right. The JSBSim sign convention is applied in one place only.
    double roll = 0, pitch = 0, yaw = 0, steer = 0, brake = 0;
    double gear = 0, flaps = 0, speed_brake = 0;
    AeroCondition aero;
    double left_store_kg = 0, right_store_kg = 0;
    std::array<double, 3> leak_kg_s{};
    std::array<bool,3> strut_connected{true,true,true};
    double gust_north = 0, gust_east = 0, gust_up = 0; // gust relative to steady wind, m/s
};

struct EngineState {
    double n1 = 0, n2 = 0, egt_c = 0, oil_psi = 0;
    double thrust_n = 0, fuel_kg_h = 0, nozzle = 0;
    bool running = false, afterburner = false;
};

struct Wheel {
    double compression_m = 0, speed_mps = 0, load_n = 0;
    bool down = false;
};

struct FlightState {
    double time = 0, latitude_deg = 0, longitude_deg = 0;
    double altitude_m = 0, agl_m = 0, ground_m = 0;
    double north_mps = 0, east_mps = 0, climb_mps = 0;
    double roll_deg = 0, pitch_deg = 0, heading_deg = 0;
    double p_rad_s = 0, q_rad_s = 0, r_rad_s = 0;
    double cas_mps = 0, tas_mps = 0, mach = 0, qbar_pa = 0;
    double alpha_deg = 0, beta_deg = 0, nz = 0;
    double aero_normal_n = 0, aero_roll_nm = 0, aero_pitch_nm = 0;
    double fuel_kg = 0, mass_kg = 0;
    std::array<double,3> inertia_kg_m2{};
    std::array<EngineState, max_engines> engines{};
    std::array<Wheel, 3> wheels{}; // nose, left, right
    std::array<double, 3> tanks_kg{};
    bool wow = false;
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
    const FlightState& step(const Actuators&, double ground_m);
    void impulse(Vec offset, Vec newton_seconds);
    void shed(double mass_kg, Vec center_m, Vec extent_m, int tank=-1);
    // Find an attainable steady airborne condition at the requested TAS,
    // height, climb rate, fuel and stores. Never alter a live pilot's state.
    static std::optional<Start> trim(const std::string& model_root, const Start&);

private:
    struct Impl;
    std::unique_ptr<Impl> impl_;
};

} // namespace aircombat
