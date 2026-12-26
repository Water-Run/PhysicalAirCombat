// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/aircraft.hpp>

namespace aircombat {
void register_initial_aircraft(Registry& registry) {
    // UI capabilities are independent of the availability of an AI flight model.
    constexpr Modes common = bit(Mode::navigation) | bit(Mode::search) |
                             bit(Mode::boresight) | bit(Mode::seeker) | bit(Mode::ground);
    registry.add({"F-20", Seat::player, common | bit(Mode::vertical)});
    registry.add({"MiG-29A", Seat::player, common | bit(Mode::vertical) | bit(Mode::helmet)});

    // Provisional AI roster. Mission code cannot attach a player to these.
    for (const char* id : {"F-5E", "MiG-21bis", "F-104G", "C-130H"}) {
        registry.add({id, Seat::ai_only, 0});
    }
}
} // namespace aircombat
