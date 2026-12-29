// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/aircraft.hpp>

#include <array>
#include <iostream>
#include <limits>
#include <stdexcept>

namespace {

using namespace aircombat;

void check(bool ok, const char* message) {
    if (!ok) throw std::runtime_error(message);
}

void rejects(auto operation, const char* message) {
    try {
        operation();
    } catch (const std::invalid_argument&) {
        return;
    }
    throw std::runtime_error(message);
}

void registry_validation() {
    Registry registry;
    check(registry.all().empty() && registry.find("") == nullptr, "empty registry");
    registry.add({"Trainer_1.0-B", Seat::player, bit(Mode::navigation)});
    for (const std::string& id : std::array<std::string, 5>{
             "", "Bad name", "a/b", std::string("a\0b", 3), "Trainer_1.0-B"}) {
        rejects([&] { registry.add({id, Seat::ai_only, 0}); }, "bad or duplicate ID");
    }

    for (const Aircraft& aircraft : std::array<Aircraft, 4>{{
             {"NoModes", Seat::player, 0},
             {"MissingNav", Seat::player, bit(Mode::search)},
             {"UnknownBit", Seat::player, 0x81},
             {"InvalidAI", Seat::ai_only, bit(Mode::navigation)},
         }}) {
        rejects([&] { registry.add(aircraft); }, "inconsistent registration accepted");
        rejects([&] { ModePanel panel(aircraft); }, "invalid seat bypassed registry");
    }
    check(registry.all().size() == 1 && registry.find("Trainer_1.0-B") &&
          registry.all().front().seat == Seat::player, "failed add changed registry");
    check(!registry.find("Trainer") && !registry.find("trainer_1.0-B"), "inexact ID");
}

void initial_pack() {
    Registry registry;
    register_initial_aircraft(registry);
    check(registry.all().size() == 65 && registry.all()[0].id=="F-20", "initial pack / default aircraft");
    check(registry.find("Lightning-F6") && registry.find("Lightning-F6")->seat==Seat::player,"Lightning pilot");
    const auto* flagon=registry.find("Su-15TM");
    check(flagon && flagon->seat==Seat::player && (flagon->modes&bit(Mode::navigation)) &&
          !(flagon->modes&bit(Mode::helmet)),"Su-15TM cockpit registration");
    const auto* delta=registry.find("Mirage-2000-5");
    check(delta && delta->seat==Seat::player && (delta->modes&bit(Mode::navigation)) &&
          registry.find("Mirage-2000C")->seat==Seat::ai_only,"different 2000-5 and C seats");
    const auto* badger=registry.find("H-6N");
    check(badger && badger->seat==Seat::player && badger->modes==bit(Mode::navigation),
          "H-6N navigation seat");
    const auto* transport=registry.find("B737-800");
    check(transport && transport->seat==Seat::player && transport->modes==bit(Mode::navigation),
          "737-800 civil captain seat");
    const auto* stratofortress=registry.find("B-52H");
    check(stratofortress && stratofortress->seat==Seat::player && stratofortress->modes==bit(Mode::navigation),
          "B-52H five station transport instruments");
    const auto* gale=registry.find("J-12");
    check(gale && gale->seat==Seat::player && gale->modes==(bit(Mode::navigation)|bit(Mode::seeker)),
          "Nanchang optical seat without a radar");
    for (const char* id : {"F-5E", "MiG-21bis", "F-104G", "C-130H", "Trident-1E", "Tu-154", "An-22"}) {
        const auto* ai = registry.find(id);
        check(ai && ai->seat == Seat::ai_only && ai->modes == 0, "missing AI-only seat");
        rejects([&] { ModePanel panel(*ai); }, "player can enter an AI aircraft");
    }
    const auto* mig = registry.find("MiG-29A");
    const auto* tiger = registry.find("F-20");
    const auto* j7 = registry.find("J-7G");
    check(mig && tiger && j7 && j7->seat == Seat::player, "missing player aircraft");
    ModePanel a(*mig), b(*tiger);
    check(a.selected() == Mode::navigation && b.selected() == Mode::navigation,
          "initial mode must be navigation");

    constexpr std::array slots{Mode::navigation, Mode::search, Mode::vertical,
                               Mode::boresight, Mode::helmet, Mode::seeker, Mode::ground};
    for (int slot = 1; slot <= 7; ++slot) {
        const auto expected = slots[slot - 1];
        check(bit(expected) == (1u << (slot - 1)), "wrong capability bit");
        check(a.select(slot) && a.selected() == expected, "MiG-29A slot mapping");
        const auto previous = b.selected();
        const bool available = slot != 5;
        check(b.select(slot) == available, "F-20 capability mask");
        check(b.selected() == (available ? expected : previous), "F-20 selection state");
    }
    for (const int slot : {std::numeric_limits<int>::min(), -1, 0, 8, 257,
                           std::numeric_limits<int>::max()}) {
        check(!a.select(slot) && a.selected() == Mode::ground, "slot outside 1-7");
    }
    check(!bit(static_cast<Mode>(0)) && !bit(static_cast<Mode>(8)) &&
          !bit(static_cast<Mode>(255)), "out-of-range mode has a bit");
}

void plugin_lifetime() {
    const auto create_panel = [] {
        Registry temporary;
        temporary.add({"Trainer", Seat::player, bit(Mode::navigation) | bit(Mode::ground)});
        return ModePanel(temporary.all().front());
    };
    auto panel = create_panel();
    check(panel.select(7) && !panel.select(2) && panel.selected() == Mode::ground,
          "panel did not retain plugin capabilities");
}

} // namespace

int main() {
    try {
        registry_validation();
        initial_pack();
        plugin_lifetime();
    } catch (const std::exception& error) {
        std::cerr << "aircraft_test failed: " << error.what() << '\n';
        return 1;
    }
    return 0;
}
