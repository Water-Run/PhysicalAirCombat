// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <cstdint>
#include <span>
#include <string>
#include <string_view>
#include <vector>

namespace aircombat {

// Slot numbers belong to the panel. Each airframe opts in independently.
enum class Mode : std::uint8_t {
    navigation = 1, search, vertical, boresight, helmet, seeker, ground
};

using Modes = std::uint8_t;
constexpr Modes bit(Mode mode) noexcept {
    const auto n = static_cast<unsigned>(mode);
    return (n >= 1 && n <= 7) ? static_cast<Modes>(1u << (n - 1)) : 0;
}

enum class Seat { player, ai_only };
struct Aircraft {
    std::string id;
    Seat seat;
    Modes modes;
};

class Registry {
public:
    void add(Aircraft aircraft);
    std::span<const Aircraft> all() const noexcept { return items_; }
    const Aircraft* find(std::string_view id) const noexcept;
private:
    std::vector<Aircraft> items_;
};

// A plugin registers its own descriptors at startup. Spawn only after
// registration is complete. The panel holds no pointers into the registry.
void register_initial_aircraft(Registry& registry);

class ModePanel {
public:
    explicit ModePanel(const Aircraft& aircraft);
    bool offers(int slot) const noexcept;
    bool select(int slot) noexcept;
    Mode selected() const noexcept { return selected_; }
private:
    Modes supported_;
    Mode selected_{Mode::navigation};
};

} // namespace aircombat
