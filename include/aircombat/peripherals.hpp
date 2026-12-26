// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <array>
#include <cstdint>
#include <memory>
#include <span>
#include <string>

namespace aircombat {
// Eight independent DirectInput-style position axes, 128 buttons, four
// hats. Reads are strictly local. No force-feedback writes or grabs.
struct StickState {
    std::string name,key;
    unsigned axes_mask=0;
    std::array<float,8> axes{};
    std::array<unsigned char,128> buttons{};
    std::array<int,4> hats{-1,-1,-1,-1};
    bool ready=false;
};
class Peripherals {
public:
    explicit Peripherals(std::uintptr_t window);
    ~Peripherals();
    Peripherals(const Peripherals&)=delete;
    Peripherals& operator=(const Peripherals&)=delete;
    void refresh();
    std::span<const StickState> sample();
private:
    struct Impl;
    std::unique_ptr<Impl> impl;
};
} // namespace aircombat
