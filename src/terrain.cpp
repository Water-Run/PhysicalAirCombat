// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/terrain.hpp>
#include <aircombat/airfields.hpp>

#include <algorithm>
#include <cmath>
#include <cstring>
#include <fstream>
#include <numbers>
#include <stdexcept>

namespace aircombat {
std::span<const Runway> runways() {
    static constexpr Runway sites[] = {
#include "runways.inc"
    };
    return sites;
}

namespace {
constexpr int west=115, south=21, nx=10, ny=8, r=900, overview_r=75;
constexpr auto cells=(r+1)*(r+1);
constexpr auto grid_offset=16+4*(nx*ny+1);
constexpr auto grid_length=(nx*overview_r+1)*(ny*overview_r+1);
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

Terrain::Terrain(const std::string& path): Terrain(read_file(path)) {
    const auto sep=path.find_last_of("/\\");
    if(sep==std::string::npos)return;
    const auto water=path.substr(0,sep)+"/../city/metro.water";
    std::ifstream file(water,std::ios::binary|std::ios::ate);
    if(!file)return;
    const auto bytes=static_cast<std::size_t>(file.tellg());
    if(bytes<36 || bytes>100'000'000)throw std::runtime_error("Invalid inland water mask length");
    file.seekg(0);
    std::array<char,36> header{};
    if(!file.read(header.data(),header.size()))
        throw std::runtime_error("Truncated inland water header");
    const bool indexed=!std::memcmp(header.data(),"WT02",4);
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
        if(w>65535 || h>65535 || bytes<36+4*(h+1) || (bytes-36)%4)
            throw std::runtime_error("Invalid water interval directory");
        const auto directory_bytes=4*(h+1);
        const auto edge_bytes=bytes-36-directory_bytes;
        water_rows_.resize(h+1);
        water_edges_.resize(edge_bytes/2);
        if(!file.read(reinterpret_cast<char*>(water_rows_.data()),directory_bytes) ||
           (edge_bytes && !file.read(reinterpret_cast<char*>(water_edges_.data()),edge_bytes)) ||
           water_rows_.front()!=0 || water_rows_.back()!=water_edges_.size())
            throw std::runtime_error("Truncated water intervals");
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
        return ((std::upper_bound(first,last,x)-first)&1)!=0;
    }
    const std::size_t row_bytes=(std::size_t(inland_w_)+7U)/8U;
    const std::size_t byte_idx=std::size_t(z)*row_bytes+(x>>3);
    return (inland_[byte_idx]>>(x&7U))&1U;
}

Terrain::Terrain(std::vector<std::uint8_t> atlas): atlas_(std::move(atlas)) {
    const auto* a = atlas_.data();
    if (atlas_.size()<grid_offset+grid_length*2 ||
        std::memcmp(a,"ACD1",4) || read16(a+4)!=west || read16(a+6)!=south ||
        read16(a+8)!=nx || read16(a+10)!=ny || read16(a+12)!=r || read16(a+14)!=overview_r ||
        read32(a+16)!=grid_offset+grid_length*2 || read32(a+grid_offset-4)!=atlas_.size())
        throw std::runtime_error("Invalid ACD1 atlas header");
    for (int i=0; i<nx*ny; ++i)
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
    victim->height.resize(cells);
    const auto* data=atlas_.data();
    auto pos=read32(data+16+tile*4);
    const auto end=read32(data+20+tile*4);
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
                std::fill_n(victim->height.data()+idx, literal, value);
                idx+=literal;
                continue;
            }
            value=static_cast<std::int16_t>(literal);
        } else {
            value+=code>=128 ? code-256 : code;
        }
        if(value< -6 || value>6000) throw std::runtime_error("Invalid elevation sample");
        victim->height[idx++]=static_cast<std::int16_t>(value);
    }
    if(pos!=end || idx!=cells) throw std::runtime_error("Incomplete terrain tile");
    victim->key=tile;
    victim->access=++tick_;
    return *victim;
}

bool Terrain::contains(double lat, double lon) const noexcept {
    return lat>=south && lat<south+ny && lon>=west && lon<west+nx;
}

double Terrain::elevation(double lat,double lon) {
    if(!contains(lat,lon)) return -6;
    const double x=lon-west, y=lat-south;
    const int i=int(x), j=int(y);
    return interpolate(load(j*nx+i).height.data(), r,r,(x-i)*r,(y-j)*r);
}
double Terrain::surface(double lat,double lon) { return std::max(0.,elevation(lat,lon)); }
double Terrain::overview(double lat,double lon) const {
    if(!contains(lat,lon)) return -6;
    return interpolate(coarse_.data(),nx*overview_r,ny*overview_r,(lon-west)*overview_r,(lat-south)*overview_r);
}
std::vector<float> Terrain::region(int left,int bottom,int width,int height){
    if(width<1 || height<1 || width>4 || height>4 || left<west-5 || left>west+nx+5 ||
            bottom<south-5 || bottom>south+ny+5)
        throw std::invalid_argument("Invalid terrain region");
    const int stride=r*width+1;
    std::vector<float> out(std::size_t(stride)*(r*height+1),-6.f);
    for(int j=0;j<height;++j)for(int i=0;i<width;++i) {
        const int x=left-west+i,y=bottom-south+j;
        if(x<0 || x>=nx || y<0 || y>=ny)continue;
        const auto& page=load(x+y*nx);
        for(int k=0;k<=r;++k) {
            const auto* first=page.height.data()+k*(r+1);
            std::copy_n(first,r+1,out.data()+(j*r+k)*stride+i*r);
        }
    }
    return out;
}
std::vector<float> Terrain::coarse()const{
    return std::vector<float>(coarse_.begin(),coarse_.end());
}

unsigned Terrain::resident() const noexcept {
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
