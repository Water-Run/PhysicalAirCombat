// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/water.hpp>
#include <aircombat/terrain.hpp>
#include <aircombat/airfields.hpp>
#include <json.hpp>

#include <algorithm>
#include <cmath>
#include <cstring>
#include <fstream>
#include <limits>
#include <mutex>
#include <numbers>
#include <stdexcept>
#include <unordered_map>

namespace aircombat {
std::span<const Runway> runways() {
    static constexpr Runway sites[] = {
#include "runways.inc"
    };
    return sites;
}

namespace {
constexpr int r=900, overview_r=75;
constexpr auto cells=(r+1)*(r+1);
constexpr double rad=std::numbers::pi/180.;

unsigned read16(const std::uint8_t* a) {
    return unsigned(a[0]) | (unsigned(a[1])<<8);
}
unsigned read32(const std::uint8_t* a) {
    return read16(a) | (read16(a+2)<<16);
}
std::vector<std::uint8_t> read_file(const std::string& path) {
    std::ifstream in(path, std::ios::binary|std::ios::ate);
    if (!in || in.tellg() < 16 || in.tellg() > 200'000'000)
        throw std::runtime_error("Missing or invalid elevation atlas: " + path);
    std::vector<std::uint8_t> out(static_cast<std::size_t>(in.tellg()));
    in.seekg(0);
    if (!in.read(reinterpret_cast<char*>(out.data()),static_cast<std::streamsize>(out.size())))
        throw std::runtime_error("Truncated elevation atlas");
    return out;
}
double interpolate(const std::int16_t* array, int w, int h, double gx, double gy) {
    const int x = std::min(w-1,static_cast<int>(gx));
    const int y = std::min(h-1,static_cast<int>(gy));
    const auto* a = array + y*(w+1)+x;
    const auto* b = a+w+1;
    return std::lerp(std::lerp(double(a[0]),double(a[1]),gx-x),
                     std::lerp(double(b[0]),double(b[1]),gx-x),gy-y);
}
struct Scale {
    double meridian, parallel;
    explicit Scale(double lat) {
        const double s=std::sin(lat*rad);
        const double q=1.-.00669437999014*s*s;
        const double n=6378137.*rad/std::sqrt(q);
        meridian=n*(1.-.00669437999014)/q;
        parallel=n*std::cos(lat*rad);
    }
};
} // namespace

Chart Chart::read(const std::string& definition){
    std::ifstream file(definition);
    if(!file)throw std::runtime_error("Missing map definition: "+definition);
    const auto map=nlohmann::json::parse(file);
    const auto& limits=map.contains("chart_bounds_deg")?map.at("chart_bounds_deg"):map.at("bounds_deg");
    const Chart out{limits.at("west"),limits.at("south"),limits.at("east"),limits.at("north")};
    if(!(out.west>=-180. && out.west<out.east && out.east<=180. &&
         out.south>=-80. && out.south<out.north && out.north<=80.))
        throw std::runtime_error("Invalid map limits");
    return out;
}

// SI01 contains the same coastal triangles drawn by the client. A small
// island can lie entirely between the samples of a 900-per-degree DEM.
// Index each face in every 256 m cell that its projected bounds touch.
struct Terrain::Shoreline {
    // Both the islet index and the calibration lattice cover the atlas.
    const int west,south,nx,ny;
    struct Face {
        std::array<float,9> v;
        std::int16_t i,j;
    };
    std::unordered_map<int,std::vector<Face>> cells;
    std::vector<std::uint8_t> occupied;
    double origin_lon=0.,origin_lat=0.,east=0.,north=0.,pitch=0.;
    static int key(int i,int j){return i*8192+j;}
    static int address(double x){return int(std::floor(x/256.));}
    template<class T> static T read(std::istream& in){
        T out{};
        if(!in.read(reinterpret_cast<char*>(&out),sizeof(T)))
            throw std::runtime_error("Truncated island surface");
        return out;
    }
    // SG01 records are on the same lattice as ACD1. Keep the sparse
    // grade table with the optional coastal data so legacy standalone
    // atlases need no side files and no extra storage per terrain page.
    struct Grade { std::uint32_t offset; std::int16_t before,after; };
    // Contacts treat ground at or below zero as sea, so one metre is the
    // lowest whole grade that is dry. Same value as LOWEST in
    // tools/shore_grades.py. Reclaimed blocks whose floors are stored near
    // sea level cannot take the usual 3 to 5 m.
    static constexpr int lowest_grade=1;
    std::vector<std::vector<Grade>> grades;
    Shoreline(int west_edge,int south_edge,int columns,int rows):west(west_edge),south(south_edge),
        nx(columns),ny(rows),occupied(std::size_t(nx)*ny*64),grades(std::size_t(nx)*ny){}
    void read_grades(std::istream& source,std::vector<std::int16_t>& overview){
        const auto header=read<std::array<std::uint8_t,18>>(source);
        const auto n=read32(header.data()+14);
        if(std::memcmp(header.data(),"SG01",4) || int(read16(header.data()+4))!=west ||
           int(read16(header.data()+6))!=south || int(read16(header.data()+8))!=nx ||
           int(read16(header.data()+10))!=ny || read16(header.data()+12)!=r ||
           n==0 || n>1000000)
            throw std::runtime_error("Invalid shore grade directory");
        const auto width=unsigned(nx*r+1),rows=unsigned(ny*r+1);
        constexpr int stride=r/overview_r;
        static_assert(r%overview_r==0);
        std::uint32_t previous=0;
        for(unsigned i=0;i<n;++i){
            std::array<std::uint8_t,6> raw{};
            if(!source.read(reinterpret_cast<char*>(raw.data()),raw.size()))
                throw std::runtime_error("Truncated shore grade record");
            const auto id=read32(raw.data());
            const int before=raw[4]<128?raw[4]:int(raw[4])-256;
            const int after=raw[5];
            if(id>=width*rows || (i && id<=previous) || before< -6 || before>0 ||
               after<lowest_grade || after>5)
                throw std::runtime_error("Invalid shore grade record");
            previous=id;
            const int x=int(id%width),y=int(id/width);
            // Both owners of a shared edge (all four at corners) must
            // return exactly the same sample, including after an LRU miss.
            for(int ty=std::max(0,(y-1)/r);ty<=std::min(ny-1,y/r);++ty)
                for(int tx=std::max(0,(x-1)/r);tx<=std::min(nx-1,x/r);++tx){
                    const auto address=unsigned((y-ty*r)*(r+1)+(x-tx*r));
                    grades[ty*nx+tx].push_back({address,std::int16_t(before),std::int16_t(after)});
                }
            if(x%stride==0 && y%stride==0){
                auto& h=overview[(y/stride)*(nx*overview_r+1)+x/stride];
                if(h!=before)throw std::runtime_error("Shore grades do not match terrain overview");
                h=std::int16_t(after);
            }
        }
        if(source.peek()!=std::char_traits<char>::eof())
            throw std::runtime_error("Trailing shore grade data");
    }
    void read_islets(std::istream& source){
        const auto tag=read<std::array<char,4>>(source);
        const auto count=read<std::uint32_t>(source);
        pitch=read<std::uint32_t>(source);
        origin_lon=read<double>(source);origin_lat=read<double>(source);
        east=read<double>(source);north=read<double>(source);
        if(std::memcmp(tag.data(),"SI01",4) || !count || count>10000 || pitch!=12000. ||
           origin_lon!=119.31 || origin_lat!=26.057 ||
           east!=100069.349705 || north!=110788.866478)
            throw std::runtime_error("Invalid island projection");
        unsigned inserts=0;
        for(unsigned k=0;k<count;++k){
            const auto i=read<std::int32_t>(source),j=read<std::int32_t>(source);
            const auto n=read<std::uint32_t>(source);
            if(i < -100 || i>100 || j < -100 || j>100 || !n || n>200000)
                throw std::runtime_error("Invalid island page");
            const auto cx=(i+.5)*pitch,cz=(j+.5)*pitch;
            for(unsigned t=0;t<n;++t){
                Face face{read<std::array<float,9>>(source),std::int16_t(i),std::int16_t(j)};
                const auto& v=face.v;
                if(!std::all_of(v.begin(),v.end(),[](float q){return std::isfinite(q) && std::abs(q)<18000.f;}) ||
                   std::min({v[1],v[4],v[7]})<0 || std::max({v[1],v[4],v[7]})>6000.f)
                    throw std::runtime_error("Invalid island vertices");
                const double x0=cx+std::min({v[0],v[3],v[6]}),x1=cx+std::max({v[0],v[3],v[6]});
                const double z0=cz+std::min({v[2],v[5],v[8]}),z1=cz+std::max({v[2],v[5],v[8]});
                auto longitude=[&](double x){return std::clamp(int((origin_lon+x/east-west)*8),0,nx*8-1);};
                auto latitude=[&](double z){return std::clamp(int((origin_lat-z/north-south)*8),0,ny*8-1);};
                for(int y=latitude(z1);y<=latitude(z0);++y)
                for(int x=longitude(x0);x<=longitude(x1);++x)occupied[y*nx*8+x]=1;
                for(int x=address(x0);x<=address(x1);++x)
                for(int z=address(z0);z<=address(z1);++z){
                    if(++inserts>2000000)throw std::runtime_error("Island index too large");
                    cells[key(x,z)].push_back(face);
                }
            }
        }
        if(source.peek()!=std::char_traits<char>::eof())throw std::runtime_error("Trailing island data");
    }
    double sample(double lat,double lon,double base)const{
        if(!(lat>=south && lat<south+ny && lon>=west && lon<west+nx) ||
           !occupied[int((lat-south)*8)*nx*8+int((lon-west)*8)])return base;
        const double x=(lon-origin_lon)*east,z=(origin_lat-lat)*north;
        auto it=cells.find(key(address(x),address(z)));
        if(it==cells.end())return base;
        for(const auto& face:it->second){
            const auto& v=face.v;
            const double px=x-(face.i+.5)*pitch-v[0],pz=z-(face.j+.5)*pitch-v[2];
            const double bx=double(v[3])-v[0],bz=double(v[5])-v[2];
            const double cx=double(v[6])-v[0],cz=double(v[8])-v[2];
            const double area=bz*cx-bx*cz;
            if(area<=1.e-9)continue;
            const double u=pz*cx-px*cz,w=px*bz-pz*bx;
            if(u<0. || w<0. || u+w>area)continue;
            base=std::max(base,((area-u-w)*v[1]+u*v[4]+w*v[7])/area);
        }
        return base;
    }
};

Terrain::Terrain(const std::string& path): Terrain(read_file(path)) {
    const auto sep=path.find_last_of("/\\");
    if(sep==std::string::npos)return;
    if(const auto map=path.substr(0,sep)+"/../strait.json";std::ifstream(map))chart_=Chart::read(map);
    const auto city=city_=path.substr(0,sep)+"/../city/";
    std::ifstream islands(city+"islets.shore",std::ios::binary);
    std::ifstream grades(city+"shore-grades.bin",std::ios::binary);
    if(islands || grades){
        auto layer=std::make_shared<Shoreline>(west_,south_,nx_,ny_);
        if(islands)layer->read_islets(islands);
        if(grades)layer->read_grades(grades,coarse_);
        shoreline_=std::move(layer);
    }
    waters_=Waters::open(path.substr(0,sep)+"/waters.bin");
    const auto kinds=path.substr(0,sep)+"/../surface/ground.bin";
    if(std::ifstream(kinds,std::ios::binary)){
        soils_=read_file(kinds);
        const auto* b=soils_.data();
        const auto edge=read16(b+4),wide=read16(b+10),high=read16(b+12);
        const std::size_t lines=std::size_t(edge)*high;
        if(std::memcmp(b,"GK01",4) || edge<1 || edge>3600 || wide<1 || wide>24 || high<1 || high>16 ||
           soils_.size()<16+4*(lines+1) || read32(b+16)!=16+4*(lines+1) || read32(b+16+4*lines)!=soils_.size())
            throw std::runtime_error("Invalid ground table");
        for(std::size_t y=0;y<lines;++y){
            const auto first=read32(b+16+4*y),last=read32(b+20+4*y);
            unsigned width=0;
            if(first>last || last>soils_.size() || (last-first)%2)throw std::runtime_error("Invalid ground row");
            for(auto at=first;at<last;at+=2){
                if(b[at]>=unsigned(Soil::paved))throw std::runtime_error("Unknown ground kind");
                width+=b[at+1]+1U;
            }
            if(width!=edge*wide)throw std::runtime_error("Invalid ground row length");
        }
    }
    const auto apron=path.substr(0,sep)+"/approach.band";
    if(std::ifstream(apron,std::ios::binary)){
        margin_=read_file(apron);
        const auto* b=margin_.data();
        const auto rows=int(read16(b+10));
        if(std::memcmp(b,"NB01",4) || int(read16(b+4))!=west_ || int(read16(b+6))!=south_+ny_ ||
           int(read16(b+8))!=nx_ || rows<12 || rows>r || rows%(r/overview_r) ||
           read16(b+12)!=r || read16(b+14)!=overview_r)
            throw std::runtime_error("Invalid approach terrain header");
        const auto offset=16+4*(nx_+1);
        const auto length=(nx_*overview_r+1)*(rows/(r/overview_r));
        if(margin_.size()<std::size_t(offset+2*length) || read32(b+16)!=unsigned(offset+2*length) ||
           read32(b+offset-4)!=margin_.size())
            throw std::runtime_error("Invalid approach terrain size");
        for(int x=0;x<nx_;++x)if(read32(b+16+4*x)>=read32(b+20+4*x))
            throw std::runtime_error("Invalid approach terrain directory");
        for(int i=0;i<length;++i)coarse_.push_back(static_cast<std::int16_t>(read16(b+offset+i*2)));
        margin_rows_=rows;
    }
    const auto water=city+"metro.water";
    std::ifstream file(water,std::ios::binary|std::ios::ate);
    if(!file)return;
    const auto bytes=static_cast<std::size_t>(file.tellg());
    if(bytes<36 || bytes>100'000'000)throw std::runtime_error("Invalid inland water mask length");
    file.seekg(0);
    std::array<char,36> header{};
    if(!file.read(header.data(),header.size()))
        throw std::runtime_error("Truncated inland water header");
    const bool wide=!std::memcmp(header.data(),"WT03",4);
    const bool indexed=wide || !std::memcmp(header.data(),"WT02",4);
    if(!indexed && std::memcmp(header.data(),"WT01",4))
        throw std::runtime_error("Invalid inland water mask");
    std::uint32_t w=0,h=0;
    double west_deg=0.,north_deg=0.,step_deg=0.;
    std::memcpy(&w,header.data()+4,4);
    std::memcpy(&h,header.data()+8,4);
    std::memcpy(&west_deg,header.data()+12,8);
    std::memcpy(&north_deg,header.data()+20,8);
    std::memcpy(&step_deg,header.data()+28,8);
    if(!w || !h || !std::isfinite(west_deg) || !std::isfinite(north_deg) ||
       !std::isfinite(step_deg) || !(step_deg>0.))
        throw std::runtime_error("Invalid inland water mask length");
    inland_w_=w;inland_h_=h;
    inland_west_=west_deg;inland_north_=north_deg;inland_step_=step_deg;
    if(indexed){
        if(w>(wide?131072U:65535U) || h>65535 || bytes<36+4*(h+1) || (bytes-36)%4)
            throw std::runtime_error("Invalid water interval directory");
        const auto directory_bytes=4*(h+1);
        const auto edge_bytes=bytes-36-directory_bytes;
        water_rows_.resize(h+1);
        const auto item_bytes=wide?4U:2U;
        if(edge_bytes%(2*item_bytes) ||
           !file.read(reinterpret_cast<char*>(water_rows_.data()),directory_bytes) ||
           water_rows_.front()!=0 || water_rows_.back()!=edge_bytes/item_bytes)
            throw std::runtime_error("Invalid water interval count");
        water_edges_.resize(edge_bytes/item_bytes);
        if(wide){
            if(edge_bytes && !file.read(reinterpret_cast<char*>(water_edges_.data()),edge_bytes))
                throw std::runtime_error("Truncated wide water intervals");
        }else{
            std::vector<std::uint16_t> old(water_edges_.size());
            if(edge_bytes && !file.read(reinterpret_cast<char*>(old.data()),edge_bytes))
                throw std::runtime_error("Truncated water intervals");
            std::copy(old.begin(),old.end(),water_edges_.begin());
        }
        for(unsigned i=0;i<h;++i){
            const auto a=water_rows_[i],b=water_rows_[i+1];
            if(a>b || b>water_edges_.size() || b%2)
                throw std::runtime_error("Invalid water row");
            for(auto k=a;k<b;++k)
                if(water_edges_[k]>w || (k>a && water_edges_[k]<=water_edges_[k-1]))
                    throw std::runtime_error("Invalid water interval");
        }
        return;
    }
    const std::size_t row_bytes=(std::size_t(w)+7U)/8U;
    if(row_bytes>(bytes-36)/h || bytes-36!=row_bytes*std::size_t(h))
        throw std::runtime_error("Invalid inland water bitmap");
    inland_.resize(row_bytes*std::size_t(h));
    if(!file.read(reinterpret_cast<char*>(inland_.data()),static_cast<std::streamsize>(inland_.size())))
        throw std::runtime_error("Truncated inland water mask");
}

bool Terrain::river(double lat,double lon)const{
    if(inland_w_==0 || inland_h_==0)return false;
    const double fx=(lon-inland_west_)*inland_step_;
    const double fz=(inland_north_-lat)*inland_step_;
    if(!(fx>=0. && fx<inland_w_ && fz>=0. && fz<inland_h_))return false;
    const unsigned x=static_cast<unsigned>(fx);
    const unsigned z=static_cast<unsigned>(fz);
    if(!water_rows_.empty()){
        const auto first=water_edges_.begin()+water_rows_[z];
        const auto last=water_edges_.begin()+water_rows_[z+1];
        const bool wet=((std::upper_bound(first,last,x)-first)&1)!=0;
        return wet && (!shoreline_ || shoreline_->sample(lat,lon,0.)<=0.);
    }
    const std::size_t row_bytes=(std::size_t(inland_w_)+7U)/8U;
    const std::size_t byte_idx=std::size_t(z)*row_bytes+(x>>3);
    return ((inland_[byte_idx]>>(x&7U))&1U) && (!shoreline_ || shoreline_->sample(lat,lon,0.)<=0.);
}

struct Terrain::Ponds {
    std::once_flag made;
    std::vector<float> width;
    std::vector<std::uint32_t> body,row,first,order; // rows by body of water
    std::mutex mutex;
    std::unordered_map<std::uint32_t,bool> sea;
};
// Joins the wet intervals of neighbouring rows, corners included.
const std::vector<float>& Terrain::pond_widths()const{
    std::call_once(ponds_->made,[this]{
        const std::size_t count=water_edges_.size()/2;
        std::vector<std::uint32_t> root(count);
        for(std::size_t i=0;i<count;++i)root[i]=std::uint32_t(i);
        const auto find=[&](std::uint32_t i){
            while(root[i]!=i)i=root[i]=root[root[i]];
            return i;
        };
        for(std::size_t z=1;z+1<water_rows_.size();++z){
            std::size_t a=water_rows_[z-1]/2,b=water_rows_[z]/2;
            const std::size_t last_a=b,last_b=water_rows_[z+1]/2;
            while(a<last_a && b<last_b){
                if(water_edges_[2*a]<=water_edges_[2*b+1] && water_edges_[2*b]<=water_edges_[2*a+1]){
                    const auto p=find(std::uint32_t(a)),q=find(std::uint32_t(b));
                    root[std::max(p,q)]=std::min(p,q);
                }
                if(water_edges_[2*a+1]<water_edges_[2*b+1])++a;else ++b;
            }
        }
        std::vector<double> area(count);
        std::size_t z=0;
        for(std::size_t i=0;i<count;++i){
            while(water_rows_[z+1]<=2*i)++z;
            const double lat=inland_north_-(double(z)+.5)/inland_step_;
            area[find(std::uint32_t(i))]+=(water_edges_[2*i+1]-water_edges_[2*i])*110790./inland_step_*
                111320.*std::cos(lat*std::numbers::pi/180.)/inland_step_;
        }
        ponds_->width.resize(count);
        for(std::size_t i=0;i<count;++i)ponds_->width[i]=float(std::sqrt(4.*area[find(std::uint32_t(i))]/std::numbers::pi));
        auto& p=*ponds_;
        p.body.resize(count);p.row.resize(count);p.first.assign(count+1,0);p.order.resize(count);
        for(std::size_t i=0;i<count;++i){p.body[i]=find(std::uint32_t(i));++p.first[p.body[i]+1];}
        for(std::size_t i=0;i<count;++i)p.first[i+1]+=p.first[i];
        auto next=p.first;
        for(std::size_t i=0;i<count;++i)p.order[next[p.body[i]]++]=std::uint32_t(i);
        for(std::size_t k=0;k+1<water_rows_.size();++k)for(auto i=water_rows_[k]/2;i<water_rows_[k+1]/2;++i)p.row[i]=std::uint32_t(k);
    });
    return ponds_->width;
}
double Terrain::pond(double lat,double lon){
    const double none=std::numeric_limits<double>::infinity();
    const double fx=(lon-inland_west_)*inland_step_,fz=(inland_north_-lat)*inland_step_;
    if(water_rows_.empty() || !(fx>=0. && fx<inland_w_ && fz>=0. && fz<inland_h_))return none;
    const auto z=std::size_t(fz);
    const auto first=water_edges_.begin()+water_rows_[z],last=water_edges_.begin()+water_rows_[z+1];
    const auto next=std::upper_bound(first,last,static_cast<unsigned>(fx));
    if(((next-first)&1)==0)return none;
    const double width=pond_widths()[std::size_t(next-water_edges_.begin())/2];
    if(width>pond_limit_m)return none;
    return joined(ponds_->body[std::size_t(next-water_edges_.begin())/2])?none:width;
}
bool Terrain::joined(std::uint32_t body){
    auto& p=*ponds_;
    {
        std::lock_guard lock(p.mutex);
        if(const auto known=p.sea.find(body);known!=p.sea.end())return known->second;
    }
    bool sea=false;
    for(auto k=p.first[body];k<p.first[body+1] && !sea;++k)
        sea=meets_sea(pond_row(p.order[k]),[this](int x,int y){return node(x,y);});
    std::lock_guard lock(p.mutex);
    return p.sea[body]=sea;
}
Terrain::PondRow Terrain::pond_row(std::uint32_t i)const{
    const auto& p=*ponds_;
    return {inland_north_-(p.row[i]+.5)/inland_step_,inland_west_+water_edges_[2*i]/inland_step_,inland_west_+water_edges_[2*i+1]/inland_step_,1./inland_step_,p.width[i],p.body[i],p.row[i]};
}
std::vector<Terrain::PondRow> Terrain::pond_rows(double west,double south,double east,double north)const{
    std::vector<PondRow> out;
    if(water_rows_.empty())return out;
    pond_widths();
    const int from=std::max(0,int((inland_north_-north)*inland_step_)),to=std::min(int(inland_h_),int((inland_north_-south)*inland_step_)+1);
    for(int z=from;z<to;++z)for(auto i=water_rows_[std::size_t(z)]/2;i<water_rows_[std::size_t(z)+1]/2;++i){
        const auto p=pond_row(i);
        if(p.east<west || p.west>east)continue;
        out.push_back(p);
    }
    return out;
}

Subsoil Subsoil::of(Soil soil){
    switch(soil){
        case Soil::forest:return {220.,1750.,.8};
        case Soil::bare:return {200.,1650.,1.};
        case Soil::marsh:return {90.,1500.,.6};
        case Soil::built:return {300.,1900.,.35};
        case Soil::paved:return {450.,2200.,.06};
        case Soil::field:break;
    }
    return {};
}

WaterBody Terrain::water(double lat,double lon)const{
    if(waters_)return waters_->at(lat,lon);
    // An atlas from memory has no table. Still water, two metres deep in a
    // channel and thirty at sea.
    WaterBody out;
    out.fresh=river(lat,lon)?1.:0.;
    out.depth_m=out.fresh>0.?2.:30.;
    out.room_m=out.fresh>0.?100.:20000.;
    return out;
}

Soil Terrain::soil(double lat,double lon)const{
    for(const auto& strip:runways()){
        if(std::abs(lat-strip.threshold.lat)>.06 || std::abs(lon-strip.threshold.lon)>.06)continue;
        const auto at=strip.position({lat,lon,0.});
        if(std::abs(at.east)<=.5*strip.width_m && at.north>=0. && at.north<=strip.length_m)return Soil::paved;
    }
    if(soils_.empty())return Soil::field;
    const auto* b=soils_.data();
    const int edge=int(read16(b+4));
    const double x=(lon-read16(b+6))*edge,y=(lat-read16(b+8))*edge;
    if(!(x>=0. && y>=0. && x<edge*double(read16(b+10)) && y<edge*double(read16(b+12))))return Soil::field;
    auto left=unsigned(x);
    const auto row=std::size_t(y);
    for(auto at=read32(b+16+4*row);;at+=2){
        if(left<=b[at+1])return Soil(b[at]);
        left-=b[at+1]+1U;
    }
}

Terrain::Terrain(std::vector<std::uint8_t> atlas): atlas_(std::move(atlas)),ponds_(std::make_shared<Ponds>()) {
    const auto* a = atlas_.data();
    if(atlas_.size()<16)throw std::runtime_error("Truncated ACD1 header");
    west_=int(read16(a+4));
    south_=int(read16(a+6));
    nx_=int(read16(a+8));
    ny_=int(read16(a+10));
    if(west_>179 || south_>79 || nx_<1 || nx_>24 || ny_<1 || ny_>16)
        throw std::runtime_error("Unsupported ACD1 extent");
    // An atlas without a map definition beside it is published in full,
    // apart from the padded first degree of the 113 E edition.
    chart_={west_==113?113.75:double(west_),double(south_),double(west_+nx_),double(south_+ny_)};
    const unsigned grid_offset=16+4*(nx_*ny_+1);
    const int grid_length=(nx_*overview_r+1)*(ny_*overview_r+1);
    if (atlas_.size()<grid_offset+grid_length*2 ||
        std::memcmp(a,"ACD1",4) || read16(a+12)!=r || read16(a+14)!=overview_r ||
        read32(a+16)!=grid_offset+grid_length*2 || read32(a+grid_offset-4)!=atlas_.size())
        throw std::runtime_error("Invalid ACD1 atlas header");
    for (int i=0; i<nx_*ny_; ++i)
        if (read32(a+16+i*4) >= read32(a+20+i*4))
            throw std::runtime_error("Invalid terrain directory");
    coarse_.resize(grid_length);
    for (int i=0;i<grid_length;++i)
        coarse_[i]=static_cast<std::int16_t>(read16(a+grid_offset+i*2));
}

const Terrain::Page& Terrain::load(int tile) {
    auto* victim=&pages_[0];
    for (auto& page : pages_) {
        if (page.key==tile) {
            page.access=++tick_;
            return page;
        }
        if (page.access<victim->access) victim=&page;
    }
    victim->key=-1;
    decode(tile,victim->height);
    victim->key=tile;
    victim->access=++tick_;
    return *victim;
}

void Terrain::decode(int tile,std::vector<std::int16_t>& height) const {
    height.resize(cells);
    // Keep a single LRU for both the regular tiles and the northern
    // approach apron. The chart and SG01 indices refer to regular tiles.
    const bool beyond=tile>=nx_*ny_;
    const auto* data=beyond?margin_.data():atlas_.data();
    const int index=beyond?tile-nx_*ny_:tile;
    auto pos=read32(data+16+index*4);
    const auto end=read32(data+20+index*4);
    int value=0, idx=0;
    while (pos<end && idx<cells) {
        const int code=data[pos++];
        if (code==128 || code==129) {
            if (end-pos<2) throw std::runtime_error("Partial elevation escape");
            const int literal=read16(data+pos);
            pos+=2;
            if (code==128) {
                if (literal==0 || literal>cells-idx) throw std::runtime_error("Invalid ocean span");
                value=-6;
                std::fill_n(height.data()+idx, literal, value);
                idx+=literal;
                continue;
            }
            value=static_cast<std::int16_t>(literal);
        } else {
            value+=code>=128 ? code-256 : code;
        }
        if(value< -6 || value>6000) throw std::runtime_error("Invalid elevation sample");
        height[idx++]=static_cast<std::int16_t>(value);
    }
    if(pos!=end || idx!=cells) throw std::runtime_error("Incomplete terrain tile");
    if(shoreline_ && !beyond){
        for(const auto& grade:shoreline_->grades[tile]){
            auto& h=height[grade.offset];
            if(h!=grade.before)throw std::runtime_error("Shore grades do not match terrain page");
            h=grade.after;
        }
    }
}

bool Terrain::contains(double lat, double lon) const noexcept {
    return lat>=south_ && lat<north_limit() && lon>=west_ && lon<west_+nx_;
}

double Terrain::elevation(double lat,double lon) {
    if(!contains(lat,lon)) return -6;
    const double x=lon-west_, y=lat-south_;
    const int i=int(x), j=int(y);
    double base;
    {
        std::lock_guard lock(page_mutex_);
        base=interpolate(load(j*nx_+i).height.data(), r,r,(x-i)*r,(y-j)*r);
    }
    return shoreline_ ? shoreline_->sample(lat,lon,base) : base;
}
double Terrain::node(int east,int north) {
    const int x=east-west_*r,y=north-south_*r;
    if(x<0 || y<0 || x>nx_*r || y>=(ny_+(margin_rows_>0))*r)return -6.;
    const int i=std::min(x/r,nx_-1),j=y/r;
    std::lock_guard lock(page_mutex_);
    return load(j*nx_+i).height[std::size_t(y-j*r)*(r+1)+(x-i*r)];
}
double Terrain::surface(double lat,double lon) { return std::max(0.,elevation(lat,lon)); }
double Terrain::overview(double lat,double lon) const {
    if(!contains(lat,lon)) return -6;
    return interpolate(coarse_.data(),nx_*overview_r,ny_*overview_r+margin_rows_/(r/overview_r),(lon-west_)*overview_r,(lat-south_)*overview_r);
}
std::vector<float> Terrain::region(int left,int bottom,int width,int height) const {
    if(width<1 || height<1 || width>4 || height>4 || left<west_-5 || left>west_+nx_+5 ||
            bottom<south_-5 || bottom>south_+ny_+5)
        throw std::invalid_argument("Invalid terrain region");
    const int stride=r*width+1;
    std::vector<float> out(std::size_t(stride)*(r*height+1),-6.f);
    std::vector<std::int16_t> page;
    for(int j=0;j<height;++j)for(int i=0;i<width;++i) {
        const int x=left-west_+i,y=bottom-south_+j;
        if(x<0 || x>=nx_ || y<0 || y>=ny_+(margin_rows_>0))continue;
        decode(x+y*nx_,page);
        for(int k=0;k<=r;++k) {
            const auto* first=page.data()+k*(r+1);
            std::copy_n(first,r+1,out.data()+(j*r+k)*stride+i*r);
        }
    }
    return out;
}
std::vector<float> Terrain::coarse(bool include_margin)const{
    const auto count=include_margin?coarse_.size():std::size_t((nx_*overview_r+1)*(ny_*overview_r+1));
    return std::vector<float>(coarse_.begin(),coarse_.begin()+count);
}

unsigned Terrain::resident() const noexcept {
    std::lock_guard lock(page_mutex_);
    unsigned num=0;
    for(const auto& item : pages_) num+=item.key>=0;
    return num;
}
double wrap_deg(double angle) { return angle-360.*std::floor(angle/360.); }
double signed_deg(double angle) { return std::remainder(angle,360.); }

double Local::distance() const { return std::sqrt(east*east+north*north+up*up); }
double Local::horizontal() const { return std::hypot(east,north); }
double Local::bearing_deg() const { return wrap_deg(std::atan2(east,north)/rad); }
Local relative(const Geo& origin,const Geo& target) {
    const Scale scale((origin.lat+target.lat)*.5);
    return {(target.lon-origin.lon)*scale.parallel,(target.lat-origin.lat)*scale.meridian,
            target.alt-origin.alt};
}
Geo offset(const Geo& origin,Local delta) {
    const Scale approx(origin.lat);
    const Scale scale(origin.lat + .5*delta.north/approx.meridian);
    return {origin.lat+delta.north/scale.meridian,origin.lon+delta.east/scale.parallel,
            origin.alt+delta.up};
}
} // namespace aircombat
