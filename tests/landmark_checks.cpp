// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/scenery.hpp>
#include <json.hpp>
#include "../src/shards.hpp"
#include <algorithm>
#include <array>
#include <cmath>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <stdexcept>

namespace {
using namespace aircombat;
using Json=nlohmann::json;

void require(bool ok,const std::string& message){
    if(!ok)throw std::runtime_error(message);
}
Json document(const std::string& path){
    std::ifstream in(path);
    return Json::parse(in);
}
void probe(Scenery& city,const Geo& datum,const std::array<Vec,8>& hull,const std::string& id,SolidKind kind){
    Vec centre{};
    for(const auto& p:hull)centre+=p/8.;
    const auto start=centre.added_to(datum);
    const auto eye=Vec::between(datum,start);
    std::vector<SkinCell> cells;
    city.nearby(start,1.,cells);
    int hits=0;
    for(const auto& cell:cells){
        if(cell.bounds.part!=int(kind))continue;
        bool all=true;
        for(int i=0;i<8;++i)all&=(cell.point[i]+eye-hull[i]).length()<.03;
        hits+=all;
    }
    require(hits==1,id+": missing or duplicate support at the local frame");
}

bool same(const SkinCell& a,const SkinCell& b,Vec delta={}){
    if(a.bounds.part!=b.bounds.part)return false;
    for(int i=0;i<8;++i)if((a.point[i]-delta-b.point[i]).length()>1.e-6)return false;
    return true;
}

// A broad-phase optimisation must not reorder the solver's candidate
// contacts. Compare each large site's subsequence to an independent,
// unpartitioned scan of the source cells, including queries at corners.
size_t compare_group(Scenery& city,std::ifstream& geometry,const Geo& origin,
                     std::streamoff begin,int count,const std::string& name){
    std::vector<SkinCell> group(count);
    geometry.seekg(begin);
    for(auto& hull:group){
        std::array<float,24> p;
        require(bool(geometry.read(reinterpret_cast<char*>(p.data()),sizeof(p))),"truncated civic group");
        for(int k=0;k<8;++k)hull.point[k]={p[3*k],p[3*k+1],p[3*k+2]};
        hull.fit(int(SolidKind::footprint));
    }
    std::vector<SkinCell> cells;
    size_t compared=0;
    for(int j=0;j<18;++j){
        const auto& target=group[j*(count-1)/17];
        const auto eye=target.point[j%8].added_to(origin);
        const auto offset=Vec::between(origin,eye);
        const double range=(j%2)?.002:23.75;
        city.nearby(eye,range,cells);
        size_t current=0;
        for(const auto& hull:group){
            const auto d=hull.bounds.center-offset,h=hull.bounds.half;
            if(std::abs(d.x)>h.x+range||std::abs(d.y)>h.y+range||std::abs(d.z)>h.z+range)continue;
            while(current<cells.size()&&!same(hull,cells[current],offset))++current;
            require(current<cells.size(),name+": missing or reordered contact in group");
            ++current;
            ++compared;
        }
    }
    return compared;
}

void exercise(){
    Scenery city("data/fdm",0);
    const auto book=document("data/city/landmarks.json");
    std::vector<std::ifstream> shards;
    for(const auto& path:detail::shard_paths("data/city/","landmarks.lmk"))shards.emplace_back(path,std::ios::binary);
    size_t checks=0,compared=0;
    for(const auto& site:book.at("sites")){
        const Geo origin{site.at("lat"),site.at("lon"),site.at("base")};
        const std::string id=site.at("key");
        const auto& range=site.at("solids");
        const auto n=range.at(1).get<int>();
        if(!n)continue;
        auto& geometry=shards.at(site.value("part",0U));
        const auto begin=range.at(0).get<std::streamoff>();
        if(n>=96)compared+=compare_group(city,geometry,origin,begin,n,id);
        for(int i=0;i<n;i+=std::max(1,n/11)){
            geometry.seekg(begin+std::streamoff(96)*i);
            std::array<float,24> p;
            require(bool(geometry.read(reinterpret_cast<char*>(p.data()),sizeof(p))),"truncated landmark");
            std::array<Vec,8> hull;
            for(int k=0;k<8;++k)hull[k]={p[3*k],p[3*k+1],p[3*k+2]};
            probe(city,origin,hull,id,SolidKind::footprint);
            ++checks;
        }
        if(id=="wuta" || id=="baita" || id=="liankui"){
            auto start=origin;
            start.alt=site.at("top").get<double>()+5.;
            auto hit=city.sweep(start,{0.,-27.,0.},.08);
            require(hit.part==int(SolidKind::footprint) && hit.fraction>.0 && hit.fraction<1.,
                    id+": sweep missed tower crown");
        }
    }
    if(std::filesystem::exists("data/city/bridge-markers.json")){
        const auto bridges=document("data/city/bridge-markers.json");
        for(const auto& site:bridges.at("sites")){
            const Geo origin{site.at("lat"),site.at("lon"),site.at("base")};
            for(const auto& record:site.at("hulls")){
                std::array<Vec,8> hull;
                for(int k=0;k<8;++k){
                    const auto& p=record.at(k);
                    hull[k]={p.at(0),p.at(1),p.at(2)};
                }
                probe(city,origin,hull,site.at("key").get<std::string>(),SolidKind::pier);
                ++checks;
            }
        }
    }
    // The western quarter-degree bin contains both large coastal hubs.
    // A range just beyond 1 km uses the full district scan. For these
    // locations the next representable radius gives the same contacts.
    size_t western=0;
    for(Geo eye:std::array<Geo,4>{{{22.31260,113.92854,17.},{22.63377,113.80421,12.},
                                   {23.742,113.75,110.},{24.08,113.99995,50.}}}){
        std::vector<SkinCell> local,full;
        city.nearby(eye,1000.,local);
        city.nearby(eye,std::nextafter(1000.,1001.),full);
        require(local.size()==full.size(),"western bin candidate count");
        for(size_t i=0;i<full.size();++i)require(same(local[i],full[i]),"western bin contact order");
        western+=local.size();
    }
    std::cout<<compared<<" large-group and "<<western<<" west-edge contacts, OK\n";
    require(checks>0,"no static civic supports");
    std::cout<<book.at("sites").size()<<" sites, "<<checks<<" local hull queries, OK\n";
}
} // namespace

int main(int argc,char** argv){
    try{
        if(argc>1)std::filesystem::current_path(argv[1]);
        exercise();
        return 0;
    }catch(const std::exception& e){
        std::cerr<<"landmark check failed "<<e.what()<<'\n';
        return 1;
    }
}
