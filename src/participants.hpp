// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <aircombat/flight.hpp>

namespace aircombat {
struct ParticipantStart {
    Geo point;
    double heading,speed;
    int leader;
    Vec offset;
};
std::vector<ParticipantStart> participant_starts(const Mission&,const Departure&,Terrain&,Scenery&);
// Resolve preset aircraft in the selected local tangent frame. This is
// shared by the map preview and the world constructor.
std::vector<ParticipantStart> mapped_starts(const Mission&,const Departure&,Terrain&,Scenery&);
void check_spawn_clearance(const std::vector<std::unique_ptr<AircraftSlot>>&);
} // namespace aircombat
