// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/airfields.hpp>
#include <algorithm>
#include <cmath>
#include <iostream>
#include <stdexcept>

using namespace aircombat;
namespace {
void require(bool ok,const char* msg) { if(!ok) throw std::runtime_error(msg); }
}
int main(int argc,char** argv) {
    if (argc!=2) return 2;
    try {
        Terrain t(argv[1]);
        require(!t.contains(29,121) && !t.contains(23,125) && t.contains(21,115),"edge bounds");
        double seam=0, coarse_error=0, runway_error=0;
        for (int i=0;i<8;++i) for (int j=0;j<10;++j) {
            const double lat=21+i,lon=115+j;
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
        require(runways().size()==15 && runway_error < .001,"runway level");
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
        try { Terrain bad(std::vector<std::uint8_t>{1,2,3}); return 1; }
        catch (const std::runtime_error&) {}
    } catch (const std::exception& e) {
        std::cerr<<e.what()<<'\n';
        return 1;
    }
}
