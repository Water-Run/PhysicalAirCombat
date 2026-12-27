// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/acoustics.hpp>
#include <aircombat/dynamics.hpp>
#include <aircombat/structure.hpp>
#include <aircombat/instruments.hpp>
#include <json.hpp>
#include <array>
#include <atomic>
#include <cstdint>
#include <deque>
#include <fstream>
#include <map>
#include <stdexcept>
#include <vector>

namespace aircombat::audio {

Paths propagate(Vec origin,Vec velocity,Vec receiver,double c,double young,double old) {
    // ||origin - v*u||² = c²*(young+u)², u measured backwards in time.
    Paths paths;
    if(c<=0 || young<0 || old<=young)return paths;
    const double cc=c*c;
    const double a=velocity.squared()-cc;
    const double b=-2.*(origin.dot(velocity)+cc*young);
    const double k=origin.squared()-cc*young*young;
    const double discriminant=b*b-4.*a*k;
    if(discriminant<0.)return paths;
    auto add=[&](double u) {
        if(u<-.00000001 || u>=old-young-.00000001 || !std::isfinite(u))return;
        const Vec delta=velocity*u-origin;
        const double range=delta.length();
        const Vec ray=delta.normalized();
        const double wave=1.-velocity.dot(ray)/c;
        // The ideal frequency tends to infinity at a Mach front. The transient
        // is rendered separately, so keep the pitched beds inside their band.
        const double doppler=std::clamp(std::abs((1.-receiver.dot(ray)/c)/
                                         std::max(.01,std::abs(wave))),.34,2.42);
        paths.wave[paths.count++]={ray,young+u,range,doppler,wave};
    };
    if(std::abs(a)<1.e-7) {
        if(std::abs(b)>1.e-10)add(-k/b);
    } else {
        const double q=-.5*(b+std::copysign(std::sqrt(discriminant),b));
        add(q/a);
        if(std::abs(q)>1.e-12 && discriminant>1.e-8)add(k/q);
        if(paths.count==2 && paths.wave[0].age>paths.wave[1].age)
            std::swap(paths.wave[0],paths.wave[1]);
    }
    return paths;
}

namespace {
using Json=nlohmann::json;
constexpr double tau=2.*std::numbers::pi;
constexpr double retention=19.5;
enum Sample {
    Cold,Dry,Hot,Turbine,Starter,Radial,Fan,Wind,Buffet,Ram,Rolling,Actuator,Rattle,Air,
    Switch,Relay,Lock,Tyre,Metal,Crush,Ignite,Blast,Shock,Burst,EscapeJet,
    Tone,Rotor,Pulse,Fracture,Count
};
constexpr const char* names[]={
    "cold","dry","hot","turbine","starter","radial","fan","wind","buffet","ram",
    "rolling","actuator","rattle","air","switch","relay","lock","tyre","metal",
    "crush","ignite","blast","shock","burst","escape-jet"
};
static_assert(std::size(names)==Tone);
struct Clip {
    std::vector<float> wave;
    void load(const std::string& path) {
        std::ifstream file(path,std::ios::binary);
        std::array<unsigned char,44> hdr{};
        auto u32=[&](int i) {
            return std::uint32_t(hdr[i]) | std::uint32_t(hdr[i+1])<<8 |
                std::uint32_t(hdr[i+2])<<16 | std::uint32_t(hdr[i+3])<<24;
        };
        if(!file.read(reinterpret_cast<char*>(hdr.data()),44) || u32(0)!=0x46464952u ||
           u32(8)!=0x45564157u || u32(16)!=16 || u32(20)!=65537 ||
           u32(24)!=sample_rate || u32(32)!=0x100002 || u32(36)!=0x61746164u ||
           u32(40)<128 || u32(40)>sample_rate*60 || u32(40)%2)
            throw std::runtime_error("Expected mono PCM16 at 48kHz in "+path);
        std::vector<std::int16_t> data(u32(40)/2);
        if(!file.read(reinterpret_cast<char*>(data.data()),u32(40)))
            throw std::runtime_error("Truncated sample in "+path);
        wave.reserve(data.size()+1);
        for(auto x:data)wave.push_back(float(x)*(1.f/32768.f));
        wave.push_back(wave.front());
    }
    void synth(int which) {
        // Unit-period wavetables for rotating machinery and local warning circuits.
        // One cycle per nominal second makes read speed the frequency in Hz.
        wave.resize(sample_rate+1);
        if(which==Fracture){
            // A reproducible broadband excitation for many short, irregular
            // contacts during rupture. No fixed time envelope: the released
            // joint sets playback speed, radiated amplitude and decay.
            unsigned seed=0x52c7123u;
            double asperity=0.,low=0.,dc=0.;
            for(int i=0;i<sample_rate;++i){
                seed=1664525u*seed+1013904223u;
                const double x=double(seed)/2147483648.-1.;
                const double hit=x*std::pow(std::abs(x),8.);
                asperity+=.47*(hit-asperity);
                low+=.19*(asperity-low);
                dc+=.018*(low-dc);
                wave[i]=float(1.4*(low-dc)+.34*(asperity-low));
            }
            wave.back()=wave.front();
            return;
        }
        for(int i=0;i<=sample_rate;++i){
            const double x=tau*i/sample_rate;
            const double y=which==Tone?std::sin(x)+.083*std::sin(3*x):
                which==Rotor?.74*std::sin(x)+.51*std::sin(2*x+.43)+.24*std::sin(3*x+1.08)+
                              .115*std::sin(5*x+.22)+.08*std::sin(7*x+.17):
                std::sin(x)+.5*std::sin(3.*x+.72)+.27*std::sin(6.*x+1.19)+.19*std::sin(11.*x);
            wave[i]=float(y*.25);
        }
    }
};
struct Stream {
    int key=-1,clip=-1;
    bool once=false;
    float ring=1.f,decay=1.f;
    double phase=0,rate=1,next_rate=1;
    float l=0,r=0,tl=0,tr=0;
    float filter=1,tf=1,low=0;
    // Interaural delay approximates a head-sized acoustic path. A small
    // head-shadow shelf further rolls off the ear opposite a close source.
    std::array<float,64> history{};
    int cursor=0;
    float pan=0,position=0,shadow=0;
    void set(double gain,double speed,double balance,double cutoff) {
        balance=std::clamp(balance,-.997,.997);
        tl=float(gain*std::sqrt(.5-.5*balance));
        tr=float(gain*std::sqrt(.5+.5*balance));
        next_rate=std::clamp(speed,.048,3900.);
        tf=float(1.-std::exp(-tau*std::clamp(cutoff,90.,21100.)/sample_rate));
        pan=float(balance);
    }
    bool render(std::span<Stereo> output,const Clip& bank){
        const auto& data=bank.wave;
        const double n=double(data.size()-1);
        if(!once && tl==0 && tr==0 && l+r<.00006)return false;
        const float smooth=once?.019f:.00146f;
        for(auto& f:output) {
            if(phase>=n){
                if(once && decay>=1.f)return false;
                phase-=n;
            }
            const auto i=static_cast<std::size_t>(phase);
            const float raw=std::lerp(data[i],data[i+1],float(phase-double(i)))*ring;
            if(decay<1.f){
                ring*=decay;
                if(ring<.0001f)return false;
            }
            rate+=.00112*(next_rate-rate);
            phase+=rate;
            filter+=.0026f*(tf-filter);
            low+=filter*(raw-low);
            l+=smooth*(tl-l);r+=smooth*(tr-r);
            position+=.0017f*(pan-position);
            const float lag=std::abs(position)*27.3f;
            const int skip=int(lag);
            history[cursor]=low;
            const float late=std::lerp(history[(cursor-skip)&63],history[(cursor-skip-1)&63],lag-skip);
            cursor=(cursor+1)&63;
            shadow+=.463f*(late-shadow);
            const float quiet=std::lerp(late,shadow,std::abs(position)*.84f);
            f.left+=l*(position>0?quiet:low);
            f.right+=r*(position>0?low:quiet);
        }
        return true;
    }
};
struct Motor {
    double n1=0,n2=0,wet=0,flow=0,health=1,force=0;
    int stage=0;
};
struct Source {
    double time=0,gear=0,brake=0,canopy=0,flap=0;
    std::array<double,3> legs{};
    Vec pos,vel,aft,right,up,seat;
    int alarm=0;
    double age=0.;
    int count=0;
    std::array<Motor,max_engines> engine;
};
struct Emitter {
    int id=-1;
    std::string model;
    std::deque<Source> history;
    double boom=-999;
    bool front=false,primed=false;
};
struct Event {
    int clip;
    Vec pos;
    double at,gain,rate,loss=0.;
};
Geo geo(const Json& p){return {p.at(0),p.at(1),p.at(2)};}
Vec vector(const Json& v){return {v.at(0),v.at(1),v.at(2)};}
Source decode(const Json& pose,double now,Geo origin) {
    Source src;
    src.pos=Vec::between(origin,geo(pose.at("position")));
    src.vel=vector(pose.at("velocity"));
    const auto& angles=pose.at("angles");
    const Frame basis(angles.at(2),angles.at(1),angles.at(0));
    src.aft=basis.back;src.right=basis.right;src.up=basis.up;
    if(pose.contains("eye"))src.seat=vector(pose.at("eye"));
    src.alarm=pose.value("alarm",0);
    src.age=pose.value("alarmAge",0.);
    src.time=now;
    src.gear=pose.value("gear",0.);
    src.legs.fill(src.gear);
    if(pose.contains("legs")&&pose.at("legs").size()==3)src.legs=pose.at("legs").get<std::array<double,3>>();
    src.canopy=pose.value("canopy",0.);
    if(pose.contains("surfaces")){
        src.brake=pose.at("surfaces").at(5);
        src.flap=pose.at("surfaces").at(4);
    }
    for(const auto& e:pose.at("motors")) {
        if(src.count>=max_engines || e.size()<3)break;
        Motor& m=src.engine[src.count++];
        m.n1=std::clamp(e.at(0).get<double>(),0.,1.4);
        m.wet=saturate(e.at(2));
        m.n2=e.size()>3?std::clamp(e.at(3).get<double>(),0.,1.4):m.n1;
        m.stage=e.size()>4?int(e.at(4)):3;
        m.flow=e.size()>5?double(e.at(5)):m.n1*2000.;
        m.health=e.size()>6?saturate(e.at(6)):1;
        m.force=e.size()>7?double(e.at(7)):m.n1*40000.;
    }
    return src;
}
double ease(double a,double b,double x) {
    const double t=saturate((x-a)/(b-a));
    return t*t*(3.-2.*t);
}
double spread(double distance) {
    const double d=std::max(1.,distance);
    // Near-field saturation and gentle dynamic-range compression in the
    // distance law keep the flight line audible on small stereo speakers.
    return std::pow(1.+std::pow(d/21.,1.72),-.348)*std::exp(-d/7100.);
}
} // namespace

struct Scene::Impl {
    // One producer (presentation) and one consumer (audio callback).
    // The audio thread never parses JSON, locks a mutex, or waits on a
    // render frame. A stall simply prolongs the current continuous source.
    struct Command {int slot,clip;double gain,rate,pan,cutoff,loss=0.;};
    struct Packet {
        std::array<Command,192> items{};
        unsigned size=0,epoch=0;
        bool inside=false;
    };
    static constexpr unsigned buffer_count=16;
    std::array<Packet,buffer_count> updates{};
    std::atomic<unsigned> head{0},tail{0},generation{0};
    std::atomic<int> voices{0};
    std::atomic<float> peak{0.f};
    unsigned audio_generation=0;
    bool cabin=false;
    Packet staging;
    std::array<Clip,Count> bank;
    std::vector<Stream> streams;
    std::vector<Event> pending;
    std::map<int,Emitter> emitters;
    struct TrackPoint {Vec pos; double time; double burn;};
    struct Pass {
        std::deque<TrackPoint> history;
        bool round=false,passed=false;
        int channel=0;
    };
    int pass_channel=0;
    std::map<int,Pass> flybys;
    Metrics status;
    Observer listener;
    Geo anchor{};
    Vec eye,wind{};
    double now=-1,c=340.,volume=0.;
    int own=-1,event_tick=-1;
    bool was_inside=false;
    float envelope=0,hpf[2]{},memory[2]{};
    std::array<Stereo,8192> delay{};
    int write=0;
    explicit Impl(const std::string& root) {
        for(int i=0;i<Tone;++i)bank[i].load(root+"/audio/"+names[i]+".wav");
        for(int i=Tone;i<Count;++i)bank[i].synth(i);
        streams.reserve(160);
        pending.reserve(96);
    }
    void reset(){
        emitters.clear();pending.clear();flybys.clear();
        status={};now=-1;event_tick=-1;own=-1;
        staging.size=0;
        generation.fetch_add(1,std::memory_order_release);
    }
    void play(int clip,double gain,double rate=1.,double pan=0.,double cutoff=18000.,double loss=0.) {
        if(gain>=.001 && staging.size<staging.items.size())
            staging.items[staging.size++]={-1,clip,gain,rate,pan,cutoff,loss};
    }
    void sustain(int slot,int clip,double gain,double rate,double pan,double cutoff){
        if(gain>=.00034 && staging.size<staging.items.size()-16)
            staging.items[staging.size++]={slot,clip,gain,rate,pan,cutoff};
    }
    void publish() {
        const auto current=head.load(std::memory_order_relaxed);
        const auto next=(current+1)%buffer_count;
        if(next==tail.load(std::memory_order_acquire))return;
        auto& entry=updates[current];
        entry.inside=listener.inside;
        entry.epoch=generation.load(std::memory_order_relaxed);
        entry.size=staging.size;
        std::copy_n(staging.items.begin(),entry.size,entry.items.begin());
        head.store(next,std::memory_order_release);
    }
    void trigger_voice(int clip,double gain,double rate,double pan,double cutoff,double loss){
        if(gain<.001 || streams.size()>=156)return;
        auto& s=streams.emplace_back();
        s.clip=clip;s.once=true;
        if(loss>0.)s.decay=float(std::exp(-std::clamp(loss,4.,3500.)/sample_rate));
        s.set(gain,rate,pan,cutoff);
        s.rate=s.next_rate;s.filter=s.tf;
        s.position=s.pan;
    }
    void set_voice(int slot,int clip,double gain,double rate,double pan,double cutoff) {
        if(gain<.00034)return;
        const int key=slot*Count+clip;
        for(auto& s:streams) if(!s.once && s.key==key) {
            s.set(gain,rate,pan,cutoff);return;
        }
        if(streams.size()>=138)return;
        auto& s=streams.emplace_back();
        s.key=key;s.clip=clip;
        s.set(gain,rate,pan,cutoff);
        s.rate=rate;s.filter=s.tf;s.position=s.pan;
        std::uint32_t x=std::uint32_t(key)*0x9e3779b9u;
        x=(x^(x>>16))*0x85ebca6bu;
        s.phase=(bank[clip].wave.size()-1)*(double(x)/4294967296.);
    }
    void mechanical(const Source& prev,const Source& next,bool local) {
        const bool inside=listener.inside && local;
        const double range=(eye-next.pos).length();
        const double near=inside?.96:spread(range)*.72;
        const double pan=inside?.045:(next.pos-eye).normalized().dot(listener.right);
        const double filter=inside?5300.:17500./(1.+range*.0013);
        for(int i=0;i<3;++i) {
            const double leg=next.legs[i],side=i==0?0.:(i==1?-1.:1.);
            if((leg!=0.&&leg!=1.) || prev.legs[i]==leg || std::abs(prev.legs[i]-leg)>.35)continue;
            const Vec mount=next.pos+next.right*(1.46*side)+next.aft*(i==0?-2.93:.81)-next.up*.48;
            const Vec ray=mount-eye;
            play(Lock,(inside?near:spread(ray.length())*.76)*.235,(leg==1.?.897:1.057)+.036*i,
                 inside?side*.26:ray.normalized().dot(listener.right),filter);
        }
        if((next.canopy==0. || next.canopy==1.) && next.canopy!=prev.canopy)
            play(Lock,near*.227,1.18,pan,filter);
        for(int i=0;i<std::min(next.count,prev.count);++i) {
            const auto& x=prev.engine[i];const auto& y=next.engine[i];
            if(y.stage==1 && x.stage!=1)play(Relay,.46*near,1.02,pan,filter);
            if((x.flow<8 && y.flow>=8 && y.stage>1) || (x.wet<=.01 && y.wet>.01))
                play(Ignite,near*(y.wet>.01?.53:.29),.985+i*.009,pan,filter);
        }
    }
    void annunciator(const Emitter& a,const Source& s,const Path& path,int key,bool inside){
        if(s.alarm==0 || path.distance>146.)return;
        // Independent reproduced electronic circuits (authoring values).
        // The local panel horn radiates from a point below the glareshield.
        // Headset signalling has no external radiation path.
        struct Circuit {Vec mount; double carrier,buzz,beat,formant;};
        const Circuit profile=a.model=="MiG-29A"?Circuit{{-.317,-.302,-.49},837.,379.,.327,1.514}:
            a.model=="F-15C"?Circuit{{.308,-.194,-.527},1057.,553.,.275,1.72}:
            a.model=="J-10A"?Circuit{{.344,-.248,-.548},965.,476.,.307,1.48}:
            a.model=="J-7G"?Circuit{{-.185,-.414,-.584},694.,274.,.471,1.417}:
            Circuit{{.272,-.263,-.547},909.,431.,.36,1.478};
        const auto code=Notice(s.alarm);
        const bool headset=code==Notice::fuel || code==Notice::data || code==Notice::generator ||
                           code==Notice::oil || code==Notice::pressure;
        if(headset && !inside)return;
        const Vec location=s.seat+profile.mount;
        const Vec offset=s.right*location.x+s.up*location.y+s.aft*location.z;
        const bool monitor=inside && !listener.inside;
        const Vec relative=monitor ? profile.mount : s.pos+offset-eye;
        const double distance=relative.length();
        const double pan=headset?0.:std::clamp((monitor?relative.normalized().x:relative.normalized().dot(listener.right))*.93,-.877,.877);
        const double airloss=1./(1.+std::pow(distance/1.31,1.32));
        const double door=s.canopy;
        const double scale=headset?.416:inside?.68*airloss*std::lerp(1.,.836,door):
                            airloss*(.021+.818*door)*(.54+.46*std::max(.0,path.direction.dot(s.up)));
        const double filter=headset?3420.:inside?6800.:std::lerp(475.,4860.,door);
        const double tone=profile.carrier*(headset?1.:path.doppler);
        const double t=s.age;
        const auto gate=[&](double period,double length,double delay=0.) {
            if(t<delay)return 0.;
            const double phase=std::fmod(t-delay,period);
            return ease(0.,.012,phase)*ease(length+.018,length,phase);
        };
        const double phase=t/profile.beat;
        double f=tone,level=0.,dual=0.,depth=.0;
        switch(code){
        case Notice::fire_left:case Notice::fire_right:
            level=.95*gate(.514,.413);dual=.32;
            f*=1.+.12*std::sin(phase*4.37);
            break;
        case Notice::pull_up:
            f*=1.181;level=gate(.475,.185)+.94*gate(.475,.143,.251);dual=.242;break;
        case Notice::stall:f=profile.buzz;level=.849;depth=.636;break;
        case Notice::limit:level=.853*gate(.244,.121);f*=1.393;dual=.14;break;
        case Notice::gear:level=gate(.95,.65)*.851;f=profile.buzz*.784;depth=.436;break;
        case Notice::test:level=gate(1.24,.481);dual=.24;depth=.345;break;
        default:level=gate(4.16,.197)+.781*gate(4.16,.163,.315);f*=.769;dual=.174;break;
        }
        if(code==Notice::fire_left || code==Notice::fire_right) {
            if(inside)sustain(key+1,Tone,.115*level,tone*1.645,code==Notice::fire_left?-.45:.45,3600.);
        }
        sustain(key,Tone,level*scale,f,pan,filter);
        sustain(key,Pulse,level*depth*scale,profile.buzz*.471,pan,filter);
        sustain(key+2,Tone,level*dual*scale,f*profile.formant,pan,filter);
    }
    void source(const Emitter& a,const Source& s,const Path& path,bool second=false) {
        if(path.distance>6600.)return;
        const bool inside=listener.inside && a.id==own;
        const double closed=listener.inside?1.-emitters.at(own).history.front().canopy:0.;
        const double pan=inside?0.:-path.direction.dot(listener.right)*.931;
        const double aft=inside?-.65:path.direction.dot(s.aft);
        const double nozzle=.54+.66*ease(-.96,.91,aft);
        const double intake=.412+.74*ease(.81,-.9,aft);
        const double size=1./std::sqrt(std::max(s.count,1));
        const double intensity=(inside?.817:spread(path.distance))*
            (second?.438:1.)*(1.-closed*(inside?.27:.68));
        const double cutoff=std::lerp(17200./(1.+.00235*path.distance),
                     inside?2640.:1160.,closed);
        const double speed=path.doppler;
        const int key=100+(a.id*2+int(second))*(max_engines+1);
        if(!second && !(a.id==own && listener.cockpit_feedback && !listener.inside))
            annunciator(a,s,path,26000+a.id*4,inside);
        const bool hybrid=a.model=="B-36J";
        const bool prop=a.model=="Tu-95MS" || a.model=="C-130H" || a.model=="SH-5";
        const bool heavy=a.model.starts_with("B7") || a.model.starts_with("A3");
        const double family=a.model=="MiG-29A"?.914:a.model=="F-5A"?1.214:a.model=="F-5E"?1.187:
            a.model.starts_with("Su-")?.872:heavy?.756:hybrid?.81:1.;
        for(int i=0;i<s.count;++i){
            const auto& e=s.engine[i];
            if(e.n1<.002 && !e.stage && e.n2<.002)continue;
            const bool radial=(hybrid && i<6) || prop;
            const double spread_pan=s.count>1 ? (i%2?.19:-.19)*(inside?1.:16./(16.+path.distance)) : 0.;
            const double side=std::clamp(pan+spread_pan,-.96,.96);
            const double osc=1.+.0029*((i*7)%9-4);
            const double dt=speed*osc*family;
            const double n=e.n1,core=e.n2;
            const double rpm=ease(.008,.52,core);
            const double fire=ease(0.,154.,e.flow);
            const double load=ease(.368,.966,n);
            const double boost=e.wet;
            const double thrust=std::sqrt(std::clamp(e.force/65000.,.0,2.6));
            const double amp=intensity*size;
            auto bed=[&](int clip,double gain,double rate,double lp=1.) {
                sustain(key+i,clip,amp*gain,rate*dt,side,cutoff*lp);
            };
            if(radial) {
                const double rev=std::max(n*.78+core*.22,.085);
                bed(Radial,fire*(.32+.61*rev),.42+.866*rev);
                bed(Pulse,.28*rev,(hybrid?23.3:29.)*rev);
                bed(Rotor,.236*rev,(hybrid?67.:88.)*rev);
                bed(Ram,.126*rev,.37+.718*rev);
                if(prop)bed(Turbine,.124*rev,.48+.62*core);
            } else {
                // Low and high spools are driven separately. A windmilling
                // unlit engine has compressor sound but no combustion bed.
                const double main=fire*(.34+.66*thrust);
                bed(Cold,(.41-.268*load)*rpm*intake,.51+.886*n);
                bed(Turbine,(.082+.16*load)*rpm*intake,.396+.921*core,1.55);
                bed(Tone,(.036+.041*load)*rpm*intake,297.+1604.*core,1.8);
                bed(Rotor,(.068+.152*load)*rpm,16.+118.6*n);
                bed(Dry,(.177+.374*main)*fire,.516+.58*core);
                bed(Hot,main*nozzle*(.087+.703*load+.324*boost),.63+.395*n+.041*boost);
                bed(Buffet,main*nozzle*(.19+.416*boost),.756+.347*n);
                bed(Air,main*nozzle*(.12+.23*boost),.66+.315*core);
                if(e.stage==1 || e.stage==2) {
                    bed(Starter,(.402-.346*ease(.21,.54,core)),.341+1.725*core,1.66);
                    bed(Ram,.201-.128*ease(.22,.51,core),.86+.47*core);
                }
            }
            const double rough=(1.-e.health)*rpm;
            bed(Rattle,.351*rough,.613+.418*n);
        }
    }
    void arrival(Emitter& a) {
        const auto& items=a.history;
        if(items.empty())return;
        const auto& latest=items.front();
        const Vec displacement=eye-latest.pos;
        const bool attached=a.id==own && (listener.inside ||
                            (displacement.length()<155. && (listener.velocity-latest.vel).length()<35.));
        if(attached) {
            source(a,latest,{displacement.normalized(),0.,displacement.length(),1.,1.});
            a.front=false;a.primed=false;
            return;
        }
        // Retain both branches of an overtaking source. Sample from the
        // source state when the sound was emitted, not its visible state now.
        bool heard=false,front=false;
        double age=-1;
        for(std::size_t i=0;i+1<items.size();++i){
            const auto& start=items[i];const auto& finish=items[i+1];
            if(start.time<=finish.time)continue;
            const double young=now-start.time,old=now-finish.time;
            // A uniform air mass advects the wave centre from emission
            // until reception. Resolve both velocities in that same frame.
            const Vec rel=start.pos-eye+wind*young;
            const Vec velocity=(start.pos-finish.pos)/(old-young)-wind;
            const double max_move=velocity.length()*(old-young);
            if(rel.squared()>std::pow(old*c+max_move,2))continue;
            if(young*c>max_move && rel.squared()<std::pow(young*c-max_move,2))continue;
            const auto paths=propagate(rel,velocity,listener.velocity-wind,c,young,old);
            for(int j=0;j<paths.count;++j){
                const auto& path=paths.wave[j];
                if(std::abs(path.age-age)<1.e-5)continue;
                const bool supersonic=velocity.squared()>c*c*1.0004;
                const bool trailing=path.slope<0.;
                if(supersonic && path.distance>12.){
                    front=true;
                    if(a.primed && !a.front && now-a.boom>2.15 && !listener.inside &&
                       (trailing || std::abs(path.slope)<.55)) {
                        const double amplitude=std::clamp(1.18*std::pow(260./std::max(28.,path.distance),.36),.19,1.42);
                        play(Shock,amplitude,1./std::clamp(.843+path.distance*.00013,.883,1.46),
                             -.747*path.direction.dot(listener.right),11700./(1.+path.distance*.0014));
                        a.boom=now;++status.booms;
                    }
                }
                if(path.distance<status.closest_m) {
                    status.closest_m=path.distance;status.doppler=path.doppler;
                }
                const auto& emitted=(path.age-young)<(old-young)*.5?start:finish;
                source(a,emitted,path,heard);
                age=path.age;
                if(heard){a.front=front;a.primed=true;return;}
                heard=true;
            }
        }
        a.primed=true;a.front=front;
    }

