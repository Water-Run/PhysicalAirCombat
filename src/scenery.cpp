// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/scenery.hpp>
#include <json.hpp>
#include <algorithm>
#include <bit>
#include <cmath>
#include <cstring>
#include <fstream>
#include <limits>
#include <stdexcept>
#include <unordered_map>

namespace aircombat {
namespace {
using Record=std::array<float,10>;
using Deck=std::array<float,25>;
using json=nlohmann::json;

SkinCell solid(Vec center,Vec size,const Frame& heading,SolidKind kind){
    SkinCell out;
    const Shape cube{{},size*.5,int(kind)};
    for(int i=0;i<8;++i)out.point[i]=center+heading.world(cube.corner(i));
    out.fit(int(kind));
    return out;
}
bool includes(const SkinCell& cell,Vec p,double r){
    const auto d=cell.bounds.center-p,h=cell.bounds.half;
    return std::abs(d.x)<=h.x+r && std::abs(d.y)<=h.y+r && std::abs(d.z)<=h.z+r;
}
template<class T>
T get(std::istream& in){
    static_assert(std::endian::native==std::endian::little);
    T v{};
    if(!in.read(reinterpret_cast<char*>(&v),sizeof(T)))throw std::runtime_error("Truncated municipal cell");
    return v;
}
uint32_t header(std::istream& in,const char* expected){
    const auto label=get<std::array<char,4>>(in);
    if(std::memcmp(label.data(),expected,4))throw std::runtime_error("Unrecognized scenery data");
    return get<uint32_t>(in);
}
int grid(double x,double z,double pitch){
    return (int(std::floor(x/pitch))+1000)*4096+int(std::floor(z/pitch))+1000;
}
struct Batch {
    uint32_t first=0,count=0;
    double top=0.,reach=0.;
};
struct Tile {
    std::vector<Batch> layers;
    std::vector<Record> records;
    unsigned long long stamp=0;
};
struct Sector {
    std::string path;
    double lat=0.,lon=0.,width=0.,depth=0.,east=100000.,north=110800.;
    double pitch=1600.;
    bool ready=false;
    std::unordered_map<int,Tile> tiles;
    std::unordered_map<int,std::vector<Deck>> spans;
    void index(){
        std::ifstream map(path+".cells",std::ios::binary);
        std::ifstream data(path+".blocks",std::ios::binary);
        ready=true;
        if(!map || !data)return;
        const auto n=header(data,"BL01");
        lon=get<double>(data);lat=get<double>(data);east=get<double>(data);north=get<double>(data);
        const auto step=header(map,"CX01"),count=get<uint32_t>(map);
        if(n>2000000||step<1||step>16000||count>200000)
            throw std::runtime_error("Invalid city page count");
        pitch=step;
        for(uint32_t i=0;i<count;++i){
            const auto x=get<int32_t>(map),z=get<int32_t>(map),tier=get<int32_t>(map);
            const auto first=get<uint32_t>(map),num=get<uint32_t>(map);
            const auto h=get<float>(map),radius=get<float>(map);
            if(first>n || num>n-first || std::abs(double(x))>500 || std::abs(double(z))>500)
                throw std::runtime_error("Invalid city page bounds");
            tiles[(x+1000)*4096+z+1000].layers.push_back({first,num,h,radius});
            (void)tier;
        }
        std::ifstream bank(path+".spans",std::ios::binary);
        if(!bank)return;
        auto nb=header(bank,"SP01");
        if(nb>500000)throw std::runtime_error("Invalid bridge count");
        for(unsigned i=0;i<nb;++i){
            const auto s=get<Deck>(bank);
            if(!std::all_of(s.begin(),s.end(),[](float v){return std::isfinite(v) && std::abs(v)<120000.;}))
                throw std::runtime_error("Invalid bridge geometry");
            const double x=.25*(s[0]+s[3]+s[12]+s[15]);
            const double z=.25*(s[2]+s[5]+s[14]+s[17]);
            spans[grid(x,z,128.)].push_back(s);
        }
    }
    void read(Tile& tile){
        std::ifstream source(path+".blocks",std::ios::binary);
        for(const auto& batch:tile.layers){
            const auto position=tile.records.size();
            tile.records.resize(position+batch.count);
            source.seekg(40+std::streamoff(batch.first)*40);
            if(!source.read(reinterpret_cast<char*>(tile.records.data()+position),std::streamsize(batch.count)*40))
                throw std::runtime_error("Invalid scenery chunk");
        }
    }
    void collect(Geo point,double range,std::vector<SkinCell>& out,unsigned long long stamp){
        if(!ready)index();
        const double x=(point.lon-lon)*east,z=(lat-point.lat)*north;
        const Vec eye{x,point.alt,z};
        for(int i=int(std::floor((x-range-360.)/pitch));i<=int(std::floor((x+range+360.)/pitch));++i)
        for(int j=int(std::floor((z-range-360.)/pitch));j<=int(std::floor((z+range+360.)/pitch));++j){
            auto lookup=tiles.find((i+1000)*4096+j+1000);
            if(lookup==tiles.end())continue;
            auto& tile=lookup->second;
            const double ax=std::abs((i+.5)*pitch-x)-pitch*.5-range;
            const double az=std::abs((j+.5)*pitch-z)-pitch*.5-range;
            if(std::none_of(tile.layers.begin(),tile.layers.end(),[&](const auto& b){
                return point.alt<=b.top+range && std::max(ax,az)<=b.reach;
            }))continue;
            if(tile.records.empty())read(tile);
            tile.stamp=stamp;
            for(const auto& v:tile.records){
                const int type=int(v[9]);
                if(type==2 || point.alt-range>v[2]+v[4]+2.5 || point.alt+range<v[2]-3.7)continue;
                const double dx=v[0]-x,dz=v[1]-z;
                const double bound=range+.5*(v[3]+v[5]);
                if(std::abs(dx)>bound || std::abs(dz)>bound)continue;
                const double u=type==0?3.7:type==1?3.2:0.;
                const Frame turn(-v[6]/radians,0.,0.);
                const auto cell=solid({dx,v[2]+(v[4]-u)*.5-point.alt,dz},{v[3],v[4]+u,v[5]},turn,
                                       type==0?SolidKind::footprint:type==1?SolidKind::infill:SolidKind::pier);
                if(includes(cell,{},range))out.push_back(cell);
                if(type==1 && v[4]>34.){
                    const auto roof=solid({dx,v[2]+v[4]+1.13-point.alt,dz},
                                 {v[3]*.369,2.39,v[5]*.54},turn,SolidKind::infill);
                    if(includes(roof,{},range))out.push_back(roof);
                }
            }
        }
        const double nearby=range+61.;
        for(int i=int(std::floor((x-nearby)/128.));i<=int(std::floor((x+nearby)/128.));++i)
        for(int k=int(std::floor((z-nearby)/128.));k<=int(std::floor((z+nearby)/128.));++k){
            auto it=spans.find((i+1000)*4096+k+1000);
            if(it==spans.end())continue;
            for(const auto& d:it->second){
                if(std::abs(d[0]-x)>nearby || std::abs(d[2]-z)>nearby ||
                   (std::max(d[1],d[13])+range+2.<point.alt || std::min(d[1],d[13])-range-2.>point.alt))continue;
                std::array<Vec,8> corners;
                for(int j=0;j<8;++j)corners[j]=Vec{d[j*3],d[j*3+1]+.066,d[j*3+2]}-eye;
                for(auto& cell:Scenery::bridge(corners,d[24]))if(includes(cell,{},range))out.push_back(cell);
            }
        }
    }
};
}

struct Scenery::Impl {
    std::vector<Sector> zones;
    std::vector<SkinCell> fixtures;
    Geo threshold;
    struct Neighbours {
        Geo origin{};
        double range=0.;
        std::vector<SkinCell> cells;
    };
    // Nearby shards share the same search. Cache only static solids.
    std::array<Neighbours,257> fragments{};
    unsigned long long stamp=0;
    explicit Impl(const std::string& root,int runway) {
        const auto& airfield=runways()[runway];
        threshold=airfield.threshold;
        fixtures=Scenery::airport(airfield);
        const auto directory=root+"/../city/";
        std::ifstream file(directory+"districts.json");
        if(!file)return;
        auto registry=json::parse(file);
        for(const auto& entry:registry){
            const std::string name=entry.at("key").get<std::string>();
            if(name.size()>55 || name.find_first_not_of("abcdefghijklmnopqrstuvwxyz0123456789_-")!=std::string::npos)
                throw std::runtime_error("Invalid city ID");
            auto& zone=zones.emplace_back();
            zone.lat=entry.at("lat");zone.lon=entry.at("lon");zone.path=directory+name;
            zone.width=entry.at("width");zone.depth=entry.at("height");
        }
    }
};

Scenery::Scenery(const std::string& root,int runway):impl_(std::make_unique<Impl>(root,runway)){}
Scenery::~Scenery()=default;
Scenery::Scenery(Scenery&&)noexcept=default;
Scenery& Scenery::operator=(Scenery&&)noexcept=default;

std::vector<SkinCell> Scenery::airport(const Runway& r){
    const Frame heading(r.heading_deg,0.,0.);
    std::vector<SkinCell> pieces;
    auto add=[&](Vec p,Vec dimensions,SolidKind id,double pitch=0.){
        pieces.push_back(solid(heading.world(p),dimensions,Frame(r.heading_deg,pitch/radians,0.),id));
    };
    const auto length=r.length_m;
    for(int i=-6;i<=6;++i)if(std::abs(i)>1){
        const auto pos=Vec{239.,0.,-(length*.51+i*63.1)};
        add(pos+Vec{0.,5.47,0.},{41.,11.,52.},SolidKind::hangar);
        for(int side:{-1,1}){
            add(pos+Vec{.18,12.314,13.15*side},{44.,.582,27.21},SolidKind::hangar,.112*side);
            add(pos+Vec{-20.86,4.65,10.12*side},{.531,9.32,20.1},SolidKind::hangar);
        }
    }
    const Vec tower{220.,0.,-length*.5};
    add(tower+Vec{10.,4.,0.},{23.,8.,46.},SolidKind::tower);
    add(tower+Vec{0.,11.5,0.},{8.,23.,8.},SolidKind::tower);
    add(tower+Vec{0.,25.,0.},{13.25,5.,13.25},SolidKind::tower);
    add(tower+Vec{0.,27.67,0.},{16.32,.764,16.32},SolidKind::tower);
    add(tower+Vec{0.,28.55,0.},{8.17,1.3,7.8},SolidKind::tower);
    for(int j=-1;j<=1;++j)add(tower+Vec{2.42*j,31.92,1.},{.164,8.96,.16},SolidKind::light);
    for(int i=0;i<12;++i){
        const auto z=-length*(.32+i*.034);
        add({153.,8.5,z},{.22,17.,.22},SolidKind::light);
        add({153.,17.,z},{.61,.55,3.},SolidKind::light);
    }
    const auto dist=std::clamp(length*.035,61.,93.);
    for(int j=0;j<5;++j)add({r.width_m*.5+9.,.94,-dist-(length-2.*dist)*.25*j+21.2},
                                {4.09,1.05,.189},SolidKind::sign);
    add({-62.,.83,43.},{1.61,1.66,19.91},SolidKind::sign);
    return pieces;
}
std::vector<SkinCell> Scenery::bridge(const std::array<Vec,8>& rows,double rail){
    std::vector<SkinCell> result(rail>0.?3:1);
    for(int j=0;j<8;++j){
        // Recorded rows are upper-left, upper-right, lower-left, lower-right.
        result[0].point[j]=rows[j^2];
        if(rail<=0.)continue;
        for(int i=0;i<2;++i){
            const int edge=(j&4)+i;
            const auto dir=(rows[edge^1]-rows[edge]).normalized();
            result[i+1].point[j]=rows[edge]+dir*((j&1)?.19:0.)+Vec{0.,(j&2)?rail:0.,0.};
        }
    }
    for(int i=0;i<int(result.size());++i)
        result[i].fit(int(i==0?SolidKind::deck:SolidKind::rail));
    return result;
}

void Scenery::nearby(Geo center,double range,std::vector<SkinCell>& out){
    out.clear();
    auto& scene=*impl_;
    ++scene.stamp;
    const auto d=Vec::between(scene.threshold,center);
    if(std::abs(d.y)<range+42. && d.squared()<36.e6){
        for(const auto& fixture:scene.fixtures)if(includes(fixture,d,range)){
            auto& translated=out.emplace_back(fixture);
            translated.bounds.center-=d;
            for(auto& v:translated.point)v-=d;
        }
    }
    for(auto& zone:scene.zones){
        if(std::abs(center.lon-zone.lon)>(.5*zone.width+range+500.)/96800. ||
           std::abs(center.lat-zone.lat)>(.5*zone.depth+range+500.)/110300.)continue;
        zone.collect(center,range,out,scene.stamp);
    }
    if(scene.stamp%480==0)for(auto& zone:scene.zones)if(zone.ready){
        for(auto& entry:zone.tiles){
            auto& tile=entry.second;
            if(scene.stamp-tile.stamp>3840&&!tile.records.empty())
                std::vector<Record>().swap(tile.records);
        }
    }
}
FlightSurface Scenery::sweep(Geo start,Vec displacement,double radius){
    const int x=int(std::round(start.lon*2500.)),z=int(std::round(start.lat*2500.));
    const int y=int(std::round(start.alt/40.));
    auto& bins=impl_->fragments;
    auto& bin=bins[(unsigned(x)*7129U+unsigned(z)*337U+unsigned(y))%bins.size()];
    const Geo centre{z/2500.,x/2500.,40.*y};
    const auto offset=Vec::between(centre,start);
    const auto reach=offset.length()+displacement.length()+radius;
    if(bin.range<reach || bin.origin.lat!=centre.lat || bin.origin.lon!=centre.lon || bin.origin.alt!=centre.alt){
        bin.origin=centre;
        bin.range=std::max(48.,reach+1.);
        nearby(centre,bin.range,bin.cells);
    }
    if(bin.cells.empty())return {};
    auto hit=sweep_skin(bin.cells,offset,offset+displacement,radius);
    if(hit.part>=0){hit.local-=offset;hit.surface-=offset;}
    return hit;
}
} // namespace aircombat
