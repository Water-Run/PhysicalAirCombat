// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/rotor.hpp>
#include <iterator>
#include <vector>

namespace aircombat::rotor {
namespace {
#include "aircraft/rotors.inc"
const std::vector<Design>& designs(){
    static const std::vector<Design> list(std::begin(fits),std::end(fits));
    return list;
}
} // namespace
const Fit* fit(std::string_view id){
    for(const auto& f:fits)if(f.id==id)return &f;
    return nullptr;
}
const Design* design(std::string_view id){
    for(const auto& d:designs())if(d.fit.id==id)return &d;
    return nullptr;
}
} // namespace aircombat::rotor
