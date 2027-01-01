// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/acoustics.hpp>
#include <aircombat/acoustic_field.hpp>
#include <aircombat/rain.hpp>
#include <aircombat/rotor.hpp>
#include <aircombat/dynamics.hpp>
#include <aircombat/gear.hpp>
#include <aircombat/motion.hpp>
#include <aircombat/structure.hpp>
#include <aircombat/instruments.hpp>
#include <aircombat/flight.hpp>
#include <json.hpp>
#include <array>
#include <atomic>
#include <cstdint>
#include <deque>
#include <fstream>
#include <limits>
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
// Channel keys and start phases follow these numbers. Lock is no longer
// played, its place is kept so that no other voice changes phase.
enum Sample {
    Cold,Dry,Hot,Turbine,Starter,Radial,Fan,Wind,Buffet,Ram,Rolling,Actuator,Rattle,Air,
    Switch,Relay,Lock,Ignite,Burst,EscapeJet,
    Tone,Rotor,Pulse,Fracture,Front,Expansion,Drops,Crackle,Turbulence,ModeWave,
    Rain,JetMix,Rocket,Cannon,HeavyCannon,Count
};
constexpr const char* names[]={
    "cold","dry","hot","turbine","starter","radial","fan","wind","buffet","ram",
    "rolling","actuator","rattle","air","switch","relay","lock","ignite","burst","escape-jet"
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
        if(which==ModeWave || which==Crackle || which==Rain || which==JetMix){wave={0.f,0.f};return;}
        if(which==Expansion || which==Front){
            // Unit-shape pressure sources. Duration is set by the measured
            // transit time at emission, not by a named explosion clip.
            const int n=which==Expansion?3072:3840;
            wave.resize(n+1);
            double mean=0.;
            for(int i=0;i<n;++i){
                const double t=double(i)/n;
                const double value=which==Front?
                    (1.-2.*t)*std::tanh(180.*t)*std::tanh(180.*(1.-t)):
                    (1.-12.*t)*std::exp(-12.*t)*std::tanh(520.*t);
                wave[i]=float(value);mean+=value;
            }
            for(int i=0;i<n;++i)wave[i]-=float(mean/n);
            if(which==Front){
                // Retain the N-wave transit time and both pressure edges.
                // Parallel AC coupling makes the edges survive small
                // speakers without adding a second arrival or a pitched tone.
                float low=0.f;
                double dc=0.;
                for(int i=0;i<n;++i){
                    low+=.011f*(wave[i]-low);
                    wave[i]=.94f*wave[i]+.69f*(wave[i]-low);
                    dc+=wave[i];
                }
                for(int i=0;i<n;++i)wave[i]-=float(dc/n);
            }
            wave.back()=0.f;
            return;
        }
        // Unit-period wavetables for rotating machinery and local warning circuits.
        // One cycle per nominal second makes read speed the frequency in Hz.
        wave.resize(sample_rate+1);
        if(which==Fracture || which==Drops || which==Turbulence){
            // A reproducible broadband excitation for many short, irregular
            // contacts during rupture. No fixed time envelope: the released
            // joint sets playback speed, radiated amplitude and decay.
            const int length=6*sample_rate+577;
            wave.resize(length+1);
            unsigned seed=0x52c7123u+unsigned(which)*7919u;
            double asperity=0.,low=0.,dc=0.,slow=0.,res=0.,prior=0.;
            for(int i=0;i<length;++i){
                seed=1664525u*seed+1013904223u;
                const double x=double(seed)/2147483648.-1.;
                const double x4=x*x*x*x;
                const double hit=x*x4*x4;
                asperity+=.47*(hit-asperity);
                low+=.19*(asperity-low);
                dc+=.018*(low-dc);
                slow+=.004*(dc-slow);
                if(which==Fracture)wave[i]=float(1.4*(low-dc)+.34*(asperity-low));
                else if(which==Turbulence)wave[i]=float(6.5*(dc-slow)+1.8*(low-dc));
                else{
                    // Random, short droplet impacts excite a lightly damped
                    // shell. Their rate and transmission come from the rain
                    // flux, airspeed and canopy in the current snapshot.
                    const double next=1.902*res-.976*prior+(std::abs(x)>.991?.13*x:0.);
                    prior=res;res=next;
                    wave[i]=float(.74*res+.22*hit);
                }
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
// One vibrating body has one propagation path. Solve its independent
// damped partials within a single spatial voice so a shower of fragments
// does not evict neighbouring motors or the tail of the previous impact.
struct Spectrum {
    BurstField field{};
    static constexpr unsigned limit=7;
    std::array<PanelMode,limit> modes{};
    unsigned count=0;
    void add(double hz,double loss,double amplitude){
        if(count<limit && hz>0. && hz<sample_rate*.45 && loss>0. && amplitude>0.)
            modes[count++]={hz,loss,amplitude};
    }
};
// Broad-band force fluctuations passing through two first-order poles.
// Variance compensation keeps the drive comparable as geometry changes.
struct TextureBand {
    float fast=0.,slow=0.,a=0.,b=0.,scale=0.,last=0.;
    bool steep=false;
    // A force that builds up and dies away has no 6 dB per octave tail. The
    // second pole keeps small and large pieces apart above their own band.
    void open(double lo,double hi,bool rounded=false) {
        const double l=1.-std::exp(-tau*lo/sample_rate);
        const double h=1.-std::exp(-tau*hi/sample_rate);
        const double variance=(h/(2.-h)+l/(2.-l)-2.*l*h/(h+l-h*l))/3.;
        a=float(h);b=float(l);
        steep=rounded;
        const double kept=steep?(2.-2.*h+h*h)/((2.-h)*(2.-h)):1.;
        scale=float(1./std::sqrt(std::max(1.e-10,variance*kept)));
    }
    float next(float x) {
        fast+=a*(x-fast);slow+=b*(x-slow);
        if(!steep)return (fast-slow)*scale;
        last+=a*(fast-slow-last);
        return last*scale;
    }
};

// A continuum of small drops and a sparse train of larger impacts. Both
// excite broad bands on the surface, with no pitched loop or fixed beat.
// Drive is calculated on the producer, noise and envelopes on the audio
// thread. The same two bands model the fine and large eddies of a jet.
struct NoiseDrive {
    float body=0.,edge=0.,detail=0.,fraction=0.;
};
struct FlowNoise {
    TextureBand body,edge;
    std::uint32_t seed=1;
    float chance=0.,scale=0.,detail=0.,flutter=0.,pool=0.,decay=0.;
    void tune(NoiseDrive d){
        body.open(.29*d.body,1.94*d.body,true);
        edge.open(.31*d.edge,1.75*d.edge,true);
        chance=std::clamp(d.fraction,0.f,.75f);
        // Below a few large hits per second leave most power in the
        // continuous spray. Do not amplify isolated drops without bound.
        decay=float(std::exp(-std::clamp(d.body*.44f,90.f,590.f)/sample_rate));
        scale=(1.f-decay)/(.00013f+chance);
        detail=d.detail;
    }
    float noise(){
        seed^=seed<<13;seed^=seed>>17;seed^=seed<<5;
        return float(seed>>8)*(1.f/8388608.f)-1.f;
    }
    float rain(){
        const float x=noise(),u=noise();
        // Spread a strike over its local decay. Pressure from incoherent
        // impacts adds in mean square. At high flux the drops merge into
        // a shower, at low flux the pane dies away between isolated taps.
        pool=pool>1.e-9f?pool*decay:0.f;
        if(std::abs(u)>1.f-chance){
            const float size=noise();
            pool+=scale*(.22f+2.34f*size*size);
        }
        const float impact=std::sqrt(pool);
        return .43f*body.next((.33f+.74f*impact)*x)+detail*edge.next((.43f+.61f*impact)*noise());
    }
    float jet(){
        const float x=noise();
        flutter+=.0024f*(x-flutter);
        const float roll=body.next(x);
        return (.66f*roll+detail*edge.next(noise()))*
               (1.f+std::clamp(5.8f*flutter+.078f*roll,-.52f,.72f));
    }
};

// The pressure front and turbulent continuation share a single position,
// direction, travel time and priority. The random seed is reproducible
// but independent across simultaneous contacts. No impact samples.
struct BurstVoice {
    TextureBand bulk,wake,cracks,skin;
    BurstField::Source source=BurstField::Source::solid;
    float span=0.f,roll=0.f,fold=0.f,fold_decay=0.f;
    unsigned noise=0;
    float phase=0.,step=0.,direct=0.,broad=0.,edge=0.,late=0.;
    float fast=0.,middle=0.,slow=0.,e=1.,m=1.,s=1.,floor=0.,tearing=0.;
    float ring=0.,ringing=0.,rise=1.,push=0.;
    void begin(const BurstField& f,unsigned seed,double gain){
        if(f.width<=0. || gain<=0.)return;
        noise=seed|1u;
        tearing=float(f.tearing);
        source=f.source;
        const bool contact=source==BurstField::Source::solid && f.tear_hz>0.;
        if(contact){
            span=float(f.texture/sample_rate);
            fold_decay=float(std::exp(-std::max(145.,f.texture*2.3)/sample_rate));
            fold=1.f;
        }else span=float(f.texture*sample_rate);
        rise=f.rise_s>0.?float(1.-std::exp(-1./(f.rise_s*sample_rate))):1.f;
        push=0.f;
        const bool thunder=source==BurstField::Source::thunder;
        const bool gas=source==BurstField::Source::gas;
        bulk.open(.74*f.band_hz,(gas?7.8:thunder?3.3:4.56)*f.band_hz,true);
        wake.open(.44*f.band_hz,1.63*f.band_hz,true);
        if(gas || thunder)skin.open(2.4*f.band_hz,15.*f.band_hz,true);
        cracks.open(contact?std::min(4.2*f.band_hz,.3*f.tear_hz):4.2*f.band_hz,
                    contact?f.tear_hz:std::clamp(16.*f.band_hz+4.7/f.width,1550.,11700.),true);
        ring=0.f;
        if(f.ring>0. && f.ring_s>0.){
            skin.open(f.ring_low,f.ring_high,true);
            ring=float(f.ring);
            ringing=float(std::exp(-1./(f.ring_s*sample_rate)));
        }
        step=float(1./(f.width*sample_rate));
        fast=std::exp(-step);
        middle=float(std::exp(-1./(f.body_s*sample_rate)));
        slow=float(std::exp(-1./(f.tail_s*sample_rate)));
        direct=float(f.front);broad=float(f.body);edge=float(f.edge);late=float(f.tail);
        floor=float(.00018/(gain*std::max(.03,f.tail)));
    }
    float random(){
        noise^=noise<<13;noise^=noise>>17;noise^=noise<<5;
        return float(noise>>8)*(1.f/8388608.f)-1.f;
    }
    float next(){
        const float x=bulk.next(random()),y=wake.next(random()),u=random();
        // Sparse tearing of metal has a higher crest factor than a gas
        // jet of the same average intensity. Normalize E[(u^5)^2].
        const float z=cracks.next(std::lerp(u,1.9148542f*u*u*u*u*u,tearing));
        push+=rise*(direct*(1.f-phase)*e-push);
        const float wave=push;
        // The front outruns entrained gas and loose material. Allow the
        // coarse turbulence to build during compression then decay more
        // slowly than the high-frequency fracture/jet noise.
        float rip=edge*(.51f+.49f*e)*m*z;
        float moving=(1.f-e)*(broad*m*x+late*s*y*(.82f+.18f*std::abs(x)));
        if(fold_decay>0.f){
            if(.5f*(random()+1.f)<span)fold=.51f+.74f*std::abs(random());
            else fold*=fold_decay;
            const float texture=.29f+1.31f*fold;
            rip*=texture;
            moving*=.8f+.47f*fold;
        }else if(source==BurstField::Source::gas || source==BurstField::Source::thunder){
            // A rolling pressure field has fluctuating energy over many
            // eddy lifetimes. Avoid repeating the short rigid-body pulse
            // at every vertex of a bolt or stretching one hiss over a blast.
            const bool thunder=source==BurstField::Source::thunder;
            roll+=.0017f*(u-roll);
            const float peaks=.58f+std::min(1.26f,29.f*std::abs(roll));
            const float grit=skin.next(random());
            const float scatter=thunder?.135f:.235f;
            rip=edge*(.86f*e+.14f*m*m)*z+scatter*m*peaks*grit;
            moving=(1.f-e)*peaks*(broad*m*x+late*s*y*(.81f+.17f*std::abs(x)));
        }
        float shell=0.f;
        if(ring>0.f){
            shell=ring*(1.f-e)*skin.next(random())*(.68f+.52f*fold);
            ring=ring>1.e-6f?ring*ringing:0.f;
        }
        e=e>1.e-8f?e*fast:0.f;
        if(span>0.f && source==BurstField::Source::thunder)span-=1.f;
        else{
            m=m>1.e-8f?m*middle:0.f;
            s*=slow;
        }
        phase+=step;
        if(s<floor)noise=0;
        return wave+rip+moving+shell;
    }
};

// Independent, non-looping turbulence for each burning pool or piece.
// Rate includes the source's thermal size, crossflow and Doppler factor.
struct Flame {
    std::uint32_t noise=1;
    float core=0.,flow=0.,edge=0.,breath=0.,front=0.,base=0.;
    float next(double rate){
        noise^=noise<<13;noise^=noise>>17;noise^=noise<<5;
        const float u=float(noise>>8)*(1.f/8388608.f)-1.f;
        const float g=std::clamp(.014f*float(rate),.0004f,.072f);
        edge+=4.7f*g*(u-edge);
        flow+=g*(u-flow);
        core+=.27f*g*(flow-core);
        base+=1.36f*g*(flow-base);
        front+=9.1f*g*(edge-front);
        breath+=.021f*g*(u-breath);
        const float inv=1.f/std::sqrt(g);
        const float flicker=.62f+std::min(1.22f,7.2f*std::abs(breath)*inv);
        // A liquid jet fire has an intermittently corrugated flame front.
        // Keep the large eddies audible under its short pressure changes.
        // No broadband impulse independent of source size and mixing rate.
        const float roar=inv*(.48f*(base-core)+.22f*(flow-base));
        const float fine=inv*(front-flow);
        const float wrinkle=.066f+.053f*std::min(1.8f,std::abs(roar)*4.f);
        return flicker*(roar+wrinkle*fine);
    }
};
struct Partial {
    double a=0.,b=0.,current=0.,previous=0.;
    unsigned left=0;
    void excite(PanelMode mode,double gain){
        const double level=mode.weight*gain;
        if(level<=.00015)return;
        const double omega=tau*mode.hz/sample_rate;
        const double loss=std::clamp(mode.loss_per_s,1.,3500.);
        const double decay=std::exp(-loss/sample_rate);
        a=2.*std::cos(omega)*decay;
        b=decay*decay;
        previous=-mode.weight*std::sin(omega)/decay;
        left=unsigned(std::ceil(sample_rate*std::log(level/.00015)/loss));
    }
    float next(){
        const double value=current;
        current=a*current-b*previous;
        previous=value;
        --left;
        return float(value);
    }
};
// A continuously driven, damped panel. The broadband excitation comes
// from the moving contact patch, so no work means no steady whistle.
// Trapezoidal integration avoids ringing instability while a source moves.
struct DrivenPanel {
    double g=0.,k=1.,mix=0.,target_g=0.,target_k=1.,target_mix=0.;
    double i1=0.,i2=0.;
    void tune(PanelMode m){
        target_mix=m.weight;
        if(m.weight<=0.)return;
        target_g=std::tan(.5*tau*m.hz/sample_rate);
        target_k=std::clamp(2.*m.loss_per_s/(tau*m.hz),.025,.65);
        if(g==0.){g=target_g;k=target_k;}
    }
    float filter(float x){
        if(target_mix==0. && mix<1.e-5){
            if(g>0.)*this={};
            return x;
        }
        constexpr double follow=.00146;
        g+=follow*(target_g-g);
        k+=follow*(target_k-k);
        mix+=follow*(target_mix-mix);
        const double high=(x-(k+g)*i1-i2)/(1.+g*(g+k));
        const double band=i1+g*high;
        i1=band+g*high;
        i2+=2.*g*band;
        return float(std::lerp(double(x),std::sqrt(k)*band,mix));
    }
};
// A fan is not perfectly cyclic in blade pitch. Each blade's upstream
// wave has slightly different arrival and strength. Project one turn
// onto shaft orders below blade passage. A uniform train cancels in
// every one of these orders. The regular passage is kept separately.
// Tables are built once on the producer, never on the mix thread.
struct InletPattern {
    static constexpr int length=2048;
    std::array<float,length+1> buzz{},pass{};
    InletPattern(int blades,unsigned seed){
        auto noise=[&]{
            seed=1664525u*seed+1013904223u;
            return double(seed)/2147483648.-1.;
        };
        std::array<double,36> arrival{},pressure{};
        for(int b=0;b<blades;++b){
            // Effective variation of the shock train in the inlet, not
            // a geometric blade spacing tolerance.
            arrival[b]=tau*(b+.12*noise())/blades;
            pressure[b]=1.+.26*noise();
        }
        for(int order=1;order<blades;++order){
            double re=0.,im=0.;
            for(int b=0;b<blades;++b){
                re+=pressure[b]*std::cos(order*arrival[b]);
                im+=pressure[b]*std::sin(order*arrival[b]);
            }
            // A broadened front is non-singular. Low orders radiate
            // poorly; at the top of the comb the inlet attenuates detail.
            const double k=double(order)/blades;
            const double shape=(1.-std::exp(-420.*k*k))*std::exp(-1.52*k*k)/(1.+4.2*k);
            const double dc=std::cos(tau*order/length),ds=std::sin(tau*order/length);
            for(int j=0;j<length;++j){
                buzz[j]+=float(shape*re);
                const double prior=re;
                re=dc*re+ds*im;
                im=dc*im-ds*prior;
            }
        }
        double energy=0.;
        for(int i=0;i<length;++i)energy+=buzz[i]*buzz[i];
        const auto scale=.37*std::sqrt(length/std::max(1.e-12,energy));
        for(int i=0;i<length;++i){
            buzz[i]*=float(scale);
            pass[i]=float(.25*std::sin(tau*blades*i/length));
        }
        buzz.back()=buzz.front();
        pass.back()=pass.front();
    }
    static const InletPattern* select(int blades,int unit){
        static const InletPattern tables[]={{24,514},{24,316},{36,119},{36,541},{36,908},{36,247}};
        return &tables[blades==24?unit%2:2+unit%4];
    }
};

struct FanDrive {
    const InletPattern* pattern=nullptr;
    float pass=0.,buzz=0.,pass_hz=0.;
};

struct HeatFlow {
    double previous=0.,target=0.,response=0.;
};
// A wave already at the head keeps its direction in world coordinates.
// Reproject the remainder when the camera turns or the canopy opens,
// without starting its pressure transient a second time.
struct WaveTail {
    Vec direction{};
    double gain=0.,cutoff=0.;
    bool thunder=false;
    double level(double seal)const{return gain*(1.-(thunder?.59:.69)*seal);}
    double filter(double seal)const{return std::lerp(cutoff,std::min(thunder?990.:1200.,cutoff),seal);}
    double balance(Vec right)const{return (thunder?.91:.92)*right.dot(direction);}
};
struct Stream {
    int key=-1,clip=-1;
    unsigned delay_samples=0;
    bool once=false,headset=false;
    WaveTail path{};
    float ring=1.f,decay=1.f;
    double phase=0,rate=1,next_rate=1;
    float l=0,r=0,tl=0,tr=0;
    float filter=1,tf=1,low=0;
    // Interaural delay approximates a head-sized acoustic path. A small
    // head-shadow shelf further rolls off the ear opposite a close source.
    std::array<float,64> history{};
    int cursor=0;
    float pan=0,position=0,shadow=0;
    std::array<Partial,Spectrum::limit> modes{};
    unsigned partials=0;
    DrivenPanel panel;
    BurstVoice burst;
    FlowNoise flow;
    Flame flame;
    HeatFlow heat;
    FanDrive fan{};
    float blade=0.,shock=0.,gust=0.;
    unsigned inlet_seed=1;
    TextureBand inflow;
    void set(double gain,double speed,double balance,double cutoff) {
        balance=std::clamp(balance,-.997,.997);
        tl=float(gain*std::sqrt(.5-.5*balance));
        tr=float(gain*std::sqrt(.5+.5*balance));
        next_rate=std::clamp(speed,.048,clip==Tone?7400.:3900.);
        tf=float(1.-std::exp(-tau*std::clamp(cutoff,90.,21100.)/sample_rate));
        pan=float(balance);
    }
    bool render(std::span<Stereo> output,const Clip& bank){
        const auto& data=bank.wave;
        const double n=double(data.size()-1);
        if(tl==0 && tr==0 && l+r<.00006)return false;
        if(delay_samples>0){
            const auto skip=std::min<std::size_t>(output.size(),delay_samples);
            output=output.subspan(skip);
            delay_samples-=unsigned(skip);
        }
        const float smooth=once?.019f:.00146f;
        for(auto& f:output) {
            float raw=0.f;
            if(clip==Rain)raw=flow.rain();
            else if(clip==JetMix)raw=flow.jet();
            else if(clip==ModeWave){
                for(unsigned i=0;i<partials;){
                    if(modes[i].left==0)modes[i]=modes[--partials];
                    else raw+=modes[i++].next();
                }
                if(burst.noise){
                    raw+=burst.next();
                    ring=std::min(1.f,burst.e+burst.m+burst.s*burst.late);
                }else if(partials==0)return false;
            }else if(clip==Expansion && !once){
                const double change=heat.response*(heat.target-heat.previous);
                heat.previous+=change;
                const double pressure=sample_rate*change;
                raw=float(.81*pressure/(std::abs(pressure)+420.));
            }else if(clip==Crackle){
                rate+=.00112*(next_rate-rate);
                raw=flame.next(rate);
            }else{
                if(phase>=n){
                    if(once && decay>=1.f)return false;
                    phase-=n;
                }
                const auto i=static_cast<std::size_t>(phase);
                raw=std::lerp(data[i],data[i+1],float(phase-double(i)))*ring;
                if(fan.pattern){
                    // One phase drives low rotor, blade passage and every
                    // irregular order. Never re-start at sonic crossing.
                    const double x=phase*(InletPattern::length/double(sample_rate));
                    const auto j=std::size_t(x);
                    const float f=float(x-double(j));
                    const auto& p=*fan.pattern;
                    blade+=smooth*(fan.pass-blade);
                    shock+=smooth*(fan.buzz-shock);
                    // Incoming turbulence perturbs the shock strength,
                    // not shaft speed or the spacing of the orders.
                    inlet_seed=inlet_seed*1664525u+1013904223u;
                    const float u=float(inlet_seed>>8)*(1.f/8388608.f)-1.f;
                    gust+=.008f*(u-gust);
                    const float scatter=1.f+std::clamp(4.9f*gust,-.49f,.49f);
                    const float pulse=std::lerp(p.buzz[j],p.buzz[j+1],f);
                    // Inlet turbulence also scatters off the moving
                    // blades. Its bandwidth scales with passage speed.
                    const float broad=inflow.next(u)*(.24f*blade+.09f*shock);
                    raw+=.72f*blade*std::lerp(p.pass[j],p.pass[j+1],f)+
                         .79f*shock*scatter*pulse+broad*(1.f+.105f*shock*pulse);
                }
                if(decay<1.f){
                    ring*=decay;
                    if(ring*std::max(tl,tr)<.00017f)return false;
                }
                rate+=.00112*(next_rate-rate);
                phase+=rate;
            }
            if(!once && clip==Fracture)raw=panel.filter(raw);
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
    double n1=0,n2=0,wet=0,flow=0,health=1,force=0,nozzle=0,rpm=0,blade=0,egt=0;
    double diameter=0.;
    bool detached=false;
    int stage=0;
};
struct ContactDrive {
    double watts=0.,normal=0.,speed=0.,mass=0.;
    Vec offset{};
    int part=-1;
};
ContactDrive interval(const SurfaceWork& current,const SurfaceWork& prior,double seconds,double mass){
    if(seconds<=0.)return {};
    const double work=std::max(0.,current.sliding_j-prior.sliding_j);
    const double normal=std::max(0.,current.normal_j-prior.normal_j);
    const double speed=work>1.e-6?std::max(0.,(current.speed_work-prior.speed_work)/work):0.;
    return {work/seconds,normal/seconds,speed,mass,current.point,current.part};
}
// The counter delta contains the work since the previous sample, including
// contacts that have already ended. Keep that interval separate from the
// decimated engine history. Its two endpoints follow the same material
// point so a change from wing to belly cannot become a fictitious velocity.
struct Slide {
    Vec end,velocity,drift; // world position, air-relative velocity, wind
    double at,duration,watts;
    Medium air;
    Abrasion bands;
    PanelMode panel;
    double received=0.,moment=0.;

    struct Interval { double length=0.,centre=0.; };
    // Intersect the emission interval with the receiver's past sound cone.
    // u counts backwards from the newest endpoint. The interval inside the
    // cone is convex, including a supersonic sweep through both boundaries.
    Interval reached(Vec relative,double age) const {
        const auto inside=[&](double u){
            const double path=air.c*(age+u);
            return (relative-velocity*u).squared()<=path*path;
        };
        const bool recent=inside(0.),old=inside(duration);
        if(recent && old)return {duration,.5*duration};
        if(!old && !recent && velocity.squared()<=air.c*air.c)return {};
        const auto paths=propagate(relative,velocity,{},air.c,age,age+duration);
        double start=0.;
        for(int i=0;i<=paths.count;++i){
            const double stop=i==paths.count?duration:std::clamp(paths.wave[i].age-age,0.,duration);
            const double mid=.5*(start+stop);
            if(stop>start && inside(mid))return {stop-start,mid};
            start=stop;
        }
        return {};
    }
};
struct Source {
    double time=0,gear=0,brake=0,canopy=0,flap=0;
    int struts=3;
    std::array<double,max_legs> legs{},wheel{},rolling{},compression{},normal{},leg_speed{};
    std::array<double,2> root_moment{},bending{},hydraulic_w{},actuator_flow{},supply{},brakes{};
    std::array<double,2> pump_w{},leak_w{},bleed_w{},bleed_speed{};
    double generator_w=0.;
    Vec pos,vel,aft,right,up,seat,leak_site,opening_site;
    // Keep opposite wings independent, with at most two continuous fire
    // voices per propagation branch. Moments are in body coordinates.
    struct Vent {Vec moment; double fire=0.,rate=0.;};
    std::array<Vent,2> vents{};
    Medium medium{};
    double qbar=0.,tas=0.,alpha=0.,load=1.,mass=0.,volts=0.,agl=0.;
    double opening=0.,cabin_opening=0.,cabin_pa=0.,fire=0.,mist=0.,escape_flow=0.;
    double shear=0.,rain=0.,water_speed=0.,wet_work=0.,power_draw=0.,wheel_brake=0.;
    double wetness=0.,ice=0.,drop_flux=-1.,wipe=0.,wipe_phase=0.;
    std::array<double,4> rain_flux{},film{};
    bool pane_flux=false;
    int wipers=-1;
    double burn_w=0.,mist_kg=0.,spray_w=0.;
    SurfaceWork surface{};
    bool retired=false,vent=true,has_wheels=false,has_fluid=false;
    bool electrical=false;
    int alarm=0;
    double age=0.;
    int count=0;
    std::array<Motor,max_engines> engine;
    std::array<bool,max_engines> lost{};
    Vec point(Vec local)const{return pos+right*local.x+up*local.y+aft*local.z;}
};
struct Emitter {
    int id=-1;
    std::string model;
    const Airframe* spec=nullptr;
    std::deque<Source> history;
    bool front=false,primed=false;
};
struct Event {
    int clip;
    Vec pos;
    double at,gain,rate,loss=0.,cutoff=18000.;
    Vec drift{};
    Spectrum modes{};
};
Geo geo(const Json& p){return {p.at(0),p.at(1),p.at(2)};}
Vec vector(const Json& v){return {v.at(0),v.at(1),v.at(2)};}
SurfaceWork surface_work(const Json& data){
    SurfaceWork value;
    value.sliding_j=data.value("slideJ",0.);
    value.normal_j=data.value("normalJ",0.);
    value.speed_work=data.value("speedWork",0.);
    value.part=data.value("part",-1);
    if(data.contains("point"))value.point=vector(data.at("point"));
    return value;
}
template<std::size_t N> bool readings(const Json& owner,const char* key,std::array<double,N>& values,std::size_t count=N){
    const auto entry=owner.find(key);
    if(entry==owner.end() || !entry->is_array() || count>N || entry->size()<count)return false;
    for(std::size_t i=0;i<count;++i)if(entry->at(i).is_number())values[i]=entry->at(i).get<double>();
    return true;
}

Source decode(const Json& pose,double now,Geo origin,const Json* state,const Medium& medium) {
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
    src.medium=medium;
    src.retired=pose.value("end",0)==6;
    src.cabin_pa=std::max(0.,pose.value("cabinPa",0.));
    src.gear=pose.value("gear",0.);
    src.legs.fill(src.gear);
    if(pose.contains("legs") && pose.at("legs").is_array()){
        src.struts=std::clamp(int(pose.at("legs").size()),3,max_legs);
        readings(pose,"legs",src.legs,src.struts);
    }
    src.canopy=pose.value("canopy",0.);
    if(pose.contains("flapJets")){
        int side=0;
        for(const auto& duct:pose.at("flapJets")){
            if(side>=2)break;
            const double v=std::max(0.,duct.value("speedMS",0.));
            src.bleed_speed[side]=v;
            src.bleed_w[side++]=.5*std::max(0.,duct.value("kgS",0.))*v*v;
        }
    }
    src.qbar=std::max(0.,pose.value("qbar",0.));
    readings(pose,"wheelRate",src.wheel,src.struts);
    readings(pose,"compression",src.compression,src.struts);
    src.has_wheels=readings(pose,"wheelMps",src.rolling,src.struts);
    if(pose.contains("flex") && pose.at("flex").size()>=2)
        for(int i=0;i<2;++i)if(pose.at("flex")[i].size()>0)src.bending[i]=pose.at("flex")[i].at(0);
    if(pose.contains("damage"))for(const auto& p:pose.at("damage")){
        const int part=p.value("id",-1);
        const double hole=std::max(0.,p.value("openedM2",0.));
        if(part==Nose || part==Keel)src.cabin_opening+=hole;
        if(p.value("detached",false)){
            for(int i=0;i<max_engines;++i)if(part==engine_part(i))src.lost[i]=true;
            continue;
        }
        src.opening+=hole;
        const Vec site=p.contains("breach")?vector(p.at("breach")):Vec{};
        src.opening_site+=site*hole;
        const double heat=saturate(p.value("heat",0.));
        const double watts=std::max(0.,p.value("burnW",0.));
        const double burned=std::max(0.,p.value("burnKgS",0.));
        const double fog=std::max(0.,p.value("mistKg",0.));
        src.burn_w+=watts;
        src.mist_kg+=fog;
        // Recorded zero heat release is distinct from a missing channel
        // in an older tape. The mist itself never implies combustion.
        const double fire=p.contains("burnW")?watts/5.e6:p.contains("burnKgS")?burned/.15:
            std::max(0.,p.value("fire",0.))*(.48+.52*heat);
        const double mist=p.contains("mistKg")?fog/.48:std::max(0.,p.value("mist",0.));
        src.fire+=fire;
        const Vec outlet=p.contains("vent")?vector(p.at("vent")):site;
        auto& vent=src.vents[outlet.x>0.];
        vent.moment+=outlet*fire;
        vent.fire+=fire;
        vent.rate+=burned;
        src.mist+=mist;
        src.leak_site+=site*mist;
    }
    src.escape_flow+=std::max(0.,pose.value("externalLeakKgS",0.));
    if(src.opening>0.)src.opening_site=src.opening_site/src.opening;
    if(src.mist>0.)src.leak_site=src.leak_site/src.mist;
    if(state){
        src.tas=std::max(0.,state->value("tas",0.));
        src.qbar=std::max(0.,state->value("qbar",src.qbar>0.?src.qbar:.5*medium.density*src.tas*src.tas));
        src.alpha=state->value("alpha",0.);
        src.load=state->value("nz",1.);
        src.mass=std::max(0.,state->value("mass",0.));
        src.agl=state->value("agl",0.);
        src.volts=state->value("volts",0.);
        src.vent=state->value("vent",true);
        src.wheel_brake=saturate(state->value("brake",0.));
        readings(*state,"gearLoad",src.normal,src.struts);
        readings(*state,"pedal",src.brakes);
        readings(*state,"sectionLoads",src.root_moment);
        readings(*state,"pressure",src.supply);
        if(state->contains("hydraulics")){
            const auto& h=state->at("hydraulics");
            src.has_fluid=readings(h,"actuatorW",src.hydraulic_w);
            readings(h,"actuatorLps",src.actuator_flow);
            readings(h,"pumpW",src.pump_w);
            readings(h,"leakW",src.leak_w);
        }
        if(state->contains("electrical")){
            const auto& bus=state->at("electrical");
            src.electrical=bus.contains("loadW");
            src.power_draw=bus.value("loadW",0.);
            src.generator_w=bus.value("generatorW",0.);
        }
        if(!state->value("powered",true) || (state->contains("volts") && src.volts<10.))src.alarm=0;
        if(state->contains("tanks"))for(const auto& tank:state->at("tanks")){
            const double flux=std::max(0.,tank.value("wallKgS",0.));
            const double area=std::max(0.,tank.value("wallM2",0.));
            src.escape_flow+=flux;
            if(area>0.){
                const double jet=flux/(790.*area);
                src.spray_w+=.5*flux*jet*jet;
            }
        }
        if(state->contains("atmosphere")){
            const auto& layer=state->at("atmosphere");
            src.rain=std::max(0.,layer.value("rain",0.));
            src.shear=layer.value("wingWindDelta",0.);
        }
        if(state->contains("windscreen")){
            const auto& glass=state->at("windscreen");
            src.wipers=glass.value("wipers",-1);
            src.wipe=saturate(pose.value("wipe",0.));
            src.wipe_phase=saturate(glass.value("phase",0.));
            src.drop_flux=glass.value("caughtKgM2S",-1.);
            if(src.drop_flux>0. && (!state->contains("atmosphere") || !state->at("atmosphere").contains("rain")))
                src.rain=src.drop_flux*3600.*5.8/(.64*5.8+.768*src.tas);
            src.wetness=saturate(glass.value("water",0.)/.012);
            src.ice=saturate(glass.value("ice",0.)/.038);
            src.pane_flux=readings(glass,"rainKgM2S",src.rain_flux);
            src.film[0]=src.wetness;
            if(glass.contains("panes")){
                int k=1;
                for(const auto& pane:glass.at("panes")){
                    if(k>=4)break;
                    if(pane.is_array() && !pane.empty())src.film[k]=saturate(pane[0].get<double>()/.012);
                    ++k;
                }
            }
        }
        src.wet_work=state->value("waterWorkJ",0.);
        if(state->value("water",false))src.water_speed=src.vel.length();
    }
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
        m.nozzle=saturate(e.at(1));
        m.rpm=e.size()>8?std::abs(double(e.at(8))):0.;
        m.blade=e.size()>9?double(e.at(9)):0.;
        m.egt=e.size()>11?double(e.at(11)):0.;
        m.diameter=e.size()>12 && e.at(12).is_number()?double(e.at(12)):0.;
        m.detached=src.lost[src.count-1] || (e.size()>13 && e.at(13).is_boolean() && e.at(13).get<bool>());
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
    struct Command {
        int slot,clip;
        double gain,rate,pan,cutoff,loss=0.;
        unsigned offset=0;
        Spectrum modes{};
        HeatFlow heat{};
        FanDrive fan{};
        NoiseDrive noise{};
        bool headset=false;
        WaveTail path{};
    };
    struct Room {
        std::array<int,3> samples{167,317,479};
        float reflection=0.f;
        Vec right{};
        double seal=0.;
        bool cut=false;
    };
    struct Packet {
        std::array<Command,192> items{};
        unsigned size=0,epoch=0,samples=0;
        Room room;
    };
    static constexpr unsigned buffer_count=16;
    std::array<Packet,buffer_count> updates{};
    std::atomic<unsigned> head{0},tail{0},generation{0};
    std::atomic<int> voices{0};
    std::atomic<unsigned> voice_replacements{0};
    static constexpr unsigned voice_limit=224;
    std::atomic<float> peak{0.f};
    unsigned audio_generation=0;
    Room space;
    Packet staging;
    std::array<Clip,Count> bank;
    std::vector<Stream> streams;
    std::vector<Event> pending;
    // A travelling channel has a much longer horizon than aircraft
    // history. It must never evict near-field contact or cockpit events.
    struct Lightning {
        struct Span {
            Vec a,b;
            double share;
            Vec closest(Vec p)const{
                const Vec edge=b-a;
                const double n=edge.squared();
                return a+edge*(n>0.?saturate((p-a).dot(edge)/n):0.)-p;
            }
        };
        double at,strength,advance=0.;
        Vec drift{};
        std::vector<Span> spans;
        bool heard=false;
    };
    std::deque<Lightning> storms;
    std::map<unsigned,double> flash_times;
    // The ground under a wreck answers once to pieces that land together.
    double soil_at=-1.,soil_gain=0.;
    std::map<int,Emitter> emitters;
    struct FuelDrive {
        double fire=0.,mist=0.,burn_kg_s=0.,mist_kg=0.,escape_flow=0.,spray_w=0.,qbar=0.;
    };
    // Local rubbing and spray fade out before the track horizon.
    static constexpr double near_range=520.;
    static constexpr int airframe_rubbing=24000;
    std::map<int,std::deque<Slide>> slides;
    struct TrackPoint {
        Vec pos; double time; double burn; FuelDrive spray{};
        double thrust=-1.,radius=.064;
        Vec jet{};
    };
    struct Pass {
        std::deque<TrackPoint> history;
        bool round=false,passed=false;
        int channel=0;
    };
    struct ContactPose {
        SurfaceWork meter{};
        Vec centre;
        Frame attitude{0.,0.,0.};
        double time=-1.;
        int channel=0;
    };
    std::map<int,ContactPose> patches;
    int pass_channel=0;
    std::map<int,Pass> flybys;
    struct CloudPoint { Vec pos;double time,watts,radius=0.,hot_kg=0.; };
    struct CloudTrack { std::deque<CloudPoint> history;int channel=0; };
    std::map<std::uint64_t,CloudTrack> plumes;
    Metrics status;
    Observer listener;
    Geo anchor{};
    Vec eye,prior_eye,wind{};
    Medium air{};
    double before=-1.,seal=0.;
    double now=-1,c=340.,volume=0.;
    int own=-1,event_tick=-1,event_sequence=-1;
    unsigned excitation=0;
    bool was_inside=false;
    float envelope=0,hpf[2]{},memory[2]{};
    std::array<Stereo,8192> delay{};
    int write=0;
    explicit Impl(const std::string& root) {
        for(int i=0;i<Tone;++i)bank[i].load(root+"/audio/"+names[i]+".wav");
        for(int i=Tone;i<Rocket;++i)bank[i].synth(i);
        bank[Rocket].load(root+"/audio/rocket.wav");
        bank[Cannon].load(root+"/audio/cannon.wav");
        bank[HeavyCannon].load(root+"/audio/cannon-heavy.wav");
        streams.reserve(voice_limit);
        pending.reserve(384);
    }
    void reset(){
        emitters.clear();pending.clear();flybys.clear();slides.clear();patches.clear();plumes.clear();
        storms.clear();flash_times.clear();
        status={};before=now=-1;event_tick=event_sequence=-1;own=-1;
        pass_channel=0;soil_at=-1.;soil_gain=0.;
        staging.size=0;
        generation.fetch_add(1,std::memory_order_release);
    }
    void play(int clip,double gain,double rate=1.,double pan=0.,double cutoff=18000.,double loss=0.,
              unsigned offset=0,const Spectrum& modes={},WaveTail path={}) {
        if(!(gain>=.001) || !std::isfinite(gain+rate+pan+cutoff+loss))return;
        Command hit{-1,clip,gain,rate,pan,cutoff,loss,offset,modes};
        hit.path=path;
        if(staging.size<staging.items.size()){
            staging.items[staging.size++]=hit;
            return;
        }
        auto weakest=std::min_element(staging.items.begin(),staging.items.end(),
            [](const auto& a,const auto& b){return a.gain<b.gain;});
        if(weakest->gain<gain)*weakest=hit;
        ++status.dropped;
    }
    Command* sustain(int slot,int clip,double gain,double rate,double pan,double cutoff,unsigned offset=0,
                     PanelMode panel={},HeatFlow heat={},FanDrive fan={},NoiseDrive noise={}){
        if(gain>=.00034 && std::isfinite(gain+rate+pan+cutoff) && staging.size<staging.items.size()-32){
            auto& entry=staging.items[staging.size++];
            entry={slot,clip,gain,rate,pan,cutoff,0.,offset,{},heat,fan,noise};
            if(panel.weight>0.)entry.modes.add(panel.hz,panel.loss_per_s,panel.weight);
            return &entry;
        }
        return nullptr;
    }
    void indication(int slot,int clip,double gain,double rate,double pan,double cutoff,bool headset){
        if(auto* cmd=sustain(slot,clip,gain,rate,pan,cutoff))cmd->headset=headset;
    }
    void publish() {
        const auto current=head.load(std::memory_order_relaxed);
        const auto next=(current+1)%buffer_count;
        if(next==tail.load(std::memory_order_acquire)){++status.dropped;return;}
        auto& entry=updates[current];
        entry.room=staging.room;
        entry.epoch=generation.load(std::memory_order_relaxed);
        entry.size=staging.size;
        entry.samples=before>=0. && now>=before
            ?unsigned(std::llround((now-before)*sample_rate)):0;
        std::copy_n(staging.items.begin(),entry.size,entry.items.begin());
        head.store(next,std::memory_order_release);
    }
    Stream* allocate(double gain){
        if(streams.size()<voice_limit)return &streams.emplace_back();
        // Never interrupt continuing motors or rolling sources because
        // many pieces happen to land at once. Mask the quietest tail.
        Stream* voice=nullptr;
        float lowest=float(gain);
        for(auto& v:streams){
            const auto weight=v.ring*std::max(v.tl+v.tr,v.l+v.r);
            if(v.once && weight<lowest){lowest=weight;voice=&v;}
        }
        voice_replacements.fetch_add(1,std::memory_order_relaxed);
        if(voice)*voice=Stream{};
        return voice;
    }
    void trigger_voice(const Command& cmd,unsigned lead){
        Stream* voice=allocate(cmd.gain);
        if(!voice)return;
        auto& s=*voice;
        s.clip=cmd.clip;s.once=true;s.delay_samples=lead+cmd.offset;
        s.path=cmd.path;
        s.partials=cmd.modes.count;
        if(cmd.modes.field.width>0.)
            s.burst.begin(cmd.modes.field,++excitation*0x9e3779b9u,cmd.gain);
        for(unsigned i=0;i<s.partials;++i)s.modes[i].excite(cmd.modes.modes[i],cmd.gain);
        if(cmd.loss>0.)s.decay=float(std::exp(-std::clamp(cmd.loss,.4,3500.)/sample_rate));
        if(cmd.loss>0. && (cmd.clip==Fracture || cmd.clip==Turbulence || cmd.clip==Drops)){
            const auto phase=++excitation*0x9e3779b9u;
            s.phase=(bank[cmd.clip].wave.size()-1)*(double(phase)/4294967296.);
        }
        s.set(cmd.gain,cmd.rate,cmd.pan,cmd.cutoff);
        s.rate=s.next_rate;s.filter=s.tf;
        s.position=s.pan;
    }
    void set_voice(const Command& cmd) {
        if(cmd.gain<.00034)return;
        const int clip=cmd.clip,key=cmd.slot*Count+clip;
        const auto tune=[&](Stream& s){
            s.set(cmd.gain,cmd.rate,cmd.pan,cmd.cutoff);
            s.headset=cmd.headset;
            if(clip==Rotor){
                s.fan=cmd.fan;
                if(s.fan.pattern){
                    const auto f=std::clamp(s.fan.pass_hz,110.f,11200.f);
                    s.inflow.open(.075*f,.74*f);
                }
            }
            if(clip==Fracture)s.panel.tune(cmd.modes.modes[0]);
            if(clip==Rain || clip==JetMix)s.flow.tune(cmd.noise);
            if(clip==Expansion){
                s.heat.target=cmd.heat.target;s.heat.response=cmd.heat.response;
            }
        };
        for(auto& s:streams) if(!s.once && s.key==key) {
            tune(s);return;
        }
        auto* voice=allocate(cmd.gain);
        if(!voice)return;
        auto& s=*voice;
        s.key=key;s.clip=clip;s.delay_samples=cmd.offset;s.heat=cmd.heat;
        tune(s);
        s.rate=s.next_rate;s.filter=s.tf;s.position=s.pan;
        // Preserve the phase of the existing sample bank as voices are added.
        std::uint32_t x=std::uint32_t(cmd.slot*(ModeWave+1)+clip)*0x9e3779b9u;
        x=(x^(x>>16))*0x85ebca6bu;
        s.phase=(bank[clip].wave.size()-1)*(double(x)/4294967296.);
        s.flame.noise=x|1u;
        s.flow.seed=x|1u;
        s.inlet_seed=x|1u;
    }
    unsigned onset(double time)const{
        // Place sub-tick arrivals inside the submitted interval. Do not
        // quantise to rounded event milliseconds or to a monitor refresh.
        if(before<0. || now<=before || now-before>.125)return 0;
        return unsigned(std::llround(std::clamp(time-before,0.,now-before)*sample_rate));
    }
    void queue(int clip,Vec at,double time,double gain,double rate,double loss=0.,
               double cutoff=18000.,bool structure=false,const Spectrum& modes={}){
        if(!(gain>.0009) || !std::isfinite(gain+rate+loss+time+cutoff))return;
        if(structure && listener.inside){
            // Connected structure reaches the listener through the body.
            // It remains audible with little exterior air or a sealed hood.
            const double side=std::tanh((at-eye).dot(listener.right)*.34);
            play(clip,.83*gain,rate,side,std::min(cutoff,6300.-1460.*seal),loss,onset(time),modes);
            return;
        }
        gain*=air.radiation();
        if(gain<=.0009)return;
        Event wave{clip,at,time,gain,rate,loss,cutoff,wind*std::max(0.,before-time),modes};
        if(pending.size()<384){pending.push_back(wave);return;}
        auto weakest=std::min_element(pending.begin(),pending.end(),[](const auto& a,const auto& b){
            return a.gain<b.gain;
        });
        if(weakest->gain<gain)*weakest=wave;
        ++status.dropped;
    }
    void receive_waves(){
        std::erase_if(pending,[&](Event& e){
            const double age=now-e.at;
            if(age>retention)return true;
            if(age<0.)return false;
            const double old_gap=(e.pos+e.drift-prior_eye).length()-c*(before-e.at);
            e.drift+=wind*std::max(0.,now-std::max(e.at,before));
            const Vec rel=e.pos+e.drift-eye;
            const double d=rel.length();
            const double gap=d-c*age;
            if(gap>0.)return false;
            const double fraction=old_gap>0.?saturate(old_gap/std::max(1.e-8,old_gap-gap)):0.;
            const double arrival=std::max(e.at,std::lerp(before,now,fraction));
            const double cutoff=std::min(e.cutoff,air.cutoff(d));
            const WaveTail path{rel.normalized(),e.gain*spread(d*.68),cutoff};
            play(e.clip,path.level(seal),e.rate,path.balance(listener.right),path.filter(seal),
                 e.loss,onset(arrival),e.modes,path);
            return true;
        });
    }
    void enclosure(const Source& body,const Airframe* spec){
        // Short cabin reflections follow the estimated cabin dimensions.
        // Outside, mirror the source below the local terrain plane. Long
        // paths outside the available delay memory contribute no early echo.
        const double scale=spec?std::clamp(spec->length_m/15.,.72,2.7):1.;
        seal=listener.inside?(1.-saturate(body.canopy))*std::exp(-2.4*body.cabin_opening/scale):0.;
        const double a=std::max(0.,body.agl);
        const double b=std::max(0.,a+listener.offset.y);
        const double d=listener.offset.length();
        const double extra=std::sqrt(d*d+4.*a*b)-d;
        const double path=listener.inside?1.15*scale:extra;
        const double length=path*sample_rate/c;
        auto& room=staging.room;
        room.right=listener.right;
        room.seal=seal;
        room.reflection=listener.inside?float(.136*seal):
            float(length<8170. && length>1.?.21*air.radiation()*spread(d+extra)*std::exp(-extra/46.):0.);
        for(int i=0;i<3;++i){
            const double travel=listener.inside?length*(1.+.89*i):length+double(i)*(.08*length+19.);
            room.samples[i]=int(std::clamp(travel,1.,8191.));
        }
    }
    // Blow between parts that stay whole: a lock, a hook or a hood on its
    // sill. The moving part and the energy it brings set band and decay.
    static constexpr SectionMaterial hood_stock{1190.,3.1e9,72.e6,.04};
    static constexpr Vec hood_half{.36,.05,.72};
    static constexpr double hood_kg=46.;
    void knock(Vec at,double time,double gain,double work,const SectionMaterial& material,Vec half,
               double kg,double bay,bool local){
        if(!(work>0. && gain>0.))return;
        BreakResponse energy;
        auto modes=ringing(material,half,{.31*half.x,0.,.42*half.z},kg,0.,work,0.,0.,bay,false,energy);
        // The lock pushes against a support. The part decelerates into
        // the mount, while a hard metal stop also excites a short clack.
        const double hard=level_from_power(material.young,18.e9);
        const double load=level_from_power(kg,60.);
        auto& f=modes.field;
        f.body=.055+.092*load;
        f.edge=.15*hard;
        f.tail=.038*load;
        f.band_hz=std::clamp(.34*f.band_hz+23./(1.+load),38.,120.);
        f.body_s=.018+.039*load;
        f.tail_s=.055+.078*load;
        f.ring*=.75;
        queue(ModeWave,at,time,gain,1.,0.,14500.,local,modes);
    }

    void mechanical(const Source& prev,const Source& next,bool local,const Airframe* spec) {
        if(next.retired || !spec)return;
        for(int i=0;i<next.struts;++i){
            const double leg=next.legs[i];
            if((leg!=0. && leg!=1.) || prev.legs[i]==leg || std::abs(prev.legs[i]-leg)>.35)continue;
            const auto* geometry=gear_leg(spec->id,i);
            const Vec mount=geometry?geometry->pivot:Vec{i==0?0.:(i==1?-1.:1.)*spec->main_y_m,
                -spec->gear_height_m*.47,i==0?spec->nose_x_m:spec->main_x_m};
            const double stroke=std::max(std::abs(prev.leg_speed[i]),std::abs(next.leg_speed[i]));
            const double speed=stroke*spec->gear_height_m;
            const double mass=spec->dry_mass*(geometry && geometry->support.active()?geometry->support.mass_share:i==0?.004:.009);
            const double energy=.5*mass*speed*speed;
            // The leg stops against its lock. What radiates is the lightly
            // skinned bay around it. Bay size and mass follow the leg, a fit.
            const double h=spec->gear_height_m;
            const double bay=spec->plan.hull_support.width>0.?spec->plan.hull_support.width:.15;
            knock(next.point(mount),now,2.6*level_from_power(energy,1.8),energy,section_material(*spec,Keel),
                  {.25*h,.3*h,.4*h},.5*mass,bay,local);
        }
        const double dt=next.time-prev.time;
        if((next.canopy==0. || next.canopy==1.) && next.canopy!=prev.canopy){
            const double speed=std::abs(next.canopy-prev.canopy)/dt;
            // A plastic hood in a light frame lands on its seal.
            knock(next.point(next.seat),now,1.3*level_from_power(speed*speed,.19),.5*hood_kg*speed*speed,
                  hood_stock,hood_half,hood_kg,0.,local);
        }
        for(int i=0;i<std::min({next.count,prev.count,spec->engine_count});++i){
            const auto& x=prev.engine[i];const auto& y=next.engine[i];
            if(y.detached)continue;
            const auto location=next.point(spec->units[i].point);
            if(y.stage==1 && x.stage!=1)
                queue(Relay,location,now,.42*saturate(next.volts/24.),.8+.35*y.n2,0.,10600.,local);
            if((x.flow<=0. && y.flow>0. && y.stage>1) || (x.wet<=0. && y.wet>0.)){
                const double input=std::max(0.,y.flow-x.flow)/3600.+std::max(0.,y.wet-x.wet);
                queue(Ignite,location,now,.64*level_from_power(input,.026),.61+.54*y.n2,0.,14000.,local);
            }
        }
    }
    void annunciator(const Emitter& a,const Source& s,const Path& path,int key,bool inside){
        if(s.alarm==0 || path.distance>146.)return;
        // Independent reproduced electronic circuits (authoring values).
        // The local panel horn radiates from a point below the glareshield.
        // Headset signalling has no external radiation path.
        struct Circuit {Vec mount; double carrier,buzz,beat,formant;};
        const Circuit profile=a.model=="MiG-29A"?Circuit{{-.317,-.302,-.49},837.,379.,.327,1.514}:
            a.model=="B737-800"?Circuit{{.45,-.28,-.78},831.,292.,.41,1.52}:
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
        const double door=1.-(1.-saturate(s.canopy))*std::exp(-2.4*s.cabin_opening);
        const double bus=s.volts>0.?ease(10.,23.,s.volts):1.;
        const double scale=bus*(headset?.416:inside?.68*airloss*std::lerp(1.,.836,door):
                            airloss*(.021+.818*door)*(.54+.46*std::max(.0,path.direction.dot(s.up))));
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
            if(inside)sustain(key+1,Tone,bus*.115*level,tone*1.645,code==Notice::fire_left?-.45:.45,3600.);
        }
        indication(key,Tone,level*scale,f,pan,filter,headset);
        indication(key,Pulse,level*depth*scale,profile.buzz*.471,pan,filter,headset);
        indication(key+2,Tone,level*dual*scale,f*profile.formant,pan,filter,headset);
    }
    void source(const Emitter& a,const Source& s,const Path& path,bool second=false) {
        if(path.distance>6600. || s.retired)return;
        const bool inside=listener.inside && a.id==own;
        const double transmission=1.-seal*(inside?.29:.72);
        const double radiation=s.medium.radiation();
        const double amplitude=radiation*transmission*(second?.438:1.);
        const double cutoff=std::lerp(s.medium.cutoff(path.distance),inside?2760.:1170.,seal);
        const int key=100+(a.id*2+int(second))*(max_engines+1);
        if(!second && !(a.id==own && listener.cockpit_feedback && !listener.inside))
            annunciator(a,s,path,26000+a.id*4,inside);
        if(!inside){
            // The flow at the retarded source time is also audible from
            // fixed ground cameras, even when an engine has wound down.
            const double noise=level_from_power(s.qbar,20500.);
            const double drag=.18+.22*s.brake+.14*s.gear+.19*s.flap;
            const double pan=-path.direction.dot(listener.right)*.94;
            sustain(key+max_engines,Wind,amplitude*spread(path.distance)*noise*drag,
                    path.doppler*(.39+.92*noise),pan,cutoff*.86);
        }
        const double size=1./std::sqrt(std::max(s.count,1));
        for(int i=0;i<s.count;++i){
            const auto& e=s.engine[i];
            if(e.detached || (e.n1<.002 && !e.stage && e.n2<.002 && e.rpm<.5))continue;
            const EngineFit* fit=a.spec && i<a.spec->engine_count?&a.spec->units[i]:nullptr;
            const Vec mount=fit?fit->point:Vec{};
            const auto relative=s.right*mount.x+s.up*mount.y+s.aft*mount.z-path.direction*path.distance;
            const double range=relative.length();
            const double side=std::clamp(listener.right.dot(relative.normalized())*(inside?.67:.96),-.97,.97);
            const double aft=-relative.normalized().dot(s.aft);
            const double nozzle=.46+.82*ease(-.9,.95,aft);
            const double intake=.39+.78*ease(.83,-.94,aft);
            const double n=e.n1,core=e.n2;
            const double rpm=ease(.008,.48,core);
            const double burn=level_from_power(std::max(0.,e.flow),167.);
            const double load=ease(.32,.96,n);
            const double thrust=std::sqrt(std::clamp(e.force/65000.,0.,3.));
            const double amp=amplitude*size*spread(range)*(inside?1.-.23*seal:1.);
            const double temperature=std::max(0.,e.egt+273.15-s.medium.temperature_k);
            const double heat=level_from_power(temperature,460.);
            const double pitch=path.doppler;
            auto bed=[&](int clip,double gain,double rate,double lp=1.) {
                sustain(key+i,clip,amp*gain,rate*pitch,side,cutoff*lp);
            };
            if(fit && fit->type!=PropulsionType::jet){
                const double rev=e.rpm>0.?e.rpm/60.:fit->rpm*n/(60.*std::max(.05,fit->ratio));
                const double blades=std::max(1,fit->blades/(fit->paired?2:1));
                const double tip=std::numbers::pi*std::max(.1,fit->diameter)*rev/s.medium.c;
                const double loading=level_from_power(tip*tip,.21)*(.64+.36*level_from_power(std::abs(e.blade),12.));
                if(rev>.1){
                    bed(Rotor,(fit->paired?.37:.46)*loading,rev*blades);
                    if(fit->paired)
                        sustain(27000+key+i,Rotor,amp*.24*loading*tip,2.*rev*blades*pitch,side,cutoff);
                    bed(Pulse,.31*loading,rev);
                    bed(Ram,.26*loading*tip,.33+.78*tip);
                }
                bed(Radial,burn*(.28+.57*loading),.35+.98*std::max(n,.15));
                if(fit->type==PropulsionType::turboprop)bed(Turbine,.15*rpm,.45+.69*core);
            }else{
                const double diameter=e.diameter>0.?e.diameter:
                    (a.spec?.19*std::sqrt(a.spec->area_m2/std::max(1,s.count)):1.);
                const auto fan=jet_rotor(fit?fit->id:std::string_view{},s.medium.c,diameter);
                // The two ends of a single shaft have the same rotation
                // frequency even when the air temperature changes. Older
                // recordings lack jet RPM and carry only the core ratio.
                const bool shared=fit && single_spool_rpm(fit->id)>0.;
                const double fan_hz=shared?(e.rpm>0.?e.rpm/60.:fan.low_hz*core):fan.low_hz*n;
                const double core_hz=shared?fan_hz:fan.high_hz*core;
                const double timbre=std::clamp(std::sqrt(.91/fan.fan_m),.57,1.42);
                // Fitted spectral balances for the original noise beds.
                // The coefficients change radiation and bandwidth, never
                // the measured spool speeds, propagation time or thrust.
                struct Balance {double intake,core,plume,bass,bandwidth;};
                const auto id=fit?fit->id:std::string_view{};
                const auto voice=[&]()->Balance{
                    if(id=="RD-33")return {.84,.87,1.14,1.33,.93};
                    if(id=="AL31FN")return {.89,.77,1.21,1.45,.86};
                    if(id.starts_with("WP13"))return {.72,1.07,1.32,1.16,1.05};
                    if(id.starts_with("WP7"))return {.75,1.14,1.28,1.07,1.12};
                    if(id.starts_with("WP6") || id.starts_with("J85"))return {.75,1.23,1.16,.91,1.22};
                    if(id.starts_with("F100"))return {1.01,.80,1.06,1.27,.91};
                    if(id.starts_with("F404"))return {.91,.98,1.08,1.13,1.05};
                    if(id.starts_with("TFE1042"))return {1.11,.96,.95,1.02,1.12};
                    if(id.starts_with("Spey"))return {.94,.97,1.03,1.16,.93};
                    if(id.starts_with("D30"))return {.97,.93,1.05,1.29,.88};
                    if(fan.blades)return {1.04,.68,.90,1.04,.95};
                    return {1.,1.,1.,1.,1.};
                }();
                const double boost=e.wet*burn;
                const double main=burn*(.24+.52*thrust+.26*heat);
                const double exhaust=main*nozzle*voice.plume;
                const double mix_rate=timbre*voice.bandwidth;
                const double inlet=intake*voice.intake;
                bed(Cold,(.285-.163*load)*rpm*inlet,(.47+.79*n)*mix_rate);
                // Broadband inlet turbulence grows with mass flow while
                // compressor lines recede behind the mixing layer.
                const double starting=(e.stage==1 || e.stage==2)?.183-.126*ease(.22,.51,core):0.;
                bed(Ram,starting+rpm*(.072+.11*load)*inlet,
                    starting>0.?.81+.57*core:(.36+.61*n)*mix_rate,.91);
                // The canopy attenuates the narrow compressor orders.
                // Keep shaft order locked to N2, with the foreground
                // passing to the broad mixing plume at high thrust.
                const double shield=(inside?.39:1.)*voice.core/(1.+.82*main);
                bed(Turbine,(.064+.056*load)*rpm*inlet*shield*(fan.blades?.41:1.),(.32+.98*core)*timbre,1.12);
                // The Avon and M53 have no second rotating system to
                // mask the common shaft order. Preserve that component
                // against the independently sampled intake noise.
                const double one_shaft=shared?.024+.015*load:.012+.008*load;
                // A spinning compressor is also heard through its mounts
                // inside the aircraft. This path is strongest while coasting:
                // the combustion bed no longer masks its shaft orders.
                const double unmasked=1.-burn*burn;
                const double casing=inside?.082*core*core*unmasked*unmasked:0.;
                const double tone=amp*one_shaft*inlet*shield+size*.62*casing;
                sustain(key+i,Tone,rpm*tone*(fan.blades?.28:1.),13.*core_hz*pitch,side,cutoff*1.13);
                if(fan.blades){
                    const auto field=inlet_field(fan,s.medium,n,s.tas,e.force,aft,inside);
                    const FanDrive rotor{InletPattern::select(fan.blades,i),float(field.blade),
                                         float(field.shock),float(field.pass_hz*pitch)};
                    sustain(key+i,Rotor,amp*(.082+.13*load)*ease(.008,.48,n),fan_hz*pitch,side,cutoff,0,{},{},rotor);
                }else{
                    const double drive=shared?.102+.117*load:.034+.039*load;
                    bed(Rotor,drive*rpm*inlet/(1.+main),fan_hz);
                }
                bed(Dry,burn*(.16+.45*main)*voice.core,(.48+.52*core)*mix_rate);
                bed(Hot,exhaust*(.147+.625*load+.36*boost),
                    (.62+.4*n+.07*heat-.095*e.nozzle)*mix_rate);
                // Approximate the equivalent fully mixed stream by momentum
                // balance. Use the cycle's corrected flow where available.
                // Diameter and excess velocity move the turbulent spectrum,
                // leaving the blade passage and rotor orders untouched.
                if(exhaust>0. && e.force>0. && s.medium.density>0.){
                    const auto* design=rotor::design(id);
                    const double theta=s.medium.temperature_k/rotor::standard_k;
                    const double ratio=s.medium.pressure_pa/rotor::standard_pa;
                    const double mass=design?design->air*ratio/std::sqrt(theta)*
                        std::max(.03,cycle::breathing(design->lift,core/std::sqrt(theta))):
                        .25*std::numbers::pi*diameter*diameter*s.medium.density*rotor::design_axial*n;
                    const double dv=std::min(1600.,e.force/std::max(.1,mass+e.flow/3600.));
                    const double exit=std::max(.14,diameter*(.52+.32*e.nozzle));
                    const double st=std::clamp((.136-.043*aft)*dv/exit*pitch,34.,1550.);
                    const double power=.5*mass*dv*dv;
                    const double gain=amp*exhaust*voice.bass*level_from_power(power,5.e6)*
                        (.119+.066*boost)*(inside?.56:1.);
                    sustain(key+i,JetMix,gain,1.,side,cutoff,0,{},{},{},
                            {float(st),float(6.7*st),float(.24+.14*boost),0.f});
                }
                bed(Buffet,exhaust*(.094+.23*boost)*voice.bass,(.59+.29*core)*mix_rate,.85);
                bed(Air,exhaust*(.186+.28*boost),(.67+.34*thrust)*mix_rate);
                if(e.stage==1 || e.stage==2){
                    bed(Starter,.42-.36*ease(.21,.54,core),(.36+1.65*core)*timbre,1.53);
                }
            }
            const double rough=(1.-e.health)*rpm;
            bed(Rattle,.43*rough,.55+.48*n);
        }
        const auto offset=[&](Vec p){
            return s.right*p.x+s.up*p.y+s.aft*p.z-path.direction*path.distance;
        };
        const int channel=200000+key*3;
        for(int i=0;i<2;++i)if(s.bleed_w[i]>0.){
            const double span=a.spec?a.spec->span_m:10.;
            const Vec ray=offset({(i?1.:-1.)*.23*span,0.,.09*span});
            sustain(320000+2*key+i,Air,.36*amplitude*level_from_power(s.bleed_w[i],24000.)*
                    (inside?.52:spread(ray.length())),path.doppler*(.57+s.bleed_speed[i]/air.c),
                    .78*ray.normalized().dot(listener.right),cutoff);
        }
        if(s.opening>0. && s.qbar>0.){
            // Air crossing a torn edge. The equivalent opening diameter
            // sets an eddy scale, q A v bounds the available flow power.
            const auto rel=offset(s.opening_site);
            const double speed=std::sqrt(2.*s.qbar/std::max(.05,s.medium.density));
            const double diameter=std::sqrt(4.*s.opening/std::numbers::pi);
            const double turnover=std::clamp(.21*speed/diameter,18.,4400.);
            const double drive=level_from_power(s.qbar*s.opening*speed,190000.);
            const double gain=amplitude*drive*(inside?.32:.39)*spread(rel.length());
            const double pan=.93*rel.normalized().dot(listener.right);
            sustain(channel,Air,gain,path.doppler*std::sqrt(turnover/310.),pan,
                    std::min(cutoff,620.+turnover*4.));
            sustain(channel,Buffet,gain*.57,path.doppler*(.56+.34*drive),pan,1100.);
        }
        if(s.mist>0. || s.escape_flow>0.){
            const auto mist=offset(s.leak_site);
            fuel_sound(key+max_engines,{0.,s.mist,0.,s.mist_kg,s.escape_flow,s.spray_w,s.qbar},
                       amplitude*(inside?.85:spread(mist.length())),path.doppler,0.,
                       mist.normalized().dot(listener.right)*.94,cutoff);
        }
        for(int i=0;i<2;++i){
            const auto& vent=s.vents[i];
            if(vent.fire<=0.)continue;
            const auto rel=offset(vent.moment/vent.fire);
            // Split the compressed source power. Two fires on opposite
            // wings must not become a louder phantom fire at the CG.
            const double share=vent.fire/s.fire;
            const double gain=amplitude*(inside?.85:1.)*spread(rel.length())*
                              std::sqrt((vent.fire+.54)/(s.fire+.54));
            fuel_sound(channel+1+i,{vent.fire,0.,vent.rate,s.mist_kg*share,0.,0.,s.qbar},
                       gain,path.doppler,rel.normalized().dot(listener.right)*.94,0.,cutoff);
        }
    }
    void fuel_sound(int key,const FuelDrive& s,double gain,double pitch,double pan,double spray_pan,
                    double cutoff,double hot_diameter=0.){
        const double flame=level_from_power(s.fire,.54);
        const double sweep=level_from_power(s.qbar,5400.);
        const double spray=.42*level_from_power(s.escape_flow,.41)+.58*level_from_power(s.spray_w,75.)
            +.41*sweep*level_from_power(s.mist,.41);
        const double fuel_rate=level_from_power(s.burn_kg_s,.21);
        const double size=std::cbrt(1.+s.mist_kg);
        sustain(key,Air,gain*spray*.22,(.37+.93*sweep)*pitch,spray_pan,cutoff);
        if(flame>0.){
            const double diameter=std::hypot(hot_diameter,fire_diameter(s.fire*5.e6,air));
            const double growth=std::sqrt(1.+diameter);
            const double turnover=(1.04+.93*sweep+.12*fuel_rate)/growth;
            sustain(key,Crackle,gain*flame*(.37+.19*fuel_rate)*std::pow(growth,.43),
                    turnover*pitch,pan,std::min(cutoff,3650.+2780.*sweep));
            sustain(key,Turbulence,gain*flame*.28,(.41+.49*sweep)*pitch/size,pan,cutoff*.53);
        }
    }
    void arrival(Emitter& a) {
        const auto& items=a.history;
        if(items.empty())return;
        const auto& latest=items.front();
        const Vec displacement=eye-latest.pos;
        if(a.id==own && listener.inside) {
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
                    if(a.primed && !a.front && !listener.inside && (listener.velocity-start.vel).length()>35. &&
                       (trailing || std::abs(path.slope)<.55)) {
                        const double length=a.spec?a.spec->length_m:15.;
                        const double size=a.spec?std::sqrt(a.spec->area_m2)/5.:1.;
                        const double mach=velocity.length()/c;
                        const double amplitude=air.radiation()*std::sqrt(size)*
                            std::pow(260./std::max(28.,path.distance),.36)*level_from_power(mach-1.,.083);
                        const double duration=std::clamp(length/velocity.length()+.000044*path.distance,.009,.24);
                        const double side=-.747*path.direction.dot(listener.right);
                        play(Front,amplitude,.08/duration,side,air.cutoff(path.distance));
                        play(Turbulence,.43*amplitude,.46,side,1260.,1./(.062+duration));
                        ++status.booms;
                        a.front=true;
                    }
                }
                if(path.distance<status.closest_m) {
                    status.closest_m=path.distance;status.doppler=path.doppler;
                }
                const bool most_recent=(path.age-young)<(old-young)*.5;
                const auto& emitted=most_recent?start:finish;
                source(a,emitted,path,heard);
                if(!heard && a.id==own && !listener.inside && path.distance<155.){
                    const Source* prev=most_recent?&finish:(i+2<items.size()?&items[i+2]:nullptr);
                    Source body=emitted;
                    body.pos=eye-path.direction*path.distance;
                    airframe(body,prev,a.spec);
                }
                age=path.age;
                if(heard){a.front=front;a.primed=true;return;}
                heard=true;
            }
        }
        a.primed=true;a.front=front;
    }

    void rub(int channel,const ContactDrive& contact,const Airframe* model,Vec from,Vec to,
             double dt,double scale,bool connected=false) {
        if(!(contact.watts>0. && contact.speed>0. && contact.mass>0. && dt>0. && now>before))return;
        const auto material=model && contact.part>=0 && contact.part<part_count
            ?section_material(*model,contact.part):SectionMaterial{2780.,72.4e9,325.e6,.109};
        auto bands=abrasion(material,contact.watts,contact.normal,contact.speed,contact.mass);
        PanelMode panel;
        if(model && contact.part>=Keel && contact.part<=WingR)
            panel=sliding_panel(material,contact.part>=RootL?model->plan.wing_support:model->plan.hull_support,air);
        if(connected && listener.inside){
            // Solid-borne vibration bypasses the exterior air path.
            const auto side=(to-eye).normalized().dot(listener.right)*.38;
            sustain(channel,Fracture,.96*bands.grain,bands.rate,side,std::min(bands.cutoff,3470.),0,panel);
            sustain(channel,Turbulence,.96*bands.rumble,.85*bands.rate,side,910.);
            return;
        }
        if(!(air.impedance>0.) || (to-eye).squared()>near_range*near_range)return;
        bands.grain*=scale;
        bands.rumble*=scale;
        slides[channel].push_back({to,(to-from)/dt-wind,wind,now,dt,contact.watts,air,bands,panel});
    }

    void receive_rubbing(){
        if(!(now>before && before>=0.))return;
        for(auto& [channel,trail]:slides){
            double grain=0.,rumble=0.,weight=0.,balance=0.,rate=0.,filter=0.;
            unsigned offset=onset(now);
            double dominant=0.;
            PanelMode panel;
            std::erase_if(trail,[&](Slide& s){
                const double age=now-s.at;
                if(age>near_range/s.air.c+.35)return true;
                const Vec relative=s.end+s.drift*age-eye;
                const auto band=s.reached(relative,age);
                const double dt=band.length-s.received;
                if(dt<=1.e-10)return false;
                const double mid=std::clamp((band.centre*band.length-s.moment)/dt,0.,s.duration);
                // The difference of first moments gives the centroid of
                // the newly arrived part, even when both edges expand.
                const double old=s.received;
                s.received=band.length;
                s.moment=band.centre*band.length;
                const bool done=band.length>=s.duration-1.e-10;
                const Vec rel=relative-s.velocity*mid;
                const double range=rel.length();
                if(range>=near_range)return done;
                // Each measured joule drives at most one received interval.
                // Use duration weighting when multiple source steps arrive
                // together; a compressed pass is both shorter and louder.
                status.arrived_slide_j+=dt*s.watts;
                const double gain=(1.-.62*seal)*s.air.radiation()*spread(range)*ease(near_range,270.,range);
                const double power=gain*gain*dt/(now-before);
                const double high=power*s.bands.grain*s.bands.grain;
                const double low=power*s.bands.rumble*s.bands.rumble;
                const double total=high+low;
                const Vec ray=-rel.normalized();
                const double slope=1.-s.velocity.dot(ray)/s.air.c;
                const double pitch=std::clamp(std::abs(1.-(listener.velocity-s.drift).dot(ray)/s.air.c)/
                                              std::max(.01,std::abs(slope)),.34,2.42);
                if(high>dominant){
                    dominant=high;
                    panel={s.panel.hz*pitch,s.panel.loss_per_s*pitch,s.panel.weight};
                }
                grain+=high;rumble+=low;
                weight+=total;
                balance-=total*ray.dot(listener.right)*.94;
                rate+=total*s.bands.rate*pitch;
                const double cutoff=std::min(s.air.cutoff(range),s.bands.cutoff*pitch);
                filter+=total*std::lerp(cutoff,std::min(cutoff,1570.),seal);
                if(old>0.)offset=0;
                else{
                    const double first=slope<0.?0.:s.duration;
                    const double reach=age+first;
                    const Vec position=relative-s.velocity*first;
                    const double end_gap=position.length()-reach*s.air.c;
                    const double start_gap=(position+eye-prior_eye-s.drift*(now-before)).length()-
                                           (reach-(now-before))*s.air.c;
                    const double f=start_gap>0.?saturate(start_gap/std::max(1.e-8,start_gap-end_gap)):0.;
                    offset=std::min(offset,onset(std::lerp(before,now,f)));
                }
                return done;
            });
            if(weight<=0.)continue;
            const double pan=balance/weight, speed=rate/weight, cutoff=filter/weight;
            sustain(channel,Fracture,std::sqrt(grain),speed,pan,cutoff,offset,panel);
            sustain(channel,Turbulence,std::sqrt(rumble),.85*speed,pan,std::min(cutoff,910.),offset);
        }
        std::erase_if(slides,[](const auto& t){return t.second.empty();});
    }
    void rainfall(int slot,const RainSpectrum& drops,double speed,double area,double diameter,
                  double body,double bright,double detail,double gain,double pan,double cutoff){
        if(!(speed>0. && gain>.00034 && drops.number>0.))return;
        // Integral of the same exponential size distribution used for
        // visible splashes. A Poisson bin may contain more than one drop.
        const double hits=drops.number*std::exp(-drops.slope*diameter)*area*speed;
        const NoiseDrive drive{float(body),float(bright),float(detail),float(-std::expm1(-hits/sample_rate))};
        sustain(slot,Rain,gain,1.,pan,cutoff,0,{},{},{},drive);
    }
    void local_rain(double height,double agl){
        if(!(listener.rain_mm_h>0.))return;
        const double open=listener.inside?1.-seal:1.;
        if(open<=0.)return;
        const double density=1.225*std::pow(std::max(.1,1.-2.2558e-5*height),4.2559);
        const auto drops=rain_spectrum(listener.rain_mm_h,density);
        const Vec incident=wind-listener.velocity-Vec{0.,drops.fall,0.};
        const double speed=incident.length();
        const double flux=drops.water*speed;
        const double amount=level_from_power(flux,.008);
        const double rush=level_from_power(.5*flux*speed*speed,9.);
        const double bias=-incident.normalized().dot(listener.right);
        const double pitch=std::clamp(.0017/drops.median,.53,1.74);
        // The receiver passes through spray, but it is not a rigid roof.
        // Splash noise comes from the 22 m square sampled by precipitation.gd.
        const double h=listener.surface_m>=0.?listener.surface_m:std::max(0.,agl);
        const double floor=ease(30.,4.,h)/std::hypot(1.,h/8.);
        const double fall=std::max(0.,drops.fall-wind.y);
        status.rain_surface=.5*drops.water*fall*fall*fall*floor*floor;
        for(int side=0;side<2;++side){
            const double sign=side?1.:-1.;
            const double weight=open*std::sqrt(1.+sign*.61*bias);
            const double spray=weight*(.021*amount+.052*rush);
            rainfall(31+side,drops,speed,.26,.0017,560.*pitch,3900.*pitch,.47,
                     spray,sign*.74,12500.);
            rainfall(33+side,drops,fall,1.65,.002,430.*pitch,2550.*pitch,.51,
                     weight*.079*level_from_power(status.rain_surface,.16),sign*.67,10900.);
        }
    }
    void pane_rain(const Source& s,double gain,double cutoff){
        if(!(s.rain>0.))return;
        const auto drops=rain_spectrum(s.rain,s.medium.density);
        // Older captures measure only the fore pane. Its measured zero
        // takes precedence over a positive weather-column rate.
        const double legacy=s.drop_flux>=0.?s.drop_flux:drops.water*(.64*drops.fall+.768*s.tas);
        const Vec face[]={-s.aft,-s.right,s.right,s.up};
        constexpr double area[]={.86,.42,.42,.68};
        for(int i=0;i<(s.pane_flux?4:1);++i){
            const double flux=s.pane_flux?s.rain_flux[i]:legacy;
            if(flux<=0.)continue;
            const double normal=std::min(560.,flux/drops.water);
            const double power=.5*flux*normal*normal;
            const double film=s.film[i];
            const bool cabin=listener.inside;
            const double path=cabin?(i==0?.80+.2*seal:.18+.82*seal):.26;
            const double level=.84*gain*path*std::sqrt(area[i])*(1.-.24*film)*
                (.078*level_from_power(power,.068)+.115*level_from_power(power,38.));
            const Vec ray=cabin?face[i]:s.point(s.seat+face[i])-eye;
            const double pan=(i==0?.42:.78)*ray.normalized().dot(listener.right);
            const double contact=normal/std::max(.0003,drops.median);
            const double brightness=std::clamp(.49*contact,950.,6700.)*(1.-.42*film);
            const double body=(i==0?355.:i==3?268.:491.)*(1.-.14*film+.15*s.ice);
            rainfall(36+i,drops,normal,area[i],.0019,body,brightness,.37-.12*film,
                     level,pan,cutoff);
            status.rain_glass+=power;
        }
    }
    void airframe(const Source& s,const Source* prev,const Airframe* model){
        const bool cabin=listener.inside;
        const double d=(eye-s.pos).length();
        if(!cabin && d>155.)return;
        const double w=cabin?.96:spread(d)*.72*air.radiation();
        const double dt=prev?s.time-prev->time:0.;
        const bool moving=dt>1.e-6 && dt<.35;
        const double speed=std::sqrt(std::clamp(s.qbar/25600.,0.,2.41));
        const double filter=std::lerp(air.cutoff(d),3470.,seal);
        pane_rain(s,w,filter*1.72);
        if(cabin && moving && s.wipers>=0 && prev->wipers>=0){
            const double travel=std::abs(s.wipe-prev->wipe);
            const double pace=std::min(1.,travel/dt*.29);
            if(pace>.0001 && s.volts>12.){
                const double dry=1.-s.wetness;
                const double contact=pace*(.33+.67*dry);
                // The motor follows actual displacement, including the
                // final park stroke. Rubber squeak falls away when wet.
                sustain(24,Actuator,.013+.034*pace,.34+.142*pace,-.08,1210.);
                sustain(24,Fracture,.176*contact,.34+.28*pace,.15,2230.);
                sustain(24,Turbulence,.132*pace*(.54+.46*s.wetness),.43+.22*pace,-.15,2090.);
                const double chatter=std::sin(tau*18.*s.wipe);
                const double drag=dry*dry*std::sqrt(pace)*(1.16-.7*pace);
                sustain(25,Rotor,.092*drag,164.+85.*pace+24.*chatter,.32,972.);
                sustain(26,Pulse,.052*drag,317.+.063*s.tas+31.*chatter,-.47,1260.);
                sustain(25,Drops,.119*pace*s.wetness,.39+.13*pace,.24,1760.);
                if((prev->wipe_phase<.5 && s.wipe_phase>=.5) || prev->wipe_phase>s.wipe_phase)
                    play(Relay,.145,.61,prev->wipe_phase<.5?-.37:.23,1640.);
            }
        }
        if(s.retired)return;
        const double stall=model?model->critical_aoa_deg:19.;
        const double separation=ease(.53*stall,1.04*stall,std::abs(s.alpha));
        const double buffet=std::min(1.62,separation*ease(120.,1120.,s.qbar)+.49*s.brake+.23*s.gear+
                                   .48*level_from_power(std::abs(s.shear),2.6));
        const double speed_rate=.57+.48*speed;
        const double ions=ease(14.,27.,s.volts);
        const double blower=ions*(s.vent?.89:.12)*(s.electrical?level_from_power(s.power_draw,105.):1.);
        const double generator=ions*level_from_power(s.generator_w,780.);
        if(cabin && generator>0.){
            // Approximate the cooling/rectifier bus under electrical load.
            sustain(42,Fan,.064*generator,.43+.54*s.volts/28.,-.19,4300.);
            sustain(42,Tone,.024*generator,400.,-.19,1550.);
        }
        const double span=model?model->span_m:10.;
        const double cabin_noise=listener.inside?air.radiation():1.;
        for(int side=0;side<2;++side){
            const double sign=side?1.:-1.;
            const double detune=1.+sign*.019;
            auto bed=[&](int clip,double gain,double pitch,double pan,double lp){
                sustain(3+side,clip,w*gain,pitch*detune,sign*pan,lp);
            };
            bed(Fan,(cabin?.128:.013)*blower,.66+.337*s.volts/28.,.26,12900.);
            // External airframe noise was already radiated by source().
            // Keep the canopy boundary layer and seal hiss at the seat.
            if(cabin){
                bed(Wind,cabin_noise*speed*speed*(.311-.172*seal),speed_rate,.75,filter);
                bed(Air,cabin_noise*(.046+.13*(1.-seal))*speed,.56+.47*speed,.64,filter*1.55);
            }
            bed(Buffet,speed*(.053+.27*buffet),.66+.22*speed,.31,740.);
            bed(Ram,speed*(.091*s.gear+.12*s.brake+.047*s.flap),speed_rate*.82,.48,filter);
            const double flow=std::abs(s.shear)*speed;
            const double gradient=level_from_power(flow,3.1)*std::clamp(1.+.025*sign*s.shear,.57,1.42);
            bed(Turbulence,.17*gradient,.54+.28*speed,.69,1250.);
            // Gusts act over a wing scale. Their pressure fluctuations
            // are slower on a large span, with a second band at the edges
            // exposed by separation, flaps, airbrakes and landing gear.
            const double flow_speed=std::sqrt(2.*s.qbar/std::max(.06,s.medium.density));
            const double eddy=std::clamp(2.7*flow_speed/span,22.,210.);
            const double disturbed=level_from_power(s.qbar*flow_speed,1.8e6)*(.049*buffet+.051*gradient);
            sustain(45+side,JetMix,w*cabin_noise*disturbed,1.,sign*.63,filter*.76,
                    0,{},{},{},{float(eddy),float(eddy*9.8),.21f,0.f});

            // A static bent wing stores strain but does not repeatedly
            // emit the same work. Estimate power from moment times slope rate.
            double bending_w=0.;
            if(moving){
                const double displacement=(s.bending[side]-prev->bending[side])/dt;
                const double moment=.5*(s.root_moment[side]+prev->root_moment[side]);
                bending_w=std::abs(moment*displacement/std::max(1.,.5*span));
            }
            // Most bending work is reversibly stored, not radiated as
            // rattling. Couple sound to the material's dissipative share.
            const double damping=model?.008+.16*section_material(*model,RootL+side).ductility:.024;
            const double active=level_from_power(bending_w*damping,1220.);
            const double overload=level_from_power(std::max(0.,std::abs(s.load)-1.),3.);
            // At small bend angles only a tiny fraction of the panel
            // velocity excites tangential rubbing in the adjoining seams.
            const double slope=2.*s.bending[side]/std::max(1.,span);
            const double rubbing=slope*slope/(slope*slope+.00058);
            const double flex=active*rubbing*(.068+.22*overload);
            const double shape=std::clamp(std::sqrt(10./span),.46,1.68);
            bed(Rattle,flex+.054*speed*buffet,shape*(.67+.31*speed),.57,filter*.85);
            bed(Fracture,flex*.54,shape*(.16+.18*active),.52,940.);

            // The pressure circuit already meters measured servo and wheel
            // travel. Fall back to actual travel rates for legacy tapes.
            const double fallback=moving?(std::abs(s.legs[1+side]-prev->legs[1+side])+
                .48*std::abs(s.flap-prev->flap)+.18*std::abs(s.brake-prev->brake))/dt:0.;
            const double canopy=moving?std::abs(s.canopy-prev->canopy)/dt:0.;
            const double watts=std::max(0.,s.has_fluid?s.hydraulic_w[side]:fallback*15700.);
            status.actuator_w+=watts;
            const double loaded=level_from_power(watts,1640.);
            const double valve=level_from_power(std::max(0.,s.actuator_flow[side]),.14);
            const double door=level_from_power(canopy,.41);
            const Vec at=s.point({sign*span*.217,-.32,.41});
            const Vec relative=at-eye;
            const double gain=cabin?.82:air.radiation()/(1.+std::pow(relative.length()/6.3,1.63));
            const double pan=cabin?sign*.37:relative.normalized().dot(listener.right);
            const double pump=level_from_power(s.pump_w[side],2700.);
            const double leakage=level_from_power(s.leak_w[side],820.);
            sustain(43+side,Actuator,gain*.103*pump,.32+.45*s.supply[side]+.21*valve,pan,1930.);
            sustain(43+side,Air,gain*.185*leakage,.72+.63*s.supply[side],pan,filter);
            sustain(3+side,Actuator,gain*(.265*loaded+.083*door),detune*(.46+.38*s.supply[side]+.33*valve),
                    pan,cabin?3460.:air.cutoff(relative.length()));
            sustain(3+side,Rotor,gain*.14*loaded,61.+124.*valve+22.*s.supply[side],pan,1920.);
        }

        for(int i=0;i<s.struts;++i){
            const double load=std::max(0.,s.normal[i]);
            if(load<=0. || s.legs[i]<.65)continue;
            const double radius=model?gear_wheel_radius(*model,i):.32;
            const double rim=s.wheel[i]*radius;
            const double speed=std::abs(s.has_wheels?s.rolling[i]:std::hypot(s.vel.x,s.vel.z));
            const double slip=std::abs(speed-std::abs(rim));
            const int circuit=model?brake_channel(*model,i):i==1?0:i==2?1:-1;
            const double brake=circuit<0?0.:std::max(s.wheel_brake,s.brakes[circuit]);
            const double rolling_w=.014*load*speed;
            const double friction_w=load*(.24*slip+.046*speed*brake);
            status.wheel_w+=rolling_w+friction_w;
            const auto* leg=model?gear_leg(model->id,i):nullptr;
            const bool physical=leg && leg->support.active();
            const double side=physical?(leg->axle.x<0.?-1.:leg->axle.x>0.?1.:0.):i==0?0.:(i==1?-1.:1.);
            const Vec point=physical?leg->axle+Vec{0.,s.compression[i],.5*(leg->axles-1)*leg->axle_spacing}:
                leg?leg->pivot:Vec{side*span*.125,-.73,i==0?-2.4:.67};
            const Vec rel=s.point(point)-eye;
            const double pan=cabin?side*.32:rel.normalized().dot(listener.right);
            const double rolling=level_from_power(speed*speed+rim*rim,.14);
            const double gain=rolling*(cabin?.86:air.radiation()*spread(rel.length()));
            const double spin=std::abs(s.wheel[i])/tau;
            const double roll=level_from_power(rolling_w,13400.);
            const double rub=level_from_power(friction_w,41200.);
            const int channel=i<3?16+i:22+i-3;
            sustain(channel,Rolling,.236*roll*gain,.29+.83*level_from_power(spin,15.),pan,1350.);
            sustain(channel,Rattle,.172*rub*gain,.49+.92*level_from_power(slip,9.),pan,filter*.72);
            sustain(channel,Rotor,.124*roll*gain,2.*spin,pan,880.);
            sustain(channel,Tone,.064*rub*gain,145.+.38*air.c/radius+2.7*spin,pan,filter*.48);
        }
        if(s.water_speed>0.){
            const double energy=moving?std::max(0.,s.wet_work-prev->wet_work)/dt:0.;
            const double spray=level_from_power(energy,17000.);
            const double drive=level_from_power(s.water_speed,45.);
            sustain(19,Drops,w*.39*spray,.59+.63*drive,0.,filter);
            sustain(19,Turbulence,w*.48*spray,.41+.66*drive,0.,760.);
        }
        if(s.cabin_pa>0. && s.cabin_opening>0.){
            const double drop=std::abs(s.cabin_pa-air.pressure_pa);
            const double speed=std::min(air.c,std::sqrt(2.*drop/std::max(.1,air.density)));
            const double vent_w=.62*drop*speed*s.cabin_opening;
            sustain(20,Air,w*.37*level_from_power(vent_w,4700.),.42+1.42*speed/air.c,0.,filter*1.22);
        }
    }
    void feedback(const Emitter& a,const Source& s,const Json& state){
        if(!listener.inside && !listener.cockpit_feedback)return;
        if(!listener.inside)annunciator(a,s,Path{},26000+a.id*4,true);
        // Both ears and the optional monitor hear the same instrument.
        // Only the selected receiver can drive this indication.
        if(!state.value("powered",false) || s.alarm || !state.value("armed",false) ||
           state.value("mode",1)==int(Mode::navigation))return;
        const auto weapon=Weapon(state.value("weapon",0));
        if(receiver(weapon)==Receiver::none)return;
        const auto phase=Seeker(state.value("seeker",int(Seeker::safe)));
        if(phase==Seeker::safe || phase==Seeker::standby || phase==Seeker::preparing || phase==Seeker::lost)return;
        const bool radio=radio_store(weapon);
        const bool locked=state.value("locked",false) && phase==Seeker::tracking;
        const double level=saturate(state.value(radio?"quality":"signal",0.));
        const double gain=.0432*(.24+level)*(locked?1.:phase==Seeker::searching?.42:.74);
        if(level>.02)for(int ear=0;ear<2;++ear){
            const double side=ear?1.:-1.;
            const double f=radio?(locked?447.:174.+level*98.):(locked?281.:88.+level*64.);
            indication(3+ear,radio?Tone:Pulse,gain,f*(1.+side*.019),side*.09,2910.,true);
        }
    }
    double hz=120.;
    void pressure_wave(Vec pos,double at,double release){
        const double width=pulse_seconds(air,release);
        if(width<=0.)return;
        Spectrum expansion_source;
        expansion_source.field=expansion(air,release);
        const double gain=1.63*level_from_power(release,45000.)*
                          std::min(3.,std::pow(release/500000.,.18));
        // Only released gas energy enters this path, never crush work.
        queue(ModeWave,pos,at,gain,1.,0.,18500.,false,expansion_source);
        status.pulse_s=width;
        ++status.pressure_pulses;
    }

    void add_channel(const Json* flash,Vec pos,double at,double power){
        if(!(power>0. && air.impedance>0.))return;
        if(flash && flash->contains("id")){
            const unsigned id=flash->at("id");
            auto [it,added]=flash_times.try_emplace(id,at);
            if(!added && std::abs(it->second-at)<.002)return;
            it->second=at;
        }
        const double elapsed=std::max(0.,before-at);
        Lightning storm{at,power*air.radiation()*air.radiation(),elapsed*c,wind*elapsed,{}};
        if(flash){
            const auto& line=flash->at("channel");
            double total=0.;
            for(std::size_t i=1;i<line.size();++i){
                const Vec a=Vec::between(anchor,geo(line[i-1])),b=Vec::between(anchor,geo(line[i]));
                const double length=(b-a).length();
                if(length<=.001)continue;
                storm.spans.push_back({a,b,length});
                total+=length;
            }
            if(total<=0.)return;
            // Convection is a dimensionless local excitation, not a fixed
            // total for the whole flash. Integrate over radiating length.
            // The 1.6 km reference and saturation are listening fits.
            storm.strength*=std::min(6.,total/1600.);
            for(auto& seg:storm.spans)seg.share/=total;
        }else storm.spans.push_back({pos,pos,1.}); // legacy event without a polyline
        status.thunder_sources+=unsigned(storm.spans.size());
        if(storms.size()>=64){
            // Keep the strongest expected channels in a dense storm.
            const auto weight=[&](const Lightning& bolt){
                const auto& mid=bolt.spans[bolt.spans.size()/2];
                return bolt.strength/(1.e6+(mid.a+bolt.drift-eye).squared());
            };
            auto faint=std::min_element(storms.begin(),storms.end(),
                [&](const auto& a,const auto& b){return weight(a)<weight(b);});
            if(weight(storm)<=weight(*faint))return;
            *faint=std::move(storm);
        }else storms.push_back(std::move(storm));
    }
    void discharge(const Json& packet,Vec pos,double at,double excitation){
        const Json* match=nullptr;
        double nearest=std::numeric_limits<double>::infinity();
        if(packet.contains("lightning"))for(const auto& flash:packet.at("lightning")){
            if(!flash.contains("channel") || flash.at("channel").size()<2)continue;
            if(flash.contains("age") && std::abs(now-flash.value("age",0.)-at)>.002)continue;
            const auto& line=flash.at("channel");
            const double d=(Vec::between(anchor,geo(line[line.size()/2]))-pos).squared();
            if(d<nearest){nearest=d;match=&flash;}
        }
        add_channel(match,pos,at,match?match->value("excitation",excitation):excitation);
    }
    void thunder(const Json& packet,bool jumped){
        // Short-lived visual snapshots may survive a skipped event packet.
        // The flash id unifies both paths, including on repeated displays.
        std::erase_if(flash_times,[&](const auto& row){return now-row.second>1.;});
        if(packet.contains("lightning"))for(const auto& flash:packet.at("lightning")){
            if(!flash.contains("id") || !flash.contains("channel") || flash.at("channel").size()<2)continue;
            const double age=flash.value("age",-1.);
            if(age>=0.)add_channel(&flash,{},now-age,flash.value("excitation",0.));
        }
        std::erase_if(storms,[&](Lightning& bolt){
            if(now<bolt.at)return false;
            if(bolt.advance>18000. || now-bolt.at>75.)return true;
            const double dt=now-std::max(before,bolt.at);
            const Vec origin=eye-bolt.drift-wind*dt;
            const Vec previous=jumped?origin:prior_eye-bolt.drift;
            const double radius=bolt.advance+c*dt;
            // Only the earliest span supplies the full crack. In particular
            // two adjacent spans sharing the nearest vertex must not both
            // report a coherent shock. Later arrivals continue the roll.
            double closest2=std::numeric_limits<double>::infinity();
            if(!bolt.heard)for(const auto& s:bolt.spans)
                closest2=std::min(closest2,s.closest(origin).squared());
            std::erase_if(bolt.spans,[&](const Lightning::Span& segment){
                const Vec rel=segment.closest(origin);
                const double gap=rel.length()-radius;
                if(gap>0.)return false;
                const double last=segment.closest(previous).length()-bolt.advance;
                if(last<0. && (jumped || bolt.at<before-dt))return true;
                const double f=last>0.?saturate(last/std::max(1.e-8,last-gap)):0.;
                const Vec at=previous+(origin-previous)*f;
                const Vec from=segment.closest(at);
                const double d=from.length();
                const double far=std::max((segment.a-at).length(),(segment.b-at).length());
                const double sweep=std::max(0.,far-d)/c;
                const double focus=1./std::hypot(1.,sweep/.085);
                Spectrum roll;
                auto& field=roll.field;
                field=thunder_field(d,sweep,focus);
                if(!bolt.heard && rel.squared()<=closest2){
                    const double crack=1./std::hypot(1.,d/690.);
                    field.front+=1.18*crack;
                    field.edge+=.74*crack;
                    bolt.heard=true;
                }else field.front*=.22;
                const double energy=segment.share*bolt.strength;
                const double duration=sweep+.5*field.body_s+.24*field.tail_s;
                const double gain=4.2*std::sqrt(energy/duration)*spread(d*.54);
                const double cutoff=std::min(air.cutoff(d),12500./(1.+d/510.));
                const double time=std::lerp(std::max(before,bolt.at),now,f);
                const WaveTail path{from.normalized(),gain,cutoff,true};
                play(ModeWave,path.level(seal),1.,path.balance(listener.right),path.filter(seal),
                     0.,onset(time),roll,path);
                ++status.thunder_arrivals;
                return true;
            });
            bolt.drift+=wind*dt;
            bolt.advance=radius;
            return bolt.spans.empty();
        });
    }

    // Two bending modes, the panel modes that stand alone and the band that
    // holds the rest of the panel energy, for one blow on one body.
    Spectrum ringing(const SectionMaterial& material,Vec half,Vec impact,double kg,double liquid,double work,
                     double area,double plastic,double bay,bool shedding,BreakResponse& energy){
        Spectrum modes;
        const auto response=bending_mode(material,half,kg,work,area,plastic,liquid);
        if(response.hz<=0.)return modes;
        energy=crushing(material,half,kg,liquid,work,area,plastic,air,response,shedding);
        // Keep the structural fundamental even when it is sub-audible.
        // Excite the first two radiating bending modes instead of forcing
        // every large section to one arbitrary low frequency.
        modes.field=energy.field;
        double audible=0.;
        for(int n=0;n<20;++n){
            const double root=n==0?1.875104:n==1?4.694091:(n+.5)*std::numbers::pi;
            const double ratio=(root/1.875104)*(root/1.875104);
            const double hz=response.hz*ratio;
            if(hz<24.)continue;
            if(hz>7300.)break;
            const double loss=std::max(4.,response.loss_per_s*ratio);
            const double weight=(audible>0.?.33:.57)/std::sqrt(1.+.15*n);
            modes.add(hz,loss+energy.loss,.17*weight*energy.coherence);
            if(audible>0.)break;
            audible=hz;
        }
        const auto panel=plate_modes(material,half,impact,kg,area,plastic,air,liquid,bay,modes.field.width);
        // The section is attached along seams. More bays dissipate more
        // elastic energy in their joints instead of radiating one hard ping.
        const double joints=bay>0.?level_from_power(4.*half.squared(),12.*bay*bay):0.;
        const double transfer=(.65-.23*joints)*energy.coherence;
        for(const auto& m:panel.modes)
            modes.add(m.hz,m.loss_per_s+energy.loss,transfer*m.weight);
        // A decaying sine of unit amplitude carries half the power of the
        // unit noise band.
        modes.field.ring=transfer*panel.diffuse*std::numbers::sqrt2/2.;
        modes.field.ring_s=1./std::max(1.,panel.diffuse_loss+energy.loss);
        modes.field.ring_low=panel.low_hz;modes.field.ring_high=panel.high_hz;
        status.mode_hz=audible;
        const auto& first=panel.modes.front();
        status.plate_hz=first.hz>0.?first.hz:std::sqrt(panel.low_hz*panel.high_hz);
        status.plate_loss=(first.hz>0.?first.loss_per_s:panel.diffuse_loss)+energy.loss;
        return modes;
    }

    void resonance(const Json& e,const Airframe* spec,int part,Vec pos,double at,double work,bool local){
        if(!(work>0.))return;
        SectionMaterial material=spec?section_material(*spec,std::clamp(part,0,part_count-1)):
            SectionMaterial{2780.,72.4e9,325.e6,.109};
        // Old recordings do not have a resonator. Use airframe scale
        // only as a disclosed fallback, never synthesize an impact at
        // zero measured work.
        const double size=spec?spec->length_m:15.;
        Vec half{size*.043,size*.026,size*.085};
        Vec impact{};
        double kg=spec?.013*spec->dry_mass:70.;
        double plastic=0.,area=0.,liquid=0.;
        if(e.contains("resonator")){
            const auto& row=e.at("resonator");
            if(row.contains("half"))half=vector(row.at("half"));
            if(row.contains("impact"))impact=vector(row.at("impact"));
            kg=row.value("massKg",kg);
            liquid=std::max(0.,row.value("liquidKg",0.));
            area=std::max(0.,row.value("openingM2",0.));
            plastic=saturate(row.value("plastic",0.));
            material={row.value("density",material.density),row.value("youngPa",material.young),
                      row.value("yieldPa",material.yield),row.value("ductility",material.ductility)};
        }
        if(e.contains("received"))for(const auto& item:e.at("received"))
            area+=std::max(0.,item.value("openingM2",0.));
        // Forged legs are one piece. Skins are laid over frames; the pitch
        // of those frames is a fit where the model has none.
        double bay=0.;
        if(e.value("weapon",0)!=0 && part<0)bay=.5;
        else if(!spec || !(gear_part_id(part) || pylon(part))){
            const bool plane=part>=RootL && part<=WingR;
            const auto fit=!spec?Planform::Support{}:plane?spec->plan.wing_support:spec->plan.hull_support;
            bay=fit.width>0.?fit.width:.15;
        }
        BreakResponse energy;
        auto modes=ringing(material,half,impact,kg,liquid,work,area,plastic,bay,
                                 e.at("key")=="shedding" && !e.contains("workJ"),energy);
        if(energy.gain<=0.)return;
        const auto& key=e.at("key").get_ref<const std::string&>();
        const bool ground=key=="impact" || key=="scrape" || key=="part_impact";
        Subsoil under;
        if(ground && e.contains("ground")){
            const auto& row=e.at("ground");
            under={std::clamp(row.value("shear",under.shear_mps),40.,3000.),
                   std::clamp(row.value("density",under.density),900.,3000.),saturate(row.value("loose",under.loose))};
            // A compliant surface builds contact force more slowly. Filter
            // the excitation of the metal modes, leaving their frequencies,
            // internal losses and the independent ground push unchanged.
            const auto pavement=Subsoil::of(Soil::paved);
            const double relative=under.density*under.shear_mps/(pavement.density*pavement.shear_mps);
            const double delay=std::min(.009,modes.field.width*.16*std::max(0.,1./relative-1.));
            const auto drive=[delay](double hz){return 1./std::hypot(1.,2.*std::numbers::pi*hz*delay);};
            for(unsigned i=0;i<modes.count;++i)modes.modes[i].weight*=drive(modes.modes[i].hz);
            modes.field.ring*=drive(std::sqrt(modes.field.ring_low*modes.field.ring_high));
            modes.field.rise_s=std::hypot(modes.field.rise_s,delay);
            modes.field.edge*=std::sqrt(drive(modes.field.tear_hz));
        }
        queue(ModeWave,pos,at,energy.gain,1.,0.,14500.,local,modes);
        ++status.contacts;
        if(!ground)return;
        const auto soil=ground_shock(air,half,kg+liquid,work,under);
        if(soil.gain<.05 || (soil_at>=0. && std::abs(at-soil_at)<.11 && soil.gain<1.35*soil_gain))return;
        soil_at=at;soil_gain=soil.gain;
        Spectrum push;
        push.field=soil.field;
        queue(ModeWave,pos,at,soil.gain,1.,0.,soil.rain_hz,local,push);
        queue(Turbulence,pos,at+.35*soil.rain_s,soil.rain,.62,1./soil.rain_s,soil.rain_hz,local);
    }

    void event(const Json& e,const Json& packet) {
        const int actor=e.at("actor").get<int>();
        const bool mine=actor==own;
        const auto& key=e.at("key").get_ref<const std::string&>();
        const double val=e.value("value",0.);
        const int part=e.value("part",-1);
        const int tick=e.at("tick").get<int>();
        const auto pos=Vec::between(anchor,geo(e.at("position")));
        const double t=e.contains("fraction")?(tick+saturate(e.value("fraction",0.)))/hz:
            e.value("timeMs",1000.*tick/hz)*.001;
        const auto& aircraft=emitters.at(own).history.front();
        const bool incoming=key=="direct" || key=="proximity" || key=="inert_contact" || key=="inert_exit" || key=="ricochet";
        const int receiver=incoming?e.value("target",-1):actor;
        const auto found=emitters.find(receiver);
        const auto* spec=found==emitters.end()?nullptr:found->second.spec;
        const bool connected=receiver==own;
        const double dry=spec?spec->dry_mass:5000.;
        auto console_sound=[&](int sample,double gain,double rate,double lateral) {
            if(!mine)return;
            const Vec panel=aircraft.point(aircraft.seat+Vec{lateral,-.27,-.382});
            if(listener.inside || listener.cockpit_feedback){
                play(sample,gain,rate,lateral,13300.,0.,onset(t));
                return;
            }
            const double range=(panel-eye).length();
            const double transmission=std::lerp(.007,.57,aircraft.canopy)/(1.+range*range*1.5);
            queue(sample,panel,t,transmission*gain,rate,0.,std::lerp(480.,5220.,aircraft.canopy));
        };
        const auto effect=[&](int clip,double gain,double pitch){
            queue(clip,pos,t,gain,pitch,0.,16800.,connected);
        };
        if((key=="mount_lost" || key=="separation") && e.contains("vibration")){
            const auto& v=e.at("vibration");
            if(!v.is_array() || v.size()!=3 || !v[0].is_number() || !v[1].is_number() || !v[2].is_number())return;
            const double frequency=v.at(0),energy=v.at(1),loss=v.at(2);
            if(!(frequency>0. && energy>0. && loss>0.))return;
            Spectrum modes;
            const auto emit=[&](double ratio,double weight){
                const double f=frequency*ratio;
                if(f>8. && f<7400.)modes.add(f,loss*std::sqrt(ratio)+11.,.135*weight);
            };
            emit(1.,1.08);emit(6.267,.75);emit(17.55,.54);emit(34.39,.37);
            const double duration=std::clamp(1./loss,.012,.095);
            modes.field={std::clamp(.34/frequency,.0006,.008),duration,duration*2.,
                         std::clamp(frequency,38.,195.),.43,.14,.126,.04};
            queue(ModeWave,pos,t,level_from_power(energy,32.)*std::min(1.5,std::pow(energy/280.,.18)),
                  1.,0.,12300.,connected,modes);
            status.mode_hz=frequency;
            ++status.contacts;
            return;
        }
        if(key=="lightning")discharge(packet,pos,t,val);
        else if(key=="lightning_contact")queue(Fracture,pos,t,level_from_power(val,16.),1.87,45.,13000.,connected);
        else if(key=="escape_handle")console_sound(Switch,.61,.74,0.);
        else if(key=="canopy_release"){
            // The sill takes the momentum given to the hood, 10.5 m/s in the
            // escape model. The event carries the mass of the hood.
            const double kg=std::max(5.,val);
            knock(pos,t,.8+2.4*level_from_power(val,25.),55.6*kg,hood_stock,hood_half,kg,0.,connected);
        }
        else if(key=="eject")effect(EscapeJet,1.44+.53*level_from_power(val,80.),std::sqrt(air.c/340.));
        else if(key=="seat_release")effect(Relay,.64*level_from_power(val,420.),.83);
        else if(key=="parachute")queue(Turbulence,pos,t,.73*level_from_power(val,2.),.69,6.,5900.,connected);
        else if(key=="touchdown"){
            double work=0.;
            if(mine)for(int i=0;i<aircraft.struts;++i)work+=.5*std::max(0.,aircraft.normal[i]*aircraft.compression[i]);
            if(work<=0.)work=.5*dry*val*val;
            const double level=level_from_power(work,3800.);
            if(work>0.){
                // A loaded tyre and its oleo take a finite stroke. An
                // ordinary landing neither tears a sheet nor ruptures gas.
                const double stroke=spec?spec->reference_compression_m:.112;
                const double speed=std::sqrt(2.*work/dry);
                const double travel=std::clamp(stroke/std::max(.1,speed),.014,.19);
                Spectrum suspension;
                suspension.field={.13*travel,travel,.16+travel,std::clamp(.46*c/(tau*std::max(.26,
                    spec?gear_wheel_radius(*spec,1):.32)),36.,117.),.36,.28,.024,.083};
                suspension.field.rise_s=.037*travel;
                queue(ModeWave,pos,t,level,1.,0.,1630.,connected,suspension);
            }
        }else if(key=="water" || key=="water_fragment" || key=="water_breakup" || key=="ingestion"){
            const double measured=e.value("workJ",key=="water"?.5*dry*val*val:0.);
            const double level=level_from_power(measured,3200.);
            queue(Turbulence,pos,t,.88*level,.53,5.8,960.,connected);
            queue(Drops,pos,t,.91*level,.67,6.2,6900.,false);
        }else if(key=="surface" && e.contains("ground")){
            const auto& surface=e.at("ground");
            const auto material=surface.value("material","");
            const double energy=surface.value("normalJ",0.)+e.value("burstWorkJ",0.);
            const double slide=std::max(0.,e.value("workJ",0.)-energy);
            const double level=level_from_power(energy+.14*slide,16000.);
            const double scale=std::clamp(std::pow(36000./std::max(1.,energy),.13),.38,1.65);
            if(material=="water"){
                queue(Drops,pos,t,.84*level,scale,7.*scale,12000.);
                queue(Turbulence,pos,t,.97*level,.74*scale,9.*scale,1800.);
            }else{
                const double loose=saturate(surface.value("loose",1.));
                const double hard=1.-loose;
                const double wet=1.-std::exp(-.14*std::max(0.,surface.value("rain",0.)));
                const double grain=std::clamp(surface.value("shear",170.)/450.,.45,1.62);
                queue(Turbulence,pos,t,level*(.41+.72*loose),.68*scale,16.*scale,950.+3340.*hard);
                queue(Fracture,pos,t,level*hard*(.94-.48*wet),scale*grain,28.*scale,13600.);
                if(material=="metal")queue(Cannon,pos,t,.49*level,1.54*scale,0.,15200.);
                if(wet>0.)queue(Drops,pos,t,.61*level*wet,scale,14.*scale,7100.);
            }
        }else if(key=="impact" || key=="collision" || key=="scrape" || key=="part_impact" ||
                 key=="bridge" || key=="railway" || key=="structure" || key=="fitting" || incoming || key=="inert_exit"){
            const double fallback=key=="scrape" || key=="part_impact"?val:
                (key=="impact" || key=="collision"?.5*dry*val*val:0.);
            const double work=e.value("workJ",fallback);
            const bool offset=incoming && e.contains("toSurface") && e.contains("sourceJ");
            const auto face=offset?pos+vector(e.at("toSurface")):pos;
            const auto receipt=t+(offset && key=="proximity"?.001*e.value("firstTransferMs",0.):0.);
            resonance(e,spec,part,face,receipt,work,connected && key!="part_impact");
            if(incoming && e.contains("backJ") && e.contains("backOffset"))
                queue(Fracture,pos+vector(e.at("backOffset")),t+e.value("backDelay",0.),
                      .52*level_from_power(e.value("backJ",0.),2300.),1.76,66.,15600.,connected);
            if(key=="part_impact" && work>0.)++status.loose_contacts;
        }else if(key=="shedding" || key=="separation" || key=="mount_lost" || key=="store_break" || key=="strut_loss"){
            if(key=="separation" && pylon(part))return;
            const double q=found==emitters.end()?0.:found->second.history.front().qbar;
            // Dynamic pressure on an exposed piece can excite a torn edge.
            // Do not infer a gas detonation or repeat cumulative crush work.
            double vibration=0.;
            if(key=="shedding"){
                if(e.contains("resonator"))vibration=e.at("resonator").value("fractureJ",0.);
                else if(spec && part>=0 && part<part_count)
                    vibration=q*std::max(0.,val)/section_material(*spec,part).density;
            }
            resonance(e,spec,part,pos,t,e.value("workJ",vibration),connected);
        }else if(key=="spill"){
            // A release of cold liquid has no combustion pulse.
            queue(Turbulence,pos,t,.28*level_from_power(val,.12),1.94,12.,6800.,false);
        }else if(key=="release" || key=="latch" || key=="jettison" || key=="jettison_tanks"){
            // The ejector foot and the hooks strike a light skinned pylon.
            // Foot mass, stroke speed and pylon box are fits.
            const auto shell=spec?section_material(*spec,WingL):SectionMaterial{2780.,72.4e9,325.e6,.109};
            const double foot=key=="latch"?3.:19.;
            knock(pos,t,1.25*level_from_power(foot,4.),foot,shell,{.055,.16,.85},38.,.15,connected);
        }else if(key=="gun" && e.contains("muzzleJ")){
            const double bore=std::clamp(e.value("boreMm",20.),10.,45.);
            const double barrels=std::clamp(e.value("barrels",1.),1.,7.);
            const double cadence=std::clamp(e.value("rpm",1500.)/1500.,.45,4.);
            const double gain=level_from_power(e.value("muzzleJ",0.),14500.)/std::sqrt(std::max(1.,cadence*.66));
            const double pitch=std::sqrt(22./bore)*air.c/340.;
            const double kick=saturate((bore-17.)/13.);
            const double action=.96+.012*e.value("barrel",0)+.03*std::log(barrels);
            // Separate breech vibration from the propellant report. A
            // sealed canopy attenuates the latter. No burst recording
            // imposes an extra rate over the individual feed clock.
            queue(Cannon,pos,t,gain*(1.09-.51*kick),pitch*action,0.,17200.);
            queue(HeavyCannon,pos,t,gain*(.21+.84*kick),pitch,0.,4300.,connected);
            queue(Fracture,pos,t+.003/action,gain*.24,action*(1.+.12*barrels),58.*cadence,8100.,connected);
        }else if(key=="gun"){
            effect(Burst,.52+.21*saturate(val),air.c/315.);
        }else if(mine && (key=="power" || key=="start" || key.starts_with("engine"))){
            console_sound(Relay,.511,.88+.14*saturate(aircraft.volts/28.),-.392);
        }else if(mine && (key=="radar" || key=="gear" || key=="flaps" || key=="arm" ||
                        key=="mode" || key=="canopy" || key=="airbrake" || key=="parking" ||
                        key=="nav_lights" || key=="landing_lights" || key=="taxi_lights" || key=="panel_lights" || key=="trim" || key=="level" || key=="next_weapon" || key=="next_type" || key=="default_weapon" || key=="assist")){
            console_sound(Switch,.428,val>.5?1.08:.94,key=="gear"?-.38:key=="flaps"?-.45:.178);
        }
        const bool expansion=(key=="fuel_flash" && val>0.) || key=="direct" || key=="proximity" || key=="surface";
        if(expansion && e.contains("sourceJ")){
            const auto origin=key=="surface" && e.contains("toSurface")?pos-vector(e.at("toSurface")):pos;
            const double release=e.value("sourceJ",0.);
            pressure_wave(origin,t,release);
            // Broken casing texture shares the same source and arrival.
            // A gas flash or intact article has no metal component.
            if(release>0. && e.value("caseJ",0.)>0.){
                const auto pattern=e.value("spread","");
                const double mass=e.value("movingKg",1.);
                const double scale=std::clamp(std::pow(10./std::max(.1,mass),.22),.45,1.6);
                const double ring=pattern=="continuous"?.63:pattern=="rods"?.84:1.2;
                queue(Fracture,origin,t,level_from_power(e.value("caseJ",0.),72000.)*1.12,
                      scale*ring,14.*scale,13500.);
            }
        }
    }
    // A source may already have left the world when its sound catches
    // the camera. Keep short, sparse acoustic tracks for visible objects.
    // This channel is separate from pressure impulses and from fuel
    // still carried by the aircraft or wreckage. A cloud id follows its
    // own moving centre even after the original body has disappeared.
    void combustion_sources(const Json& packet){
        const auto record=[&](const Json& q,bool wreck){
            const auto watts=std::max(0.,q.value("burnW",0.));
            status.burning_w+=watts;
            const auto slot=std::clamp(q.value("owner",-1),-1,1024);
            const auto id=(std::uint64_t(wreck)<<63)|(std::uint64_t(slot+1)<<32)|q.at("id").get<std::uint32_t>();
            const Vec centre=Vec::between(anchor,geo(q.at(wreck?"at":"position")));
            if((centre-eye).squared()>near_range*near_range)return;
            if(!plumes.contains(id) && (watts<=0. || plumes.size()>=512))return;
            auto& fire=plumes[id];
            auto& points=fire.history;
            if(!points.empty() && now<=points.front().time)return;
            if(!points.empty() && now-points.front().time>.18)points.clear();
            const double age=std::max(0.,q.value("age",0.));
            if(points.empty()){
                const auto part=std::clamp(q.value("part",-1),-1,part_count-1);
                fire.channel=wreck?96000+slot+1:42000+(slot+1)*(part_count+1)+part+1;
                if(before>=0. && age<=.18 && age<=now-before+.00001 && now>before){
                    const auto v=q.contains("velocity")?vector(q.at("velocity")):Vec{};
                    const double span=age>1.e-6?age:std::min(now-before,1./hz);
                    points.push_front({centre-v*span,now-span,0.});
                }
            }
            const auto radius=wreck?.5*fire_diameter(watts,air):std::max(.01,q.value("radius",0.));
            const auto residue=std::max(0.,q.value(wreck?"hotGasKg":"thermalKg",0.));
            points.push_front({centre,now,watts,radius,residue});
        };
        if(packet.contains("plumes"))for(const auto& q:packet.at("plumes"))record(q,false);
        // Wreckage spray has its own measured rate after separation. Do
        // not count terrain scorch marks, the fuel stock or work as heat.
        if(packet.contains("wreckage"))for(const auto& q:packet.at("wreckage"))
            if(!q.value("rangeOnly",false) && q.contains("burnW") && q.contains("at"))record(q,true);
    }
    void plume_arrival(){
        struct PlumeSum {
            double power=0.,prior=0.,weight=0.,pan=0.,doppler=0.,qbar=0.,cutoff=0.,radius=0.,hot=0.,tau=0.;
        };
        // A fragmented spill can have hundreds of samples. Resolve the
        // flight time of each parcel first, then pool acoustic power per
        // parent member. Subdividing one cloud must not multiply its roar.
        std::map<int,PlumeSum> groups;
        for(auto& [id,cloud]:plumes){
            auto& h=cloud.history;
            while(!h.empty() && now-h.back().time>near_range/240.+.18)h.pop_back();
            for(std::size_t i=1;i<h.size();++i){
                const auto& a=h[i-1];const auto& b=h[i];
                const double dt=a.time-b.time;
                if(dt<=1.e-6)continue;
                const double age=now-a.time;
                const Vec relative=a.pos-eye+wind*age;
                const auto velocity=(a.pos-b.pos)/dt-wind;
                const double max_move=velocity.length()*dt;
                if(relative.length()>c*(age+dt)+max_move)continue;
                if(relative.length()+max_move<c*age)continue;
                const auto paths=propagate(relative,velocity,listener.velocity-wind,c,age,age+dt);
                if(!paths.count)continue;
                const auto& path=paths.wave[0];
                if(a.watts<=0. || path.distance>=near_range)break;
                const double transmission=spread(path.distance)*ease(near_range,270.,path.distance);
                const double w=a.watts*transmission*transmission;
                auto& sum=groups[cloud.channel];
                sum.power+=a.watts;
                sum.prior+=b.watts;
                sum.weight+=w;
                sum.pan-=w*.94*path.direction.dot(listener.right);
                sum.doppler+=w*path.doppler;
                sum.qbar+=w*.5*air.density*velocity.squared();
                sum.cutoff+=w*std::lerp(air.cutoff(path.distance),1270.,seal);
                sum.radius+=w*a.radius;
                sum.hot+=a.hot_kg;
                sum.tau+=w*std::max({.0008,a.radius/c,.5*dt})/path.doppler;
                break;
            }
        }
        for(const auto& [channel,s]:groups){
            if(!(s.weight>0. && s.power>0.))continue;
            const double gain=std::sqrt(s.weight/s.power)*(1.-.64*seal)*air.radiation();
            const double radius=s.radius/s.weight,pan=s.pan/s.weight,cutoff=s.cutoff/s.weight;
            const double volume=4.*std::numbers::pi*radius*radius*radius/3.;
            const double heat=level_from_power(s.hot*jet_fuel_heat_j_kg,
                volume*air.density*1005.*air.temperature_k);
            const FuelDrive burn{s.power/5.e6,0.,s.power/jet_fuel_heat_j_kg,0.,0.,0.,s.qbar/s.weight};
            const double intensity=std::min(3.1,std::pow(1.+s.power/1.8e7,.18));
            fuel_sound(channel,burn,gain*intensity,s.doppler/s.weight,pan,pan,cutoff,2.*radius*heat);

            // A compact, time-varying heat source displaces air. Its
            // transient pressure follows the derivative of thermal
            // power. The finite source size and sampling interval limit
            // bandwidth. Stored heat does not ignite a second pulse.
            const double impulse=.4/(4.*std::numbers::pi*c*c);
            HeatFlow flux{impulse*s.prior,impulse*s.power,1.-std::exp(-s.weight/(sample_rate*s.tau))};
            sustain(channel,Expansion,gain,1.,pan,cutoff,0,{},flux);
        }
        std::erase_if(plumes,[](const auto& track){return track.second.history.empty();});
    }
    void moving_objects(const Json& packet){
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
            h.push_front({position,now,o.value("power",0.),{},o.value("thrustN",-1.),
                          std::clamp(o.value("radiusM",.064),.03,.4),
                          o.contains("jetAxis")?vector(o.at("jetAxis")):Vec{}});
        }
        if(packet.contains("debris"))for(const auto& piece:packet.at("debris")){
            const double watts=std::max(0.,piece.value("burnW",0.));
            const double fog=std::max(0.,piece.value("mistKg",0.));
            const double flow=std::max(0.,piece.value("leakKgS",0.));
            const bool wet=watts>0. || fog>0. || flow>0.;
            const int id=-1-piece.at("serial").get<int>();
            const bool resting=piece.value("rest",false);
            if(resting && !wet && !patches.contains(id))continue;
            status.burning_w+=watts;
            const Vec centre=Vec::between(anchor,geo(piece.at("position")));
            const auto attitude=piece.contains("angles")?vector(piece.at("angles")):Vec{};
            const Frame frame(-attitude.y/radians,attitude.x/radians,-attitude.z/radians);
            if((centre-eye).squared()<=near_range*near_range && (!resting || patches.contains(id))){
                // The first recorded surface meter can coincide with the
                // final step before rest. A previous visible airborne pose
                // establishes the zero counter without replaying old work
                // when the camera switches to an already stopped piece.
                auto& patch=patches[id];
                const double dt=now-patch.time;
                const auto measured=piece.find("surfaceWork");
                const auto meter=measured!=piece.end()?surface_work(*measured):SurfaceWork{};
                if(measured!=piece.end() && patch.time>=0. && dt>0. && dt<.18){
                    const auto contact=interval(meter,patch.meter,dt,piece.value("mass",0.));
                    if(contact.watts>0.){
                        if(!patch.channel)patch.channel=30000+2*(pass_channel++%2048);
                        const auto owner=emitters.find(piece.value("owner",-1));
                        const double area=std::sqrt(std::max(0.,contact.mass));
                        rub(patch.channel,contact,owner!=emitters.end()?owner->second.spec:nullptr,
                            patch.centre+patch.attitude.world(contact.offset),centre+frame.world(contact.offset),
                            dt,area/(area+15.));
                        status.loose_sliding_w+=contact.watts;
                    }
                }
                if(resting)patches.erase(id);
                else patch={meter,centre,frame,now,patch.channel};
            }
            if(!wet)continue;
            Vec position=centre;
            if(piece.contains("angles") && piece.contains("vent"))
                position+=frame.world(vector(piece.at("vent")));
            if((position-eye).squared()>near_range*near_range || (flybys.size()>=192 && !flybys.contains(id)))continue;
            auto& track=flybys[id];
            auto& points=track.history;
            if(points.empty())track.channel=30000+2*(pass_channel++%2048);
            if(!points.empty() && now<=points.front().time)continue;
            if(!points.empty() && now-points.front().time>.18)points.clear();
            if(points.size()>=2 && now-points[1].time<.022)points.pop_front();
            const FuelDrive spray{watts/5.e6,fog/.48,watts/jet_fuel_heat_j_kg,fog,flow,0.,
                                  std::max(0.,piece.value("qbar",0.))};
            points.push_front({position,now,0.,spray});
        }
        std::erase_if(patches,[&](const auto& p){return now-p.second.time>=.18;});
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
                const double level=(1.-.62*seal)*air.radiation()*ease(530.,270.,range);
                if(id<0){
                    fuel_sound(pass.channel+1,a.spray,level*spread(range),pitch,side,side,
                               std::lerp(air.cutoff(range),3120.,seal));
                    break;
                }
                const double velocity_gain=ease(42.,286.,(velocity-(listener.velocity-wind)).length());
                const double close=level/(1.+range/(pass.round?13.:58.));
                const double filter=std::lerp(air.cutoff(range),3120.,seal);
                if(!pass.passed && velocity_gain>.32 && range<(pass.round?56.:205.)){
                    pass.passed=true;++status.flybys;
                    if(velocity.length()>c)
                        play(Front,close*velocity_gain*.66,
                             .08/std::clamp((.7+range*.052)/c,.002,.037),side,filter);
                }
                sustain(pass.channel,Air,close*velocity_gain*(pass.round?.42:.695),
                        (pass.round?2.11:1.35)*pitch,side,filter);
                if(!pass.round){
                    sustain(pass.channel,Ram,close*.453*velocity_gain,.893*pitch,side,filter*.74);
                    if(a.thrust<0.){
                        sustain(pass.channel,Hot,level*spread(range)*a.burn*.37,1.53*pitch,side,filter*.87);
                    }else{
                        const double u=saturate((path.age-young)/duration);
                        const double thrust=std::lerp(a.thrust,b.thrust,u);
                        const double drive=std::lerp(a.burn,b.burn,u);
                        const double aft=.5+.5*std::clamp((a.jet+(b.jet-a.jet)*u).dot(path.direction),-1.,1.);
                        const double roar=level*spread(range)*level_from_power(thrust,12400.)*(.63+.67*aft);
                        const double rate=pitch*(.68+.43*drive)*std::sqrt(.069/a.radius)*(c/340.);
                        sustain(pass.channel,Rocket,roar,rate,side,filter*(.57+.39*aft));
                        sustain(pass.channel,Crackle,roar*.17,rate*1.27,side,filter);
                    }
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
        if(slot!=own || now>time || time-now>1.)reset();
        if(now<0)anchor=pos;
        own=slot;
        listener=obs;
        const Vec next_eye=Vec::between(anchor,pos)+listener.offset;
        const bool jumped=now<0. || (next_eye-eye).length()>256.;
        staging.room.cut=jumped;
        if(jumped || listener.inside!=was_inside){
            // Teleporting between cameras is not the arrival of a new wave.
            for(auto& [_,p]:emitters)p.primed=false;
            flybys.clear();slides.clear();patches.clear();plumes.clear();
            if(now>=0 && (next_eye-eye).length()>256.)pending.clear();
        }
        prior_eye=eye;eye=next_eye;was_inside=listener.inside;
        before=now;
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
        const double pressure=state.value("staticPa",101325.*std::exp(-std::max(0.,pos.alt)/8430.));
        air=Medium::local(pressure,t,state.value("humidity",.5),c);
        status.impedance=air.impedance;
        status.wheel_w=status.actuator_w=status.burning_w=0.;
        status.sliding_w=status.normal_w=status.loose_sliding_w=status.slide_speed=0.;
        status.arrived_slide_j=0.;
        staging.size=0;
        status.closest_m=1.e8;status.doppler=0.;
        status.rain_glass=status.rain_surface=0.;
        auto update=[&](const Json& p) {
            const int id=p.at("slot").get<int>();
            if(id<0 || id>1024)return;
            auto& actor=emitters[id];
            if(actor.id!=id || actor.model!=p.at("id").get_ref<const std::string&>()){
                actor.id=id;
                actor.model=p.at("id").get<std::string>();
                try{actor.spec=&aircombat::airframe(actor.model);}
                catch(const std::invalid_argument&){actor.spec=nullptr;}
                actor.history.clear();
                slides.erase(airframe_rubbing+id);
            }
            auto& h=actor.history;
            const Json* readings=id==own?&state:(p.contains("state")?&p.at("state"):nullptr);
            Source newest=decode(p,now,anchor,readings,air);
            ContactDrive scrape{};
            status.burning_w+=newest.burn_w;
            if(id==own){
                enclosure(newest,actor.spec);
                local_rain(pos.alt+listener.offset.y,newest.agl+listener.offset.y);
            }
            const auto* prev=h.empty()?nullptr:&h.front();
            if(prev && prev->time==now && h.size()>1)prev=&h[1];
            if(readings && readings->contains("surfaceWork")){
                newest.surface=surface_work(readings->at("surfaceWork"));
                if(prev && now-prev->time<.35)
                    scrape=interval(newest.surface,prev->surface,now-prev->time,
                                    newest.mass>0.?newest.mass:prev->mass);
            }else if(readings && readings->value("wow",false)){
                // Legacy packets have no tangential/normal split.
                scrape={std::max(0.,readings->value("contactEnergy",0.))*hz,0.,
                    std::hypot(newest.vel.x,newest.vel.z),newest.mass,{}};
            }
            if(prev && prev->time<now && now-prev->time<.35 && h.front().time<now){
                for(int i=0;i<newest.struts;++i)newest.leg_speed[i]=(newest.legs[i]-prev->legs[i])/(now-prev->time);
                mechanical(*prev,newest,id==own,actor.spec);
                // Unlike cockpit fittings, the sound of metal sliding on
                // ground does not disappear when the observer stops following.
                if(scrape.watts>0. && (newest.water_speed<=0. || newest.surface.part>=0)){
                    const Vec offset=scrape.offset;
                    rub(airframe_rubbing+id,scrape,actor.spec,prev->point(offset),newest.point(offset),
                        now-prev->time,.72,id==own);
                }
            }
            if(id==own){
                status.sliding_w=scrape.watts;
                status.normal_w=scrape.normal;
                status.slide_speed=scrape.speed;
                if(listener.inside)airframe(newest,prev,actor.spec);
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
        combustion_sources(j);
        plume_arrival();
        moving_objects(j);
        receive_rubbing();
        int last_tick=event_tick;
        if(j.contains("events"))for(const auto& e:j.at("events")){
            if(e.contains("seq")){
                const int sequence=e.at("seq");
                if(sequence<=event_sequence)continue;
                event_sequence=sequence;
            }else if(e.at("tick").get<int>()<=event_tick)continue;
            event(e,j);last_tick=std::max(last_tick,e.at("tick").get<int>());
        }
        event_tick=last_tick;
        thunder(j,jumped);
        receive_waves();
    }
    void latch(){
        const unsigned epoch=generation.load(std::memory_order_acquire);
        if(audio_generation!=epoch){
            streams.clear();
            envelope=hpf[0]=hpf[1]=memory[0]=memory[1]=0;
            volume=0;delay.fill({});write=0;excitation=0;audio_generation=epoch;
            voice_replacements.store(0,std::memory_order_relaxed);
        }
        auto current=tail.load(std::memory_order_relaxed);
        const auto end=head.load(std::memory_order_acquire);
        // A slow or irregular output callback may consume multiple
        // physics updates at once. Their events retain source-clock offsets
        // before the entire flight stream is resampled by the player.
        unsigned lead=0;
        for(;current!=end;current=(current+1)%buffer_count){
            const auto& p=updates[current];
            if(p.epoch!=audio_generation)continue;
            const bool turn=(space.right-p.room.right).squared()>1.e-14 || space.seal!=p.room.seal;
            space=p.room;
            for(auto& s:streams){
                if(!s.once)s.tl=s.tr=0;
                else if(s.path.gain>0.){
                    if(space.cut){s.tl=s.tr=0;s.path={};}
                    else if(turn)s.set(s.path.level(space.seal),s.rate,s.path.balance(space.right),s.path.filter(space.seal));
                }
            }
            for(unsigned i=0;i<p.size;++i){
                const auto& cmd=p.items[i];
                if(cmd.slot<0)trigger_voice(cmd,lead);
                else set_voice(cmd);
            }
            lead+=p.samples;
        }
        tail.store(current,std::memory_order_release);
    }
    // An electrical earpiece cannot excite a cabin or a ground echo.
    // Keep it separate up to the linked output limiter. No allocation on
    // the callback thread, even with a large offline capture buffer.
    std::array<Stereo,1024> headphones{};
    float mix_block(std::span<Stereo> buffer){
        const auto direct=std::span(headphones).first(buffer.size());
        std::fill(direct.begin(),direct.end(),Stereo{});
        std::fill(buffer.begin(),buffer.end(),Stereo{});
        std::erase_if(streams,[&](auto& voice){
            return !voice.render(voice.headset?direct:buffer,bank[voice.clip]);
        });
        const float wet=space.reflection;
        float top=0;
        for(std::size_t i=0;i<buffer.size();++i){
            auto& frame=buffer[i];
            const auto& a=delay[(write-space.samples[0])&8191];
            const auto& b=delay[(write-space.samples[1])&8191];
            const auto& d=delay[(write-space.samples[2])&8191];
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
            float l=channel(frame.left+reflection.left*wet+direct[i].left,0);
            float r=channel(frame.right+reflection.right*wet+direct[i].right,1);
            const auto amp=std::max(std::abs(l),std::abs(r));
            envelope=std::max(amp,envelope*.99979f);
            // Stereo-linked peak hold prevents a transient pulling the image
            // to one side. Leave headroom for host mixing and sample conversion.
            const float over=std::max(0.f,envelope-.51f);
            const float g=envelope>.51f?(.51f+.393f*over/(.393f+over))/envelope:1.f;
            frame={l*g,r*g};
            top=std::max(top,amp*g);
        }
        return top;
    }
    void render(std::span<Stereo> buffer){
        latch();
        float top=0.f;
        while(!buffer.empty()){
            const auto n=std::min(buffer.size(),headphones.size());
            top=std::max(top,mix_block(buffer.first(n)));
            buffer=buffer.subspan(n);
        }
        voices.store(int(streams.size()),std::memory_order_relaxed);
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
    m.voice_replacements=impl_->voice_replacements.load(std::memory_order_relaxed);
    m.peak=impl_->peak.load(std::memory_order_relaxed);
    return m;
}
void Scene::clear(){impl_->reset();}
} // namespace aircombat::audio
