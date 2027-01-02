// SPDX-License-Identifier: GPL-3.0-or-later
// Pitch at which the tail of each type meets a level runway while its main
// wheels stand on it, with the struts hanging free and at rest. Types with a
// source in data/tail-angles.json must stay within the gap recorded there.
//   tail_angles ROOT
#include <aircombat/flight.hpp>
#include <aircombat/motion.hpp>
#include <aircombat/structure.hpp>
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <filesystem>
#include <fstream>
#include <string>
#include <json.hpp>
using namespace aircombat;
namespace {
struct Angles {double extended=90.,still=90.,aft=0.;};
Angles measure(const Airframe& spec){
    Angles out;
    for(const auto& cell:collision_skin(Structure(spec),FlightState{},1.)){
        if(gear_part_id(cell.bounds.part) || cell.rotor>=0)continue;
        for(const auto& v:cell.point){
            const double back=v.z-spec.main_x_m;
            if(back<1.)continue;
            const double free=std::atan2(v.y+spec.gear_height_m,back)/radians;
            if(free<out.extended){out.extended=free;out.aft=back;}
            out.still=std::min(out.still,std::atan2(v.y+spec.gear_height_m-spec.reference_compression_m,back)/radians);
        }
    }
    return out;
}
}
int main(int argc,char** argv){
    std::filesystem::current_path(argc>1?argv[1]:".");
    const auto fleet=nlohmann::json::parse(std::ifstream("data/fleet.json"));
    const auto table=nlohmann::json::parse(std::ifstream("data/tail-angles.json")).at("aircraft");
    int failed=0;
    for(const auto& [id,entry]:table.items())if(!fleet.contains(id)){std::printf("FAILED %s is not in the fleet\n",id.c_str());++failed;}
    for(const auto& [id,entry]:fleet.items()){
        const auto a=measure(airframe(id));
        std::printf("%-14s %5.1f deg extended %5.1f at rest, %5.1f m aft of the wheels",id.c_str(),a.extended,a.still,a.aft);
        if(!std::isfinite(a.extended+a.still) || a.extended>=90. || a.still<=0. || a.still>=a.extended){std::printf("  FAILED no tail clearance");++failed;}
        if(table.contains(id))for(const auto& row:table.at(id)){
            const auto struts=row.at("struts").get<std::string>();
            const double built=struts=="extended"?a.extended:a.still,gap=built-row.at("deg").get<double>();
            std::printf("  | %s %.1f, off by %+.2f",struts.c_str(),row.at("deg").get<double>(),gap);
            if(std::abs(gap)>row.at("gap_deg").get<double>()){std::printf(" FAILED");++failed;}
        }
        std::printf("\n");
    }
    return failed?1:0;
}