    void airframe(const Source& s,const Json& state,const Source* prev){
        const bool cabin=listener.inside;
        const double closed=cabin?1.-s.canopy:0.;
        const double d=(eye-s.pos).length();
        if(!cabin && (d>155. || (listener.velocity-s.vel).length()>35.))return;
        const double w=cabin?.96:spread(d)*.72;
        const double tas=state.value("tas",0.);
        const double n=state.value("nz",1.);
        const double pressure=state.value("qbar",.61*tas*tas);
        const double speed=std::sqrt(std::clamp(pressure/25600.,0.,2.41));
        const double ions=ease(14.,27.,state.value("volts",0.));
        const double gust=ease(120.,940.,pressure)*ease(8.,20.2,std::abs(state.value("alpha",0.)))+.516*ease(3.1,8.3,std::abs(n));
        const double buffet=std::min(1.62,gust+.538*s.brake+.29*s.gear);
        double moving=0.;
        if(prev)for(int i=0;i<3;++i)
            if(std::abs(s.legs[i]-prev->legs[i])>.000008) moving+=1./3.;
        const bool flap=prev && std::abs(s.flap-prev->flap)>.000008;
        const bool panel=prev && std::abs(s.brake-prev->brake)>.000008;
        const double door=prev && std::abs(s.canopy-prev->canopy)>.000008?1.:0.;
        const double rate=.633+.434*speed;
        const double ground=state.value("wow",false)?ease(.8,39.,s.vel.length()):0.;
        const double brake=ground*state.value("brake",0.);
        const double strain=ease(1.57,6.4,std::abs(n))+.53*speed*buffet;
        const double filter=std::lerp(14200.,4030.,closed);
        for(int ear=0;ear<2;++ear){
            const double p=ear?1.:-1.;
            const double detune=1.+p*.019;
            auto bed=[&](int clip,double gain,double pitch,double pan,double lp){
                sustain(3+ear,clip,w*gain,pitch*detune,p*pan,lp);
            };
            const double volts=state.value("volts",0.);
            bed(Fan,(cabin?.143:.015)*ions*(state.value("vent",true)?1.:.326), .672+.324*volts/28.,.26,13700.);
            bed(Wind,speed*speed*(.356-.166*closed),rate,.75,filter);
            bed(Air,(.069+.122*s.canopy)*speed,.56+.47*speed,.65,filter*1.55);
            bed(Buffet,speed*(.062+.25*buffet),.748+.228*speed,.31,530.);
            bed(Ram,speed*(.081*s.gear+.103*s.brake),rate*.725,.46,filter);
            // Surface actuators live on the wings. Their movement, not a
            // key press, drives the exterior sound even with the canopy shut.
            const Vec mount=s.pos+s.right*(p*(flap?2.42:1.11))+s.aft*(flap?1.37:0.)-s.up*.62;
            const Vec relative=mount-eye;
            const double distance=relative.length();
            const double pan=cabin?p*.28:relative.normalized().dot(listener.right);
            const double actuation=.117*moving+.068*door+.077*flap+.063*panel;
            const double gain=cabin?.86:1./(1.+std::pow(distance/5.4,1.63));
            sustain(3+ear,Actuator,gain*actuation,detune*(1.-.25*door+.119*flap),pan,cabin?3170.:6430.);

            bed(Rolling,.258*ground,.27+.86*ground,.46,1300.);
            bed(Rattle,.074*strain+.094*brake,.728+.221*speed,.49,filter);
        }
    }
    void feedback(const Emitter& a,const Source& s,const Json& state){
        if(!listener.inside && !listener.cockpit_feedback)return;
        if(!listener.inside)annunciator(a,s,Path{},26000+a.id*4,true);
        if(!state.value("powered",false) || s.alarm || state.value("mode",1)==1)return;
        const double level=state.value("signal",0.);
        if(level>.02)for(int ear=0;ear<2;++ear){
            const double side=ear?1.:-1.;
            const double f=state.value("locked",false)?281.:88.+level*64.;
            sustain(3+ear,Pulse,.0432*(.24+level),f*(1.+side*.019),side*.09,2910.);
        }
    }
    double hz=120.;
    void event(const Json& e) {
        const bool mine=e.at("actor").get<int>()==own;
        const auto key=e.at("key").get<std::string>();
        const double val=e.value("value",0.);
        const int part=e.value("part",-1);
        const int tick=e.at("tick").get<int>();
        if(tick<=event_tick)return;
        const auto pos=Vec::between(anchor,geo(e.at("position")));
        const double t=e.contains("timeMs")?e.at("timeMs").get<double>()*.001:(tick+e.value("fraction",0.))/hz;
        const bool near=mine && ((pos-eye).length()<61. || listener.inside);
        // Console switches radiate at the panel. Outside a closed canopy
        // their sound at a chase camera falls below the voice threshold.
        const auto& aircraft=emitters.at(own).history.front();
        auto console_sound=[&](int sample,double gain,double rate,double lateral) {
            if(!mine)return;
            const bool in_cabin=listener.inside || listener.cockpit_feedback;
            const Vec panel=aircraft.seat+Vec{lateral,-.27,-.382};
            const Vec rel=aircraft.pos+aircraft.right*panel.x+aircraft.up*panel.y+aircraft.aft*panel.z-eye;
            const double range=rel.length();
            const double scale=in_cabin?1.:std::lerp(.007,.57,aircraft.canopy)/(1.+range*range*1.5);
            const double pan=in_cabin?lateral:rel.normalized().dot(listener.right);
            play(sample,scale*gain,rate,pan,in_cabin?13300.:std::lerp(480.,5220.,aircraft.canopy));
        };
        const double jitter=.972+std::fmod(std::abs(tick*11.+part*17.),53.)*.00118;
        auto effect=[&](int clip,double gain,double rate) {
            if(pending.size()>=128)return;
            if(near && (pos-eye).length()<12.)play(clip,gain*(listener.inside?.67:1.),rate*jitter,
                part>=0?(part%2?-.17:.17):0.,listener.inside?4150.:16600.);
            else pending.push_back({clip,pos,t,gain,rate*jitter});
        };
        if((key=="mount_lost" || key=="separation") && e.contains("vibration")){
            const auto& v=e.at("vibration");
            if(v.is_array() && v.size()==3 && v[0].is_number() && v[1].is_number() && v[2].is_number()){
                const double frequency=v.at(0),energy=v.at(1),loss=v.at(2);
                // Damped elastic modes. Ratios approximate the bending
                // modes of a cantilever. Modal radiation is a game fit.
                bool audible=false;
                const auto emit=[&](double ratio,double weight){
                    const double f=frequency*ratio;
                    if(!(f>8. && f<13000. && energy>0. && loss>0.))return;
                    const double gain=weight*std::sqrt(energy/(energy+4.));
                    if(gain<.001)return;
                    audible=true;
                    const double damping=loss*std::sqrt(ratio);
                    if(near && listener.inside){
                        const double side=(pos-eye).dot(listener.right);
                        play(Tone,gain,f,std::tanh(side*.31),4300.,damping);
                    }else if(pending.size()<128)pending.push_back({Tone,pos,t,gain,f,damping});
                };
                emit(1.,1.08);emit(6.267,.75);emit(17.55,.54);emit(34.39,.37);
                if(audible){
                    const double speed=std::clamp(std::sqrt(frequency/55.),.38,2.5);
                    const double gain=2.06*std::sqrt(energy/(energy+16.));
                    const double decay=loss+frequency*.79;
                    if(near && listener.inside)
                        play(Fracture,gain,speed,std::tanh((pos-eye).dot(listener.right)*.31),5910.,decay);
                    else if(pending.size()<128)pending.push_back({Fracture,pos,t,gain,speed,decay});
                    return;
                }
            }
        }
        if(key=="lightning"){
            // Stagger the pressure arrivals using the existing delayed
            // wavefront queue, including when the observer is moving.
            if(pending.size()<124){
                const double intensity=.36+1.79*val;
                pending.push_back({Shock,pos,t,intensity,.61});
                pending.push_back({Blast,pos+Vec{0.,390.,0.},t,.76*intensity,.44});
                pending.push_back({Shock,pos+Vec{0.,900.,0.},t,.58*intensity,.38});
            }
        }
        else if(key=="escape_handle")console_sound(Switch,.61,.74,0.);
        else if(key=="canopy_release")effect(Lock,1.07,.82);
        else if(key=="eject")effect(EscapeJet,2.05,1.);
        else if(key=="seat_release")effect(Relay,.61,.75);
        else if(key=="parachute")effect(Air,.54,.56);
        else if(key=="touchdown")effect(Tyre,.34+.714*ease(.11,6.5,val),1.13-std::min(.34,val*.047));
        else if(key=="impact" || key=="collision") {
            effect(Crush,.88,.94);
            if(val>14.)effect(Metal,.642,.659);
        } else if(key=="breakup" || key=="water_breakup") {
            effect(Crush,.87,.746);
            if(key=="breakup")effect(Blast,.84+.48*ease(1.,6.,val),.799);
        } else if(key=="mount_lost"){
            // The mount and its separation share a tick. One joint snap
            // and a short bending tail, spatialised at the broken rack.
            const double loaded=e.value("weapon",0)>0?1.:.48;
            const double strain=ease(.4,2.6,val);
            effect(Lock,.66*loaded,1.21);
            effect(Metal,loaded*(.71+.3*strain),.72-.19*strain);
        } else if(key=="separation" && (part<Pylon0 || part>=part_count))effect(Metal,.526,.629+.17*(part%4));
        else if(key=="part_impact")effect(Crush,.541,.997);
        else if(key=="spill")effect(Blast,.224+.26*ease(5.,475.,val),1.143);
        else if(key=="water" || key=="water_fragment")effect(Air,.314,1.37);
        else if(key=="scrape")effect(Crush,.334,1.216);
        else if(key=="direct" || key=="proximity" || key=="surface")effect(Blast,1.24,.927);
        else if(key=="release")effect(Ignite,.71,1.65);
        else if(key=="gun")effect(Burst,.72,1.15);
        else if(key=="latch" || key=="jettison")effect(Lock,.32,.933);
        else if(mine && (key=="power" || key=="start" || key=="engine1" || key=="engine2"))
            console_sound(Relay,.511,jitter,-.392);
        else if(mine && (key=="radar" || key=="gear" || key=="flaps" || key=="arm" ||
                        key=="mode" || key=="canopy" || key=="airbrake" || key=="parking" ||
                        key=="nav_lights" || key=="landing_lights" || key=="taxi_lights" || key=="panel_lights" || key=="trim" || key=="level" || key=="next_weapon" || key=="assist"))
            console_sound(Switch,.428,jitter*(val>.5?1.08:.94),key=="gear"?-.38:key=="flaps"?-.45:.178);
    }
    // A source may already have left the world when its sound catches
    // the camera. Keep short, sparse acoustic tracks for visible objects.
    void projectiles(const Json& packet){
        if(packet.contains("objects"))for(const auto& o:packet.at("objects")){
            const Vec position=Vec::between(anchor,geo(o.at("position")));
            const int id=o.at("id").get<int>();
            if((position-eye).squared()>1200.*1200. || (flybys.size()>=128&&!flybys.contains(id)))continue;
            auto& pass=flybys[id];
            auto& h=pass.history;
            if(h.empty()){
                pass.round=o.value("type",0)==1;
                pass.channel=30000+2*(pass_channel++%2048);
            }
            if(!h.empty() && now<=h.front().time)continue;
            if(!h.empty() && now-h.front().time>.18)h.clear();
            if(h.size()>=2 && now-h[1].time<.022)h.pop_front();
            h.push_front({position,now,o.value("power",0.)});
        }
        for(auto& [id,pass]:flybys){
            auto& h=pass.history;
            while(!h.empty() && now-h.back().time>1.65)h.pop_back();
            for(std::size_t i=1;i<h.size();i++){
                const auto& a=h[i-1];const auto& b=h[i];
                const double duration=a.time-b.time;
                if(duration<=1.e-5)continue;
                const double young=now-a.time,old=now-b.time;
                const Vec current=a.pos-eye+wind*young;
                const Vec velocity=(a.pos-b.pos)/duration-wind;
                if(current.length()>old*c+velocity.length()*duration)continue;
                const Paths paths=propagate(current,velocity,listener.velocity-wind,c,young,old);
                if(!paths.count)continue;
                const auto& path=paths.wave[0];
                const double side=std::clamp(-path.direction.dot(listener.right),-.98,.98);
                const double range=path.distance;
                const double pitch=path.doppler;
                const double level=(listener.inside?.44:1.)*ease(530.,270.,range);
                const double velocity_gain=ease(42.,286.,(velocity-(listener.velocity-wind)).length());
                const double close=level/(1.+range/(pass.round?13.:58.));
                const double filter=(listener.inside?5220.:17220.)/(1.+range*.002);
                if(!pass.passed && velocity_gain>.32 && range<(pass.round?56.:205.)){
                    pass.passed=true;++status.flybys;
                    if(velocity.length()>c)
                        play(Shock,close*(pass.round?.471:.72),pass.round?2.31:1.71,side,filter);
                }
                sustain(pass.channel,Air,close*velocity_gain*(pass.round?.42:.695),
                        (pass.round?2.11:1.35)*pitch,side,filter);
                if(!pass.round){
                    sustain(pass.channel,Ram,close*.453*velocity_gain,.893*pitch,side,filter*.74);
                    sustain(pass.channel,Hot,level*spread(range)*a.burn*.37,1.53*pitch,side,filter*.87);
                }
                break;
            }
        }
        std::erase_if(flybys,[](const auto& track){return track.second.history.empty();});
    }
    void receive(const Json& j,const Observer& obs){
        hz=std::clamp(j.value("hz",120.),double(min_physics_hz),double(max_physics_hz));
        const auto tick=j.at("tick").get<int>();
        const double time=tick/hz;
        const auto& pose=j.at("own");
        const int slot=pose.at("slot").get<int>();
        const Geo pos=geo(pose.at("position"));
        if(slot!=own || now>time || time-now>1. || tick==0)reset();
        if(now<0)anchor=pos;
        own=slot;
        listener=obs;
        const Vec next_eye=Vec::between(anchor,pos)+listener.offset;
        if((next_eye-eye).length()>256. || listener.inside!=was_inside){
            // Teleporting between cameras is not the arrival of a new wave.
            for(auto& [_,p]:emitters)p.primed=false;
            flybys.clear();
            if(now>=0 && (next_eye-eye).length()>256.)pending.clear();
        }
        eye=next_eye;was_inside=listener.inside;
        now=time;
        const auto& state=j.at("state");
        wind={};
        if(state.contains("wind") && state.at("wind").is_array() && state.at("wind").size()==3){
            const auto w=vector(state.at("wind"));
            wind={w.y,w.z,-w.x};
        }
        // Representative temperature along the path. No vertical wind
        // gradient or refraction in this uniform-medium approximation.
        const double t=state.value("airC",15.-.0065*std::clamp(pos.alt,0.,11000.));
        const double dz=std::clamp(pos.alt+listener.offset.y,0.,11000.)-std::clamp(pos.alt,0.,11000.);
        const double local_c=state.value("soundMps",std::sqrt(std::max(170.,273.15+t)*401.87));
        c=std::sqrt(std::max(170.*401.87,local_c*local_c-.0065*dz*401.87));
        staging.size=0;
        status.closest_m=1.e8;status.doppler=0.;
        auto update=[&](const Json& p) {
            const int id=p.at("slot").get<int>();
            if(id<0 || id>1024)return;
            auto& actor=emitters[id];
            if(actor.id!=id){
                actor.id=id;
                actor.model=p.at("id").get<std::string>();
            }
            auto& h=actor.history;
            Source newest=decode(p,now,anchor);
            const auto* prev=h.empty()?nullptr:&h.front();
            if(prev && prev->time==now && h.size()>1)prev=&h[1];
            if(prev && prev->time<now && now-prev->time<.35 && id==own)
                mechanical(*prev,newest,true);
            if(id==own){
                airframe(newest,j.at("state"),prev);
                feedback(actor,newest,j.at("state"));
            }
            if(h.size()>=2 && h[0].time-h[1].time<.03332)h.pop_front();
            else if(!h.empty() && h.front().time==now)h.pop_front();
            if(!h.empty() && now-h.front().time>.355){h.clear();actor.primed=false;}
            h.push_front(newest);
            while(!h.empty() && now-h.back().time>retention)h.pop_back();
        };
        update(pose);
        if(j.contains("peers"))for(const auto& p:j.at("peers"))update(p);
        for(auto& [_,actor]:emitters)arrival(actor);
        std::erase_if(emitters,[&](const auto& e){return now-e.second.history.front().time>retention;});
        projectiles(j);
        int last_tick=event_tick;
        if(j.contains("events"))for(const auto& e:j.at("events")){
            event(e);last_tick=std::max(last_tick,e.at("tick").get<int>());
        }
        event_tick=last_tick;
        std::erase_if(pending,[&](const Event& e){
            const Vec rel=e.pos-eye;
            const double d=rel.length();
            if(now-e.at>retention)return true;
            if((now-e.at)*c<d)return false;
            const double factor=listener.inside?.49:1.;
            play(e.clip,e.gain*spread(d*.446)*factor,e.rate,
                 listener.right.dot(rel.normalized())*.81,16900.*factor/(1.+d*.0021),e.loss);
            return true;
        });
    }
    void latch(){
        const unsigned epoch=generation.load(std::memory_order_acquire);
        if(audio_generation!=epoch){
            streams.clear();
            envelope=hpf[0]=hpf[1]=memory[0]=memory[1]=0;
            volume=0;delay.fill({});write=0;audio_generation=epoch;
        }
        auto current=tail.load(std::memory_order_relaxed);
        const auto end=head.load(std::memory_order_acquire);
        for(;current!=end;current=(current+1)%buffer_count){
            const auto& p=updates[current];
            if(p.epoch!=audio_generation)continue;
            cabin=p.inside;
            for(auto& s:streams)if(!s.once)s.tl=s.tr=0;
            for(unsigned i=0;i<p.size;++i){
                const auto& cmd=p.items[i];
                if(cmd.slot<0)trigger_voice(cmd.clip,cmd.gain,cmd.rate,cmd.pan,cmd.cutoff,cmd.loss);
                else set_voice(cmd.slot,cmd.clip,cmd.gain,cmd.rate,cmd.pan,cmd.cutoff);
            }
        }
        tail.store(current,std::memory_order_release);
    }
    void render(std::span<Stereo> buffer){
        latch();
        std::fill(buffer.begin(),buffer.end(),Stereo{});
        std::erase_if(streams,[&](auto& voice){return !voice.render(buffer,bank[voice.clip]);});
        voices.store(int(streams.size()),std::memory_order_relaxed);
        const float wet=cabin?.11f:.073f;
        float top=0;
        for(auto& frame:buffer){
            const auto& a=delay[(write-(cabin?167:1709))&8191];
            const auto& b=delay[(write-(cabin?317:3373))&8191];
            const auto& d=delay[(write-(cabin?479:6211))&8191];
            const Stereo reflection{a.right*.44f+b.left*.37f-d.right*.23f,
                                    a.left*.46f+b.right*.34f-d.left*.22f};
            delay[write]={frame.left+.372f*reflection.left,frame.right+.372f*reflection.right};
            write=(write+1)&8191;
            volume+=.00072*(1.-volume);
            const auto channel=[&](float x,int index) {
                hpf[index]=x-memory[index]+.9979f*hpf[index];
                memory[index]=x;
                return hpf[index]*float(volume);
            };
            float l=channel(frame.left+reflection.left*wet,0);
            float r=channel(frame.right+reflection.right*wet,1);
            const auto amp=std::max(std::abs(l),std::abs(r));
            envelope=std::max(amp,envelope*.99979f);
            // Stereo-linked peak hold prevents a transient pulling the image
            // to one side. Leave headroom for host mixing and sample conversion.
            const float g=.903f/std::max(.886f,envelope);
            frame={l*g,r*g};
            top=std::max(top,amp*g);
        }
        peak.store(top,std::memory_order_relaxed);
    }
};
Scene::Scene(const std::string& root):impl_(std::make_unique<Impl>(root)){}
Scene::~Scene()=default;
void Scene::listen(std::string_view frame,const Observer& observer){
    if(!observer.offset.finite() || !observer.velocity.finite() || !observer.right.finite())
        throw std::invalid_argument("Invalid acoustic observer");
    impl_->receive(Json::parse(frame),observer);
    impl_->publish();
}
void Scene::mix(std::span<Stereo> output){impl_->render(output);}
Metrics Scene::metrics() const{
    auto m=impl_->status;
    m.voices=impl_->voices.load(std::memory_order_relaxed);
    m.peak=impl_->peak.load(std::memory_order_relaxed);
    return m;
}
void Scene::clear(){impl_->reset();}
} // namespace aircombat::audio
