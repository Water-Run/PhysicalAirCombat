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
// A trial may start low and head for a building. It may not start inside one.
// The first covers each aircraft with its gear and loads, the second the
// bodies that are set in motion beside it.
void check_trial_clearance(const std::vector<std::unique_ptr<AircraftSlot>>&,Scenery&);
void check_trial_bodies(const Mission&,Geo lead,double heading,Scenery&);
} // namespace aircombat
