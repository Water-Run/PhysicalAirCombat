// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/controls.hpp>

#include <cmath>
#include <iostream>
#include <limits>
#include <stdexcept>

namespace {

using namespace aircombat;
constexpr double degree = std::numbers::pi / 180.0;
constexpr double invalid = std::numeric_limits<double>::quiet_NaN();

void check(bool ok, const char* message) {
    if (!ok) throw std::runtime_error(message);
}

bool near(double a, double b) {
    return std::abs(a - b) < 1e-9;
}

void calibration_and_curve() {
    MobileControls controls({.filter_tau_s = 0.0});
    check(controls.observe({1.0, 179 * degree, -35 * degree}), "first pose");
    check(near(controls.update(1.0, 0.01).roll, 0), "neutral on first pose");
    controls.observe({1.01, 179.9 * degree, -35.8 * degree});
    auto command = controls.update(1.01, 0.01);
    check(near(command.roll, 0) && near(command.pitch, 0), "center dead zone");

    // Across the signed angle boundary, +15.5 degrees is half stick after
    // removing a 1 degree dead zone. Pitch has its own 20 degree limit.
    controls.observe({1.02, -165.5 * degree, -45.5 * degree});
    command = controls.update(1.02, 0.01);
    check(near(command.roll, 0.36875) && near(command.pitch, -0.36875), "expo and wrap");
    controls.recenter();
    check(!controls.observe({1.03, invalid, 0}), "reject invalid pose");
    check(!controls.observe({1.02, 0, 0}), "reject duplicate timestamp");
    controls.observe({1.04, 0.7, 0.9});
    command = controls.update(1.04, 0.01);
    check(near(command.roll, 0) && near(command.pitch, 0), "explicit neutral");
}

void ownership_and_dropout() {
    MobileControls controls({.filter_tau_s = 0.0});
    controls.observe({0, 0, 0});
    controls.observe({0.1, -1, 1});
    check(!controls.observe({0.05, 0, 0}), "reject late sample");
    auto command = controls.update(0.1, 0.01, {.roll = 0, .yaw = -2, .throttle = 1.5});
    check(command.roll == 0 && command.pitch == 1, "zero touch owns roll only");
    check(command.yaw == -1 && command.throttle == 1, "lever and rudder limits");
    check(controls.update(0.11, 0.01).roll == -1, "release restores tilt");
    command = controls.update(0.4, 0.01, {.roll = 0.4, .throttle = 0.6});
    check(command.pitch == 0 && command.roll == 0.4 && command.throttle == 0.6,
          "timeout centers motion and leaves touch active");
    controls.observe({0.41, 1, 0.5});
    check(controls.update(0.41, 0.01).roll == 0, "reacquire neutral after dropout");
    controls.observe({3.0, -1, -1});
    check(controls.update(3.0, 0.01).roll == 0, "resume after suspended simulation");
    command = controls.update(3.01, 0.01, {.roll = invalid, .pitch = 2, .throttle = -1});
    check(command.roll == 0 && command.pitch == 1 && command.throttle == 0, "touch limits");
}

void smoothing() {
    MobileControls a, b;
    const double single = a.update(0.05, 0.05, {.roll = 1}).roll;
    b.update(0.025, 0.025, {.roll = 1});
    const double split = b.update(0.05, 0.025, {.roll = 1}).roll;
    check(near(single, split) && single > 0 && single < 1, "frame-rate independence");
    const double released = b.update(0.075, 0.025).roll;
    check(released > 0 && released < split, "smooth handoff to neutral");
    check(b.update(0.1, invalid).roll == 0, "invalid clock cannot poison filter");
}

void invalid_tuning() {
    try {
        MobileControls controls({.roll_limit_rad = degree});
    } catch (const std::invalid_argument&) {
        return;
    }
    throw std::runtime_error("zero stick travel accepted");
}

} // namespace

int main() {
    try {
        calibration_and_curve();
        ownership_and_dropout();
        smoothing();
        invalid_tuning();
    } catch (const std::exception& error) {
        std::cerr << "controls_test failed: " << error.what() << '\n';
        return 1;
    }
    return 0;
}
