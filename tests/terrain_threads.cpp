// SPDX-License-Identifier: GPL-3.0-or-later
// Multiple aircraft can sample the same cache while a region is decoded.
#include <aircombat/terrain.hpp>

#include <atomic>
#include <cstdio>
#include <exception>
#include <string>
#include <thread>
#include <vector>

using aircombat::Terrain;

int main(int argc,char** argv){
    if(argc!=2)return 2;
    Terrain atlas(std::string(argv[1])+"/terrain/strait.acd");
    struct Corner{int lon,lat;};
    const Corner corners[]={{117,23},{119,24},{120,25},{118,25}};
    std::vector<std::vector<float>> regions;
    for(const auto& c:corners)regions.push_back(atlas.region(c.lon,c.lat,2,2));
    // Points on six pages, more than the four the owner keeps.
    std::vector<std::pair<double,double>> points;
    std::vector<double> heights;
    for(int i=0;i<240;++i)points.emplace_back(23.03+.0117*(i*37%240),117.04+.0121*(i*101%240));
    for(const auto& p:points)heights.push_back(atlas.elevation(p.first,p.second));

    std::atomic<bool> stop{false};
    std::atomic<int> copies{0},bad_copies{0},failed_copies{0};
    std::vector<std::thread> readers;
    for(int actor=1;actor<4;++actor)readers.emplace_back([&,actor]{
        try{
            for(size_t k=0;k<points.size();++k){
                const auto i=(k+actor*53)%points.size();
                const auto& p=points[i];
                if(atlas.elevation(p.first,p.second)!=heights[i])++bad_copies;
            }
        }catch(const std::exception&){++failed_copies;}
    });
    std::thread loader([&]{
        for(int k=0;k<24;++k){
            try{
                const auto& c=corners[k%4];
                if(atlas.region(c.lon,c.lat,2,2)!=regions[k%4])++bad_copies;
            }catch(const std::exception&){++failed_copies;}
            ++copies;
        }
        stop=true;
    });
    long samples=0,bad=0,failed=0;
    do for(std::size_t i=0;i<points.size();++i){
        try{
            if(atlas.elevation(points[i].first,points[i].second)!=heights[i])++bad;
        }catch(const std::exception&){++failed;}
        ++samples;
    }while(!stop);
    loader.join();
    for(auto& reader:readers)reader.join();
    if(atlas.resident()>4)return 1;
    std::printf("%d regions: %d wrong, %d failed. %ld samples: %ld wrong, %ld failed.\n",
        copies.load(),bad_copies.load(),failed_copies.load(),samples,bad,failed);
    if(bad_copies || failed_copies || bad || failed)return 1;
    std::puts("Loader and owner threads agree with one thread");
}
