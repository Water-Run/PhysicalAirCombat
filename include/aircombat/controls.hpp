// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <numbers>
#include <optional>

namespace aircombat {

// Platform adapters fuse the gyroscope with gravity, rotate to landscape
// screen axes and remove heading. Positive angles mean right bank and nose up.
// All timestamps use the same monotonic clock as update(), in seconds.
struct MotionSample {
    double time_s{};
    double roll_rad{};
    double pitch_rad{};
};

// The panel supplies a snapshot every tick. A held stick owns its axis even
// at zero. On release/cancel pass nullopt to hand it back to motion control.
struct TouchControls {
    std::optional<double> roll{};
    std::optional<double> pitch{};
    double yaw{};
    double throttle{}; // The panel retains the lever position between touches.
};

struct PilotInput {
    double roll{};     // [-1, 1], positive right
    double pitch{};    // [-1, 1], positive nose up
    double yaw{};      // [-1, 1], positive nose right
    double throttle{}; // [0, 1], idle to maximum
};

struct ControlTuning {
    double roll_limit_rad{std::numbers::pi / 6.0};  // 30 degrees for full stick
    double pitch_limit_rad{std::numbers::pi / 9.0}; // 20 degrees
    double dead_zone_rad{std::numbers::pi / 180.0};
    double expo{0.35};         // 0 = linear, 1 = cubic
    double filter_tau_s{0.055}; // 0 disables roll/pitch smoothing
    double timeout_s{0.2};
};

// One instance per pilot. Deliver samples on the simulation thread before
// update(). The first sample, including after a sensor outage, sets neutral.
class MobileControls {
public:
    explicit MobileControls(ControlTuning tuning = {});

    // Returns false for missing, duplicate or out-of-order sensor data.
    bool observe(MotionSample sample) noexcept;
    void recenter() noexcept { neutral_.reset(); } // Use the next valid sample.
    PilotInput update(double now_s, double dt_s, TouchControls touch = {}) noexcept;

private:
    double stick(double angle, double limit) const noexcept;

    ControlTuning tuning_;
    std::optional<MotionSample> latest_;
    std::optional<MotionSample> neutral_;
    double roll_{};
    double pitch_{};
};

} // namespace aircombat
