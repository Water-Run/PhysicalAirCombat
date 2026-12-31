// SPDX-License-Identifier: GPL-3.0-or-later
// Prints one digest per degree cell of what the simulation reads from the
// installed map: elevation, water, overview and every contact solid. Compare
// two runs to show that a change of storage left a region untouched.
#include <aircombat/scenery.hpp>
#include <aircombat/terrain.hpp>
#include <json.hpp>
#include <array>
#include <bit>
#include <cmath>
#include <cstdint>
#include <fstream>
#include <iomanip>
#include <iostream>
#include <random>
#include <map>

namespace {
using namespace aircombat;
struct Digest {
    std::uint64_t h=1469598103934665603ULL;
    void word(std::uint64_t v){for(int i=0;i<8;++i){h^=(v>>(8*i))&255U;h*=1099511628211ULL;}}
    void add(double v){word(std::bit_cast<std::uint64_t>(v));}
    void add(Vec v){add(v.x);add(v.y);add(v.z);}
};
void add(Digest& d,const SkinCell& c){
    d.word(std::uint64_t(c.bounds.part));
    d.add(c.bounds.center);d.add(c.bounds.half);
    for(const auto& p:c.point)d.add(p);
    d.add(c.area);d.add(c.depth);
}
}

int main(int argc,char** argv){
    if(argc<2)return 2;
    try{
        const std::string root=argv[1];
        const int samples=argc>2?std::stoi(argv[2]):60;
        Terrain ground(root+"/terrain/strait.acd");
        std::cout<<std::hex<<std::setfill('0');
        auto line=[](const char* what,int lon,int lat,const Digest& d,std::size_t n){
            std::cout<<what<<" E"<<std::dec<<lon<<" N"<<lat<<" "<<std::hex<<std::setw(16)<<d.h<<std::dec<<" "<<n<<'\n';
        };
        for(int lat=20;lat<30;++lat)for(int lon=112;lon<126;++lon){
            Digest d;
            for(int i=0;i<83;++i)for(int j=0;j<83;++j){
                const double y=lat+(i+.31)/83.,x=lon+(j+.17)/83.;
                d.word(ground.contains(y,x));
                d.add(ground.elevation(y,x));d.add(ground.surface(y,x));
                d.add(ground.overview(y,x));d.word(ground.river(y,x));
            }
            line("ground",lon,lat,d,83*83);
            Digest grid;
            const auto heights=ground.region(lon,lat,1,1);
            for(float v:heights)grid.word(std::bit_cast<std::uint32_t>(v));
            line("region",lon,lat,grid,heights.size());
        }
        for(bool margin:{false,true}){
            Digest d;
            const auto v=ground.coarse(margin);
            for(float q:v)d.word(std::bit_cast<std::uint32_t>(q));
            line(margin?"horizon":"overview",0,0,d,v.size());
        }
        std::ifstream file(root+"/city/districts.json");
        std::map<std::pair<int,int>,std::vector<std::array<double,4>>> cells;
        for(const auto& z:nlohmann::json::parse(file)){
            const double lat=z.at("lat"),lon=z.at("lon");
            cells[{int(std::floor(lon)),int(std::floor(lat))}].push_back({lat,lon,z.at("width"),z.at("height")});
        }
        std::ifstream sites(root+"/city/landmarks.json");
        if(sites)for(const auto& z:nlohmann::json::parse(sites).at("sites")){
            const double lat=z.at("lat"),lon=z.at("lon");
            cells[{int(std::floor(lon)),int(std::floor(lat))}].push_back({lat,lon,300.,300.});
        }
        for(const auto& [key,zones]:cells){
            // A fresh scene per cell keeps only this cell's pages resident.
            Scenery scene(root+"/fdm",0);
            std::mt19937 random(unsigned(key.first*1000+key.second));
            auto unit=[&]{return random()/4294967296.;};
            Digest d;std::size_t count=0;
            std::vector<SkinCell> out;
            for(int i=0;i<samples;++i){
                const auto& z=zones[random()%zones.size()];
                Geo at{z[0]+(unit()-.5)*z[3]/110700.,z[1]+(unit()-.5)*z[2]/100000.,0.};
                at.alt=ground.surface(at.lat,at.lon)+(i%3==0?2.:i%3==1?18.:70.);
                out.clear();
                scene.nearby(at,i%5==0?900.:120.,out);
                for(const auto& c:out)add(d,c);
                count+=out.size();
            }
            line("solids",key.first,key.second,d,count);
        }
        return 0;
    }catch(const std::exception& e){std::cerr<<e.what()<<'\n';return 1;}
}
