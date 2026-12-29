// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/scenery.hpp>
#include <json.hpp>
#include <algorithm>
#include <array>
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

void exercise(){
    Scenery city("data/fdm",0);
    const auto book=document("data/city/landmarks.json");
    std::ifstream geometry("data/city/landmarks.lmk",std::ios::binary);
    size_t checks=0;
    for(const auto& site:book.at("sites")){
        const Geo origin{site.at("lat"),site.at("lon"),site.at("base")};
        const std::string id=site.at("key");
        const auto& range=site.at("solids");
        const auto n=range.at(1).get<int>();
        if(!n)continue;
        const auto begin=range.at(0).get<std::streamoff>();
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
