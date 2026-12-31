// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/aircraft.hpp>

#include <stdexcept>
#include <utility>

namespace aircombat {
namespace {
bool valid_player(const Aircraft& aircraft) {
    return aircraft.seat == Seat::player &&
           (aircraft.modes & bit(Mode::navigation)) && aircraft.modes <= 0x7f;
}
} // namespace

void Registry::add(Aircraft aircraft) {
    if (aircraft.id.empty() || aircraft.id.find_first_not_of(
            "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.") != std::string::npos ||
        find(aircraft.id)) {
        throw std::invalid_argument("Invalid or duplicate aircraft ID");
    }
    if (!valid_player(aircraft) && !(aircraft.seat == Seat::ai_only && aircraft.modes == 0)) {
        throw std::invalid_argument("Inconsistent seat and panel capabilities");
    }
    items_.push_back(std::move(aircraft));
}

const Aircraft* Registry::find(std::string_view id) const noexcept {
    for (const auto& item : items_) {
        if (item.id == id) return &item;
    }
    return nullptr;
}

ModePanel::ModePanel(const Aircraft& aircraft) : supported_(aircraft.modes) {
    if (!valid_player(aircraft)) throw std::invalid_argument("No player seat");
}

bool ModePanel::offers(int slot) const noexcept {
    return slot >= 1 && slot <= 7 && (supported_ & bit(static_cast<Mode>(slot)));
}
bool ModePanel::select(int slot) noexcept {
    if (!offers(slot)) return false;
    selected_ = static_cast<Mode>(slot);
    return true;
}
} // namespace aircombat
