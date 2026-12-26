// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/aircraft.hpp>
#include <aircombat/controls.hpp>

#include <iomanip>
#include <iostream>
#include <optional>
#include <sstream>
#include <string>

using namespace aircombat;

// A single pilot, one complete input snapshot per line. Keep development
// transport outside the flight core. Only the local harness uses this codec.
int main() {
    Registry catalogue;
    register_initial_aircraft(catalogue);
    for (const auto& aircraft : catalogue.all()) {
        std::cout << aircraft.id << ' ' << unsigned(aircraft.modes) << '\n';
    }
    std::cout << "ready" << std::endl << std::setprecision(10);
    MobileControls controls;
    std::optional<ModePanel> panel;
    const Aircraft* current = nullptr;
    double last = -1.0;
    std::string line;
    while (std::getline(std::cin, line)) {
        std::istringstream frame(line);
        std::string id;
        int mode;
        double now, roll, pitch, x, y;
        bool center, motion, stick;
        TouchControls touch;
        if (!(frame >> id >> mode >> now >> center >> motion >> roll >> pitch >>
              stick >> x >> y >> touch.yaw >> touch.throttle) || now < last) {
            std::cout << "invalid" << std::endl;
            continue;
        }
        const auto* aircraft = catalogue.find(id);
        if (!aircraft || aircraft->seat != Seat::player) {
            std::cout << "unavailable" << std::endl;
            continue;
        }
        const bool reset = current != aircraft || now - last > 0.5;
        if (reset) {
            current = aircraft;
            controls = MobileControls{};
            panel.emplace(*current);
        }
        panel->select(mode);
        if (center) controls.recenter();
        if (motion) controls.observe({now, roll, pitch});
        if (stick) {
            touch.roll = x;
            touch.pitch = y;
        }
        const auto axes = controls.update(now, reset ? 1.0/60.0 : now - last, touch);
        last = now;
        std::cout << static_cast<int>(panel->selected()) << ' ' << axes.roll << ' '
                  << axes.pitch << ' ' << axes.yaw << ' ' << axes.throttle << std::endl;
    }
}
