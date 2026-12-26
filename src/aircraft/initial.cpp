// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/aircraft.hpp>

namespace aircombat {
void register_initial_aircraft(Registry& registry) {
    // Only the aircraft with native pilot instrumentation may have a seat.
    constexpr Modes common = bit(Mode::navigation) | bit(Mode::search) |
                             bit(Mode::boresight) | bit(Mode::seeker) | bit(Mode::ground);
#include "catalogue.inc"
}
} // namespace aircombat
