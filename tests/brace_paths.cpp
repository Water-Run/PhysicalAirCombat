// SPDX-License-Identifier: GPL-3.0-or-later
// Prints a digest of the airframe state after flight, a hard turn, damage and
// ground impact. test_brace_paths.py runs it with and without the grouped
// projection of the structure and expects the same bits.
#include <aircombat/flight.hpp>
#include <bit>
#include <cstdint>
#include <cstdio>
#include <filesystem>
using namespace aircombat;
namespace {
std::uint64_t mix(std::uint64_t h,double v){
    const auto bits=std::bit_cast<std::uint64_t>(v);
    for(int k=0;k<8;++k){h^=(bits>>(8*k))&255;h*=1099511628211ull;}
    return h;
}
void run(const char* id,Terrain& t,int hz){
    Mission m;m.weather=Weather::clear;m.physics_hz=hz;m.aircraft=id;m.seed=20;
    World w("data/fdm",t,m);
    std::uint64_t h=1469598103934665603ull;
    const auto note=[&](const char* phase){
        const auto& a=w.at(0);
        for(int i=0;i<part_count;++i){
            const auto& p=a.structure.parts()[i];
            h=mix(mix(mix(mix(h,p.stress),p.fatigue),p.residual_strain),p.fire);
        }
        const auto v=a.velocity();
        h=mix(mix(mix(mix(h,v.x),v.y),v.z),a.flight.altitude_m);
        h=mix(h,double(a.structure.broken_links()));
        std::printf("%s %d %s %016llx broken %u\n",id,hz,phase,static_cast<unsigned long long>(h),a.structure.broken_links());
    };
    w.advance(hz/2);note("level");
    w.at(0).commands.stick.pitch=.9;w.advance(hz);note("pull");
    w.fault(0,RootL,1.2);w.fault(0,Tail,.7);w.advance(hz/2);note("damaged");
    auto& a=w.at(0);
    a.flight.altitude_m-=a.flight.agl_m-40.;a.flight.agl_m=40.;
    a.enter_wreck(End::wreck);w.advance(3*hz);note("impact");
}
}
int main(int argc,char** argv){
    if(argc>1)std::filesystem::current_path(argv[1]);
    Terrain t("data/terrain/strait.acd");
    for(const char* id:{"F-15C","B737-800","J-10A"})run(id,t,120);
    run("F-20",t,540);
}
