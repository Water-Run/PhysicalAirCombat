// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <fstream>
#include <stdexcept>
#include <string>
#include <unordered_map>
#include <vector>

namespace aircombat::housing {

using Block=std::array<float,10>;
// Compact relocation records are keyed to original BL01 rows. A district
// can have no overlay, and measured footprints are never displaced.
// Positions, yaw and height are stored once for drawing and contacts.
struct Plan {
    uint32_t id{},first{},count{};
    Block source{};
    float top=0.,reach=0.;
};
struct Lots {
    std::vector<uint8_t> codes;
    std::vector<Plan> changes;
    std::vector<Block> buildings;
    size_t size() const{return codes.size();}
    uint8_t operator[](size_t i)const{return codes[i];}
    auto at_or_after(uint32_t index) const{
        return std::lower_bound(changes.begin(),changes.end(),index,
            [](const Plan& p,uint32_t i){return p.id<i;});
    }
    const Plan* plan(uint32_t index,const Block& original)const{
        if(changes.empty() || original[9]!=1.f)return nullptr;
        const auto it=at_or_after(index);
        // A local scenery replacement can keep the original row count.
        // Do not substitute a plan if any input field changed.
        return it!=changes.end() && it->id==index && it->source==original?&*it:nullptr;
    }
    void enlarge(uint32_t first,uint32_t count,float& top,float& reach)const{
        if(changes.empty())return;
        for(auto it=at_or_after(first);it!=changes.end()&&it->id<first+count;++it){
            top=std::max(top,it->top);
            reach=std::max(reach,it->reach);
        }
    }
};


// Indexed by the original BL01 row so that replacements, rail clearance
// and roof contacts agree even when several records in a page are omitted.
class Index {
    std::unordered_map<std::string,Lots> zones_;
    static uint32_t count(std::istream& file){
        uint32_t n=0;
        if(!file.read(reinterpret_cast<char*>(&n),4))throw std::runtime_error("Truncated housing index");
        return n;
    }
    static Block read_block(std::istream& in){
        Block item{};
        if(!in.read(reinterpret_cast<char*>(item.data()),sizeof(item)) ||
           !std::all_of(item.begin(),item.end(),[](float x){return std::isfinite(x)&&std::abs(x)<120000.f;}) ||
           item[9]!=1.f || item[3]<=0.f || item[4]<=0.f || item[5]<=0.f)
            throw std::runtime_error("Invalid housing block");
        return item;
    }
    void read_plans(const std::string& path){
        std::ifstream file(path,std::ios::binary);
        if(!file)return;
        if(count(file)!=0x31305048u)throw std::runtime_error("Unknown housing overlay"); // HP01
        const auto n=count(file);
        if(n>zones_.size())throw std::runtime_error("Unexpected housing overlay regions");
        size_t total=0;
        for(uint32_t i=0;i<n;++i){
            const int length=file.get();
            if(length<=0 || length>55)throw std::runtime_error("Invalid housing overlay name");
            std::string name(length,' ');
            file.read(name.data(),length);
            const auto base=count(file),changed=count(file);
            auto zone=zones_.find(name);
            if(zone==zones_.end() || zone->second.size()!=base || changed>base || !changed ||
               !zone->second.changes.empty())throw std::runtime_error("Stale housing overlay");
            auto& lots=zone->second;
            lots.changes.reserve(changed);
            for(uint32_t j=0;j<changed;++j){
                Plan p{};
                p.id=count(file);
                p.count=count(file);
                if(p.id>=base || (j && p.id<=lots.changes.back().id) || p.count>64 ||
                   lots.codes[p.id]==255 || (total+=p.count)>1600000u)
                    throw std::runtime_error("Invalid housing overlay row");
                p.source=read_block(file);
                p.first=static_cast<uint32_t>(lots.buildings.size());
                for(uint32_t k=0;k<p.count;++k){
                    const auto item=read_block(file);
                    const auto span=std::hypot(item[0]-p.source[0],item[1]-p.source[1])+
                                    .5f*std::hypot(item[3],item[5]);
                    if(span>244.f || item[4]>148.f || item[2]<0.f || item[2]>4200.f ||
                       item[7]!=-1.f || item[8]<0.f || item[8]>1.f)
                        throw std::runtime_error("Housing outside its registered cell");
                    p.reach=std::max(p.reach,span+.6f);
                    p.top=std::max(p.top,item[2]+item[4]+2.5f);
                    lots.buildings.push_back(item);
                }
                lots.changes.push_back(p);
            }
        }
        if(file.peek()!=std::char_traits<char>::eof())throw std::runtime_error("Unexpected housing overlay data");
    }
public:
    void open(const std::string& path){
        zones_.clear();
        std::ifstream file(path,std::ios::binary);
        if(!file)return; // Legacy maps and isolated terrain fixtures.
        if(count(file)!=0x31304842u)throw std::runtime_error("Unknown housing format"); // BH01
        const auto n=count(file);
        if(n>5000)throw std::runtime_error("Invalid housing region count");
        unsigned long long total=0;
        for(uint32_t i=0;i<n;++i){
            const int length=file.get();
            if(length<1 || length>55)throw std::runtime_error("Invalid housing region");
            std::string name(length,' ');
            file.read(name.data(),length);
            const auto size=count(file);
            total+=size;
            if(!size || size>2000000 || total>32000000 || zones_.contains(name))
                throw std::runtime_error("Invalid housing page");
            auto& codes=zones_[name].codes;
            codes.resize(size);
            if(!file.read(reinterpret_cast<char*>(codes.data()),size))
                throw std::runtime_error("Truncated housing page");
        }
        if(file.peek()!=std::char_traits<char>::eof())throw std::runtime_error("Unexpected housing data");
        if(path.ends_with("housing.bin"))read_plans(path.substr(0,path.size()-11)+"neighbourhoods.bin");
    }
    const Lots* find(const std::string& key,size_t count) const {
        const auto it=zones_.find(key);
        if(it==zones_.end())return nullptr;
        if(it->second.size()!=count)throw std::runtime_error("Stale housing index for "+key);
        return &it->second;
    }
};

// Only generated homes may change. Keep the measured footprint and all
// pre-existing approach restrictions. Each bit in the upper half names a
// neighbouring house or rear wing whose lot passed the offline checks.
// Coordinates are in the local street frame. See tools/housing.py.
template<class Emit>
inline void emit(Block row,uint8_t code,Emit write){
    if(!code || row[9]!=1.f){write(row);return;}
    if(code==255)return; // public garden or athletics ground
    if(const int levels=code&15){
        row[4]=std::min(row[4],.9f+3.16f*levels);
        if(row[4]<19.f)row[7]=0.f;
    }
    write(row);
    if(code<16)return;
    const float c=std::cos(row[6]),s=std::sin(row[6]);
    for(unsigned side=0;side<4;++side){
        if(!(code&(16u<<side)))continue;
        Block wing=row;
        const float sign=side%2?1.f:-1.f;
        const float seed=std::fmod(row[8]+(.2764f+.1597f*side),1.f);
        const float w=side<2?7.5f:std::min(9.5f,.8f*row[3]);
        const float d=side<2?std::min(10.5f,.92f*row[5]):6.8f;
        const float x=side<2?sign*(.5f*(row[3]+w)+.85f):sign*.37f*(row[3]-w);
        const float z=side<2?sign*.27f*(row[5]-d):sign*(.5f*(row[5]+d)+2.2f);
        wing[0]+=c*x+s*z;wing[1]+=c*z-s*x;
        wing[3]=w;wing[5]=d;
        wing[4]=std::min(row[4],.9f+3.16f*(1.f+std::floor(seed*(side<2?4.f:2.f))));
        wing[7]=0.f;wing[8]=seed;
        write(wing);
    }
}

template<class Emit>
inline void emit_at(const Block& row,const Lots* lots,uint32_t index,Emit write){
    if(lots){
        if(const auto* update=lots->plan(index,row)){
            for(uint32_t j=0;j<update->count;++j)write(lots->buildings[update->first+j]);
            return;
        }
    }
    emit(row,lots?(*lots)[index]:0,write);
}
} // namespace aircombat::housing
