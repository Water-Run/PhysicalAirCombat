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
using Lots=std::vector<uint8_t>;

// Indexed by the original BL01 row so that replacements, rail clearance
// and roof contacts agree even when several records in a page are omitted.
class Index {
    std::unordered_map<std::string,Lots> zones_;
    static uint32_t count(std::istream& file){
        uint32_t n=0;
        if(!file.read(reinterpret_cast<char*>(&n),4))throw std::runtime_error("Truncated housing index");
        return n;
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
            auto& codes=zones_[name];
            codes.resize(size);
            if(!file.read(reinterpret_cast<char*>(codes.data()),size))
                throw std::runtime_error("Truncated housing page");
        }
        if(file.peek()!=std::char_traits<char>::eof())throw std::runtime_error("Unexpected housing data");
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

} // namespace aircombat::housing
