// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/rotor.hpp>
#include <iterator>
#include <map>
#include <mutex>
#include <string>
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

namespace aircombat::cycle {
const Map* map(std::string_view id){
    static std::mutex gate;
    static std::map<std::string,Map,std::less<>> built;
    const std::lock_guard lock(gate);
    if(const auto at=built.find(id);at!=built.end())return &at->second;
    const auto* f=rotor::fit(id);
    if(!f)return nullptr;
    return &built.emplace(std::string(id),Map(f->plant())).first->second;
}
} // namespace aircombat::cycle
