// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/airfields.hpp>
#include <json.hpp>
#include <algorithm>
#include <array>
#include <cmath>
#include <iostream>
#include <fstream>
#include <filesystem>
#include <stdexcept>

using namespace aircombat;
namespace {
void require(bool ok,const char* msg) { if(!ok) throw std::runtime_error(msg); }
}
int main(int argc,char** argv) {
    if (argc!=2) return 2;
    try {
        Terrain t(argv[1]);
        std::array<unsigned char,12> header{};
        std::ifstream atlas(argv[1],std::ios::binary);
        require(bool(atlas.read(reinterpret_cast<char*>(header.data()),header.size())),"atlas extent");
        auto word=[&](int n){return int(header[n])+(int(header[n+1])<<8);};
        const int west=word(4),south=word(6),nx=word(8),ny=word(10);
        double north=south+ny;
        std::ifstream band(std::filesystem::path(argv[1]).parent_path()/"approach.band",std::ios::binary);
        if(band) {
            require(bool(band.read(reinterpret_cast<char*>(header.data()),header.size())) &&
                    word(4)==west && word(6)==south+ny && word(8)==nx &&
                    word(10)>0 && word(10)<=900,"approach extent");
            north+=word(10)/900.;
        }
        // The one definition of the map decides how far the atlas must reach.
        std::ifstream definition(std::filesystem::path(argv[1]).parent_path()/"../strait.json");
        const auto frame=nlohmann::json::parse(definition).at("bounds_deg");
        const int east=frame.at("east");
        require(west==frame.at("west").get<int>() && west+nx==east &&
                south==frame.at("south").get<int>() && south+ny==frame.at("north").get<int>() &&
                !t.contains(north,121) && t.contains(north-.001,121) && !t.contains(23,east) &&
                t.contains(south,west) && !t.contains(south,west-.001),"edge bounds");
        double seam=0, coarse_error=0, runway_error=0;
        for (int i=0;i<ny;++i) for (int j=0;j<nx;++j) {
            const double lat=south+i,lon=west+j;
            for (int index=0;index<900;index+=12) {
                const double u=index/900.;
                const double v=t.elevation(lat+u,lon+u);
                coarse_error=std::max(coarse_error,std::abs(v-t.overview(lat+u,lon+u)));
                if (j>0) seam=std::max(seam,std::abs(t.elevation(lat+u,lon)-t.elevation(lat+u,lon-1.e-10)));
                if (i>0) seam=std::max(seam,std::abs(t.elevation(lat,lon+u)-t.elevation(lat-1.e-10,lon+u)));
            }
        }
        require(t.resident()==4 && seam<.001 && coarse_error<.001, "page continuity");
        for(const auto& site:runways()){
            for(int i=0;i<=20;++i) for(double side : {-1.,0.,1.}) {
                double forward=site.length_m*i/20.;
                auto g=site.point(forward,side*site.width_m*.5);
                auto local=site.position(g);
                require(std::abs(local.north-forward)<.01 && std::abs(local.east-side*site.width_m*.5)<.01,
                        "threshold conversion");
                const auto error=std::abs(t.surface(g.lat,g.lon)-site.threshold.alt);
                runway_error=std::max(runway_error,error);
            }
        }
        std::cout<<"runways="<<runways().size()<<" max deviation="<<runway_error
                 <<" seam="<<seam<<" overview="<<coarse_error<<'\n';
        require(runways().size()>=44 && runway_error < .001,"runway level");
        for (const auto& site:runways()) {
            // A newly built coastal strip may overlay both an old water
            // mask and an island patch. Check the live contacts explicitly.
            for (double along=0.;along<=site.length_m;along+=8.)
                for (double side : {-1.,-.5,0.,.5,1.}) {
                    auto g=site.point(along,side*site.width_m*.5);
                    if (t.river(g.lat,g.lon) || std::abs(t.elevation(g.lat,g.lon)-g.alt)>.001) {
                        std::cerr<<site.airport<<' '<<site.number<<" at "<<along
                                 <<" m: elevation "<<t.elevation(g.lat,g.lon)
                                 <<", water="<<t.river(g.lat,g.lon)<<'\n';
                        throw std::runtime_error("runway contact mismatch");
                    }
                }
        }
        require(runways().front().airport=="YIXU" && runways().front().length_m==2400,
                "Fuzhou Yixu is the default");
        require(t.surface(23.47,120.956)>3300, "Yushan high ground");
        require(t.elevation(24.0,119.1)<0, "strait water");
        // The old DEM put open water between the islands several metres
        // above sea level. Sample the physical surface and render grid.
        require(t.surface(24.454,118.046)==0. && t.surface(24.444,118.045)==0., "west channel");
        require(t.surface(24.467,118.057)==0. && t.surface(24.48,118.224)==0., "bay channels");
        require(t.surface(24.450,118.061)>2., "Gulangyu land");
        const auto bay=t.region(118,24,1,1);
        require(bay[409*901+41]<0. && bay[405*901+55]>0., "bay in render grid");
        require(t.elevation(23.57,119.63)>0, "Penghu");
        require(t.elevation(22.047,121.548)>0, "Lanyu");
        require(t.elevation(27.84,117.73)>400, "Wuyi hills");
        const auto& strip=runways().front();
        const auto middle=strip.point(.5*strip.length_m),beside=strip.point(.5*strip.length_m,strip.width_m);
        require(t.soil(middle.lat,middle.lon)==Soil::paved && t.soil(beside.lat,beside.lon)!=Soil::paved,"runway edge");
        require(t.soil(27.84,117.73)==Soil::forest,"Wuyi woodland");
        require(t.soil(25.047,121.517)==Soil::built,"Taipei streets");
        require(t.soil(10.,100.)==Soil::field,"ground beyond the table");
        try { Terrain bad(std::vector<std::uint8_t>{1,2,3}); return 1; }
        catch (const std::runtime_error&) {}
    } catch (const std::exception& e) {
        std::cerr<<e.what()<<'\n';
        return 1;
    }
}
