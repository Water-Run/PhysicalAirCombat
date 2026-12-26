// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/peripherals.hpp>
#include <algorithm>
#include <cstdio>
#include <cstring>
#include <vector>

#if defined(_WIN32)
#define DIRECTINPUT_VERSION 0x0800
#include <windows.h>
#include <dinput.h>
#elif defined(__linux__) && !defined(__ANDROID__)
#include <linux/joystick.h>
#include <unistd.h>
#include <fcntl.h>
#include <sys/ioctl.h>
#include <cerrno>
#endif

namespace aircombat {
namespace {
[[maybe_unused]] std::string trimmed(std::string s) {
    const auto first=s.find_first_not_of(" \t\r\n");
    if(first==s.npos)return "Joystick";
    return s.substr(first,1+s.find_last_not_of(" \t\r\n")-first);
}
#if defined(_WIN32)
std::string display_name(const WCHAR* text){
    auto size=WideCharToMultiByte(CP_UTF8,0,text,-1,nullptr,0,nullptr,nullptr);
    if(size<2)return "Joystick";
    std::string name(static_cast<std::size_t>(size),'\0');
    WideCharToMultiByte(CP_UTF8,0,text,-1,name.data(),size,nullptr,nullptr);
    name.resize(size-1);
    return trimmed(name);
}
struct Device{
    IDirectInputDevice8W* input=nullptr;
    GUID instance{};
    StickState state;
    bool available=true;
    ~Device(){if(input){input->Unacquire();input->Release();}}
    static BOOL CALLBACK axis(LPCDIDEVICEOBJECTINSTANCEW object,void* context){
        auto& d=*static_cast<Device*>(context);
        constexpr DWORD offsets[]={DIJOFS_X,DIJOFS_Y,DIJOFS_Z,DIJOFS_RX,DIJOFS_RY,DIJOFS_RZ,
                                    DIJOFS_SLIDER(0),DIJOFS_SLIDER(1)};
        for(unsigned k=0;k<8;++k){
            if(offsets[k]!=object->dwOfs)continue;
            DIPROPRANGE range{};
            range.diph.dwSize=sizeof(range);range.diph.dwHeaderSize=sizeof(DIPROPHEADER);
            range.diph.dwHow=DIPH_BYID;range.diph.dwObj=object->dwType;
            range.lMin=-32768;range.lMax=32767;
            if(SUCCEEDED(d.input->SetProperty(DIPROP_RANGE,&range.diph)))
                d.state.axes_mask|=1u<<k;
            break;
        }
        return DIENUM_CONTINUE;
    }
    void poll(){
        auto& s=state;
        s.ready=false;
        HRESULT hr=input->Poll();
        if(FAILED(hr)){
            hr=input->Acquire();
            if(FAILED(hr))return;
            input->Poll();
        }
        DIJOYSTATE2 current{};
        if(FAILED(input->GetDeviceState(sizeof(current),&current)))return;
        const LONG positions[]={current.lX,current.lY,current.lZ,current.lRx,current.lRy,current.lRz,
                                current.rglSlider[0],current.rglSlider[1]};
        for(unsigned i=0;i<8;++i)
            s.axes[i]=std::clamp(float(positions[i])/32767.f,-1.f,1.f);
        for(unsigned i=0;i<128;++i)s.buttons[i]=(current.rgbButtons[i]&0x80u)!=0;
        for(unsigned i=0;i<4;++i)
            s.hats[i]=(current.rgdwPOV[i]&0xffffu)==0xffffu?-1:int((current.rgdwPOV[i]+2250)/4500)%8;
        s.ready=true;
    }
};
#elif defined(__linux__) && !defined(__ANDROID__)
struct Device{
    int fd=-1;
    std::array<unsigned char,ABS_CNT> axis{};
    std::array<int,8> hat{};
    StickState state;
    int axis_id(unsigned code)const{
        if(code<=ABS_RZ)return int(code);
        if(code==ABS_THROTTLE || code==ABS_GAS)return 6;
        if(code==ABS_RUDDER || code==ABS_BRAKE)return 7;
        return -1;
    }
    ~Device(){if(fd>=0)::close(fd);}
    void poll(){
        if(fd<0){state.ready=false;return;}
        js_event e{};
        for(int i=0;i<512;++i){
            const auto n=::read(fd,&e,sizeof(e));
            if(n<0 && (errno==EAGAIN || errno==EWOULDBLOCK))break;
            if(n!=sizeof(e)){state.ready=false;::close(fd);fd=-1;return;}
            const auto type=e.type&~JS_EVENT_INIT;
            if(type==JS_EVENT_AXIS && e.number<axis.size()){
                const auto code=axis[e.number];
                const int k=axis_id(code);
                if(k>=0)state.axes[k]=std::clamp(float(e.value)/32767.f,-1.f,1.f);
                if(code>=ABS_HAT0X && code<=ABS_HAT3Y)hat[code-ABS_HAT0X]=(e.value>8192)-(e.value< -8192);
            }else if(type==JS_EVENT_BUTTON && e.number<128)state.buttons[e.number]=e.value!=0;
        }
        constexpr int compass[]={7,0,1,6,-1,2,5,4,3};
        for(int j=0;j<4;++j)state.hats[j]=compass[(hat[2*j+1]+1)*3+hat[2*j]+1];
        state.ready=true;
    }
};
#endif
}

struct Peripherals::Impl {
    std::vector<StickState> devices;
#if defined(_WIN32)
    HWND window{};
    IDirectInput8W* direct=nullptr;
    std::vector<std::unique_ptr<Device>> sources;
    explicit Impl(std::uintptr_t handle) {
        window=reinterpret_cast<HWND>(handle);
        DWORD pid=0;
        if(!window || !GetWindowThreadProcessId(window,&pid) || pid!=GetCurrentProcessId())return;
        if(FAILED(DirectInput8Create(GetModuleHandleW(nullptr),DIRECTINPUT_VERSION,IID_IDirectInput8W,
                              reinterpret_cast<void**>(&direct),nullptr)))direct=nullptr;
    }
    ~Impl(){sources.clear();if(direct)direct->Release();}
    static BOOL CALLBACK enumerate(LPCDIDEVICEINSTANCEW info,void* context){
        auto& self=*static_cast<Impl*>(context);
        if(self.sources.size()>32)return DIENUM_STOP;
        for(auto& device:self.sources){
            if(IsEqualGUID(device->instance,info->guidInstance)){
                device->available=true;return DIENUM_CONTINUE;
            }
        }
        auto candidate=std::make_unique<Device>();
        auto& device=*candidate;
        if(FAILED(self.direct->CreateDevice(info->guidInstance,&device.input,nullptr)))return DIENUM_CONTINUE;
        if(FAILED(device.input->SetDataFormat(&c_dfDIJoystick2)) ||
           FAILED(device.input->SetCooperativeLevel(self.window,DISCL_FOREGROUND|DISCL_NONEXCLUSIVE)))
            return DIENUM_CONTINUE;
        device.instance=info->guidInstance;
        device.input->EnumObjects(Device::axis,&device,DIDFT_AXIS);
        device.state.name=display_name(info->tszProductName);
        char id[64];
        std::snprintf(id,sizeof(id),"di-%08lx-%08lx",
                      static_cast<unsigned long>(info->guidProduct.Data1),
                      static_cast<unsigned long>(info->guidInstance.Data1));
        device.state.key=id;
        device.input->Acquire();
        self.sources.push_back(std::move(candidate));
        return DIENUM_CONTINUE;
    }
    void refresh(){
        if(!direct)return;
        for(auto& device:sources)device->available=false;
        direct->EnumDevices(DI8DEVCLASS_GAMECTRL,enumerate,this,DIEDFL_ATTACHEDONLY);
        std::erase_if(sources,[](const auto& d){return !d->available;});
    }
#elif defined(__linux__) && !defined(__ANDROID__)
    std::vector<std::unique_ptr<Device>> sources;
    explicit Impl(std::uintptr_t){}
    void refresh(){
        std::erase_if(sources,[](const auto& d){return d->fd<0;});
        for(int i=0;i<32;++i) {
            auto key="js"+std::to_string(i);
            if(std::any_of(sources.begin(),sources.end(),[&](auto& d){return d->state.key==key;}))continue;
            int fd=::open(("/dev/input/"+key).c_str(),O_RDONLY|O_NONBLOCK|O_CLOEXEC);
            if(fd<0)continue;
            auto device=std::make_unique<Device>();
            device->fd=fd;
            char name[192]{};
            unsigned char count=0;
            if(ioctl(fd,JSIOCGNAME(sizeof(name)-1),name)<0 || ioctl(fd,JSIOCGAXES,&count)<0 ||
               ioctl(fd,JSIOCGAXMAP,device->axis.data())<0)continue;
            device->state.name=trimmed(name);device->state.key=key;
            for(unsigned j=0;j<count && j<device->axis.size();++j){
                auto n=device->axis_id(device->axis[j]);
                if(n>=0)device->state.axes_mask|=1u<<n;
            }
            sources.push_back(std::move(device));
        }
    }
#else
    explicit Impl(std::uintptr_t){}
    void refresh(){}
#endif
    std::span<const StickState> sample() {
        devices.clear();
#if defined(_WIN32) || (defined(__linux__) && !defined(__ANDROID__))
        for(auto& d:sources){d->poll();devices.push_back(d->state);}
#endif
        return devices;
    }
};

Peripherals::Peripherals(std::uintptr_t window):impl(std::make_unique<Impl>(window)){impl->refresh();}
Peripherals::~Peripherals()=default;
void Peripherals::refresh(){impl->refresh();}
std::span<const StickState> Peripherals::sample(){return impl->sample();}
} // namespace aircombat
