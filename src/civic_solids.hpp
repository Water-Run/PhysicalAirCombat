// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <aircombat/scenery.hpp>
#include <aircombat/terrain.hpp>
#include "shards.hpp"
#include <json.hpp>
#include <algorithm>
#include <cmath>
#include <fstream>
#include <limits>
#include <stdexcept>
#include <unordered_map>

namespace aircombat::detail {
// Authored structures do not depend on visual LOD. Spatially bin the site
// origins once per dataset. Keep every hull in its local tangent frame.
class CivicSolids {
    using Json=nlohmann::json;
    struct Chunk {
        Vec center,half;
    };
    static constexpr size_t hulls_per_chunk=24;
    struct Cluster {
        Geo origin;
        Vec offset{},half{};
        std::vector<SkinCell> solids;
        std::vector<Chunk> chunks;
    };
    std::unordered_map<int,std::vector<size_t>> lookup_;
    std::vector<Cluster> groups_;
    size_t total_=0;

    static int cell(double component) { return int(std::floor(component*16.)); }
    static int address(int x,int z) { return x*4096+z; }

    void add(const Json& entry,std::ifstream* binary,const Chart& chart){
        const Geo origin{entry.at("lat").get<double>(),entry.at("lon").get<double>(),
                         entry.at("base").get<double>()};
        if(!(chart.contains(origin.lat,origin.lon) && origin.alt>=-100. && origin.alt<=6000.))
            throw std::runtime_error("Invalid landmark anchor");
        const auto n=binary?entry.at("solids").at(1).get<size_t>():entry.at("hulls").size();
        if(n>20000 || total_+n>150000)throw std::runtime_error("Too many civic solids");
        if(!n)return;
        total_+=n;
        auto& group=groups_.emplace_back();
        group.origin=origin;
        group.solids.reserve(n);
        if(binary)binary->seekg(entry.at("solids").at(0).get<std::streamoff>());
        Vec lo{10000.,10000.,10000.},hi=-lo;
        for(size_t i=0;i<n;++i){
            auto& box=group.solids.emplace_back();
            if(binary){
                std::array<float,24> points;
                if(!binary->read(reinterpret_cast<char*>(points.data()),sizeof(points)))
                    throw std::runtime_error("Truncated landmark solids");
                for(int k=0;k<8;++k)box.point[k]={points[k*3],points[k*3+1],points[k*3+2]};
            }else{
                const auto& v=entry.at("hulls").at(i);
                if(v.size()!=8)throw std::runtime_error("Invalid bridge frame");
                for(int k=0;k<8;++k){
                    const auto& p=v.at(k);
                    box.point[k]={p.at(0).get<double>(),p.at(1).get<double>(),p.at(2).get<double>()};
                }
            }
            for(const auto& v:box.point){
                if(!v.finite() || std::abs(v.x)>6000. || std::abs(v.z)>6000. || std::abs(v.y)>1000.)
                    throw std::runtime_error("Invalid landmark hull");
                lo.x=std::min(lo.x,v.x);lo.y=std::min(lo.y,v.y);lo.z=std::min(lo.z,v.z);
                hi.x=std::max(hi.x,v.x);hi.y=std::max(hi.y,v.y);hi.z=std::max(hi.z,v.z);
            }
            box.fit(int(binary?SolidKind::footprint:SolidKind::pier));
        }
        // Consecutive cells generally belong to one wing, platform or
        // bay. Bound short spans in archive order so that every contact
        // seen by the solver still arrives in exactly the same order.
        if(n>=4*hulls_per_chunk){
            group.chunks.reserve((n+hulls_per_chunk-1)/hulls_per_chunk);
            for(size_t i=0;i<n;i+=hulls_per_chunk){
                Vec lower=hi,upper=lo;
                const size_t end=std::min(i+hulls_per_chunk,n);
                for(size_t j=i;j<end;++j){
                    const auto& box=group.solids[j].bounds;
                    const auto a=box.center-box.half,b=box.center+box.half;
                    lower={std::min(lower.x,a.x),std::min(lower.y,a.y),std::min(lower.z,a.z)};
                    upper={std::max(upper.x,b.x),std::max(upper.y,b.y),std::max(upper.z,b.z)};
                }
                // Only the coarse reject gets a rounding allowance.
                group.chunks.push_back({(upper+lower)*.5,(upper-lower)*.5+Vec{1.e-7,1.e-7,1.e-7}});
            }
        }
        group.offset=(hi+lo)*.5;
        group.half=(hi-lo)*.5;
        // Match the existing scene's one-kilometre query margin.
        const double dx=(std::max(std::abs(lo.x),std::abs(hi.x))+1100.)/95500.;
        const double dz=(std::max(std::abs(lo.z),std::abs(hi.z))+1100.)/110000.;
        for(int x=cell(origin.lon-dx);x<=cell(origin.lon+dx);++x)
            for(int z=cell(origin.lat-dz);z<=cell(origin.lat+dz);++z)
                lookup_[address(x,z)].push_back(groups_.size()-1);
    }

public:
    Json open(const std::string& directory,const Chart& chart){
        Json zones=Json::object();
        std::ifstream catalogue(directory+"landmarks.json");
        if(catalogue){
            auto doc=Json::parse(catalogue);
            if(doc.at("format")!=1)throw std::runtime_error("Invalid landmark archive");
            // A site names its shard. The undivided archive has no parts.
            std::vector<std::ifstream> parts;
            for(const auto& path:shard_paths(directory,"landmarks.lmk")){
                auto& stream=parts.emplace_back(path,std::ios::binary);
                std::array<char,4> label{};
                if(!stream.read(label.data(),4) || std::string_view(label.data(),4)!="LM01")
                    throw std::runtime_error("Invalid landmark archive");
            }
            for(const auto& site:doc.at("sites"))add(site,&parts.at(site.value("part",0U)),chart);
            zones=std::move(doc.at("zones"));
        }
        std::ifstream bridges(directory+"bridge-markers.json");
        if(bridges){
            const auto doc=Json::parse(bridges);
            if(doc.at("format")!=1)throw std::runtime_error("Invalid bridge frame inventory");
            for(const auto& group:doc.at("sites"))add(group,nullptr,chart);
        }
        return zones;
    }

