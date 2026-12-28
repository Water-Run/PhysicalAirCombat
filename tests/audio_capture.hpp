// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <aircombat/acoustics.hpp>
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <filesystem>
#include <fstream>
#include <stdexcept>

namespace sound_test {
// Write the mix at its actual level. No host sound device, normalisation or
// external encoder is involved. This also works on big-endian test hosts.
inline void write_wav(const std::filesystem::path& path,std::span<const aircombat::audio::Stereo> samples) {
    std::filesystem::create_directories(path.parent_path());
    std::ofstream out(path,std::ios::binary);
    if(!out || samples.size()>0x3ffffff0)throw std::runtime_error("Cannot create test WAV");
    auto word=[&](std::uint32_t x){out.put(char(x&255));out.put(char((x>>8)&255));};
    auto wide=[&](std::uint32_t x){word(x);word(x>>16);};
    const auto length=std::uint32_t(samples.size()*4);
    out.write("RIFF",4);wide(36+length);out.write("WAVEfmt ",8);wide(16);word(1);word(2);
    wide(aircombat::audio::sample_rate);wide(aircombat::audio::sample_rate*4);
    word(4);word(16);out.write("data",4);wide(length);
    for(const auto& frame:samples)for(float value:{frame.left,frame.right}){
        if(!std::isfinite(value) || std::abs(value)>.904f)throw std::runtime_error("Invalid PCM");
        word(std::uint16_t(std::lround(std::clamp(value,-1.f,1.f)*32767.f)));
    }
    if(!out)throw std::runtime_error("Cannot finish test WAV");
}
} // namespace sound_test
