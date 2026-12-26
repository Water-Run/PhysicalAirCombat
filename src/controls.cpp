// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/controls.hpp>

#include <algorithm>
#include <cmath>
#include <stdexcept>

namespace aircombat {
namespace {

constexpr double turn = 2.0 * std::numbers::pi;

double bounded(double value, double minimum = -1.0) noexcept {
    return std::isfinite(value) ? std::clamp(value, minimum, 1.0) : 0.0;
}

} // namespace

MobileControls::MobileControls(ControlTuning tuning) : tuning_(tuning) {
    const auto valid_limit = [&](double limit) {
        return limit > tuning.dead_zone_rad && limit <= std::numbers::pi;
    };
    if (!(tuning.dead_zone_rad >= 0.0 && valid_limit(tuning.roll_limit_rad) &&
          valid_limit(tuning.pitch_limit_rad) && tuning.expo >= 0.0 &&
          tuning.expo <= 1.0 && std::isfinite(tuning.filter_tau_s) &&
          tuning.filter_tau_s >= 0.0 && std::isfinite(tuning.timeout_s) &&
          tuning.timeout_s > 0.0)) {
        throw std::invalid_argument("Invalid mobile control response or timing");
    }
}

bool MobileControls::observe(MotionSample sample) noexcept {
    if (!std::isfinite(sample.time_s) || !std::isfinite(sample.roll_rad) ||
        !std::isfinite(sample.pitch_rad) || (latest_ && sample.time_s <= latest_->time_s)) {
        return false;
    }
    sample.roll_rad = std::remainder(sample.roll_rad, turn);
    sample.pitch_rad = std::remainder(sample.pitch_rad, turn);
    if (!neutral_ || sample.time_s - latest_->time_s > tuning_.timeout_s) {
        neutral_ = sample;
    }
    latest_ = sample;
    return true;
}

double MobileControls::stick(double angle, double limit) const noexcept {
    const double offset = std::remainder(angle, turn);
    const double dead = tuning_.dead_zone_rad;
    const double x = std::clamp((std::abs(offset) - dead) / (limit - dead), 0.0, 1.0);
    return std::copysign(std::lerp(x, x * x * x, tuning_.expo), offset);
}

PilotInput MobileControls::update(double now_s, double dt_s, TouchControls touch) noexcept {
    if (!std::isfinite(now_s) || !std::isfinite(dt_s) || dt_s < 0.0) {
        roll_ = pitch_ = 0.0;
        return {};
    }

    double bank = 0.0;
    double elevation = 0.0;
    if (neutral_ && now_s >= latest_->time_s) {
        if (now_s - latest_->time_s > tuning_.timeout_s) {
            recenter();
        } else {
            bank = stick(latest_->roll_rad - neutral_->roll_rad, tuning_.roll_limit_rad);
            elevation = stick(latest_->pitch_rad - neutral_->pitch_rad, tuning_.pitch_limit_rad);
        }
    }

    // Filter after ownership changes to ease stick handoff. Use the exact
    // first-order step response so the feel is independent of frame rate.
    const double weight = tuning_.filter_tau_s == 0.0 ? 1.0 :
                          -std::expm1(-dt_s / tuning_.filter_tau_s);
    roll_ = std::lerp(roll_, bounded(touch.roll.value_or(bank)), weight);
    pitch_ = std::lerp(pitch_, bounded(touch.pitch.value_or(elevation)), weight);
    return {roll_, pitch_, bounded(touch.yaw), bounded(touch.throttle, 0.0)};
}

} // namespace aircombat