    void collect(Geo center,double range,std::vector<SkinCell>& out)const{
        auto query=[&](const Cluster& site){
            // Most nearby residential clusters are below the aircraft.
            // Eliminate them before evaluating tangent-frame trigonometry.
            // Conservative degree scales cover the whole strait.
            if(std::abs(center.alt-site.origin.alt-site.offset.y)>range+site.half.y ||
               std::abs(center.lon-site.origin.lon)*95500.>range+std::abs(site.offset.x)+site.half.x ||
               std::abs(center.lat-site.origin.lat)*110000.>range+std::abs(site.offset.z)+site.half.z)return;
            const auto eye=Vec::between(site.origin,center);
            auto touches=[&](Vec mid,Vec extent){
                auto d=mid-eye;
                return std::abs(d.y)<=extent.y+range && std::abs(d.x)<=extent.x+range
                    && std::abs(d.z)<=extent.z+range;
            };
            if(!touches(site.offset,site.half))return;
            auto collect_range=[&](size_t first,size_t end){
                for(size_t i=first;i<end;++i){
                    const auto& hull=site.solids[i];
                    if(!touches(hull.bounds.center,hull.bounds.half))continue;
                    auto& item=out.emplace_back(hull);
                    item.bounds.center-=eye;
                    for(auto& p:item.point)p-=eye;
                }
            };
            if(site.chunks.empty()){
                collect_range(0,site.solids.size());
                return;
            }
            size_t first=0;
            for(const auto& chunk:site.chunks){
                if(touches(chunk.center,chunk.half))
                    collect_range(first,std::min(first+hulls_per_chunk,site.solids.size()));
                first+=hulls_per_chunk;
            }
        };
        if(range>1000.){for(const auto& site:groups_)query(site);return;}
        const auto k=lookup_.find(address(cell(center.lon),cell(center.lat)));
        if(k!=lookup_.end())for(auto id:k->second)query(groups_[id]);
    }
};
} // namespace aircombat::detail
