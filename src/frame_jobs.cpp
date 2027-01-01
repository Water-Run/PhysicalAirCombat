// SPDX-License-Identifier: GPL-3.0-or-later
#include "frame_jobs.hpp"
#include <charconv>
#include <cstdlib>
#include <string_view>
#if defined(__APPLE__)
#include <pthread/qos.h>
#elif defined(_WIN32)
// MinGW hides SetThreadInformation below Windows 8. Godot needs Windows 10.
#if !defined(_WIN32_WINNT) || _WIN32_WINNT<0x0A00
#undef _WIN32_WINNT
#define _WIN32_WINNT 0x0A00
#endif
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <cstddef>
#include <set>
#include <vector>
#endif

namespace aircombat {
#if defined(_WIN32) && defined(THREAD_POWER_THROTTLING_CURRENT_VERSION)
namespace {
struct Topology {
    std::vector<ULONG> fast;
    unsigned physical=0,performance=0;
};
Topology read_topology(){
    ULONG bytes=0;
    GetSystemCpuSetInformation(nullptr,0,&bytes,GetCurrentProcess(),0);
    std::vector<std::byte> data(bytes);
    if(!bytes || !GetSystemCpuSetInformation(reinterpret_cast<SYSTEM_CPU_SET_INFORMATION*>(data.data()),bytes,&bytes,
            GetCurrentProcess(),0))return {};
    Topology result;
    std::set<unsigned> all,fast;
    int top=-1;
    for(ULONG at=0;at<bytes;){
        const auto& entry=*reinterpret_cast<const SYSTEM_CPU_SET_INFORMATION*>(data.data()+at);
        if(!entry.Size)break;
        at+=entry.Size;
        if(entry.Type!=CpuSetInformation || (entry.CpuSet.Allocated && !entry.CpuSet.AllocatedToTargetProcess))continue;
        const auto core=unsigned(entry.CpuSet.Group)*256+entry.CpuSet.CoreIndex;
        all.insert(core);
        const int kind=entry.CpuSet.EfficiencyClass;
        if(kind>top){
            top=kind;
            fast.clear();
            result.fast.clear();
        }
        if(kind==top){
            fast.insert(core);
            result.fast.push_back(entry.CpuSet.Id);
        }
    }
    result.physical=unsigned(all.size());
    result.performance=unsigned(fast.size());
    if(fast.size()==all.size())result.fast.clear();
    return result;
}
const Topology& topology(){
    static const auto detected=read_topology();
    return detected;
}
}
#endif
void prefer_fast_core() noexcept {
    // Asking again on the same thread changes nothing.
    static thread_local bool asked=false;
    if(asked)return;
    asked=true;
#if defined(__APPLE__)
    pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE,0);
#elif defined(_WIN32) && defined(THREAD_POWER_THROTTLING_CURRENT_VERSION)
    // Opt out of power throttling, which would favour the efficient cores.
    // Older systems reject the request and keep their default.
    THREAD_POWER_THROTTLING_STATE state{};
    state.Version=THREAD_POWER_THROTTLING_CURRENT_VERSION;
    state.ControlMask=THREAD_POWER_THROTTLING_EXECUTION_SPEED;
    SetThreadInformation(GetCurrentThread(),ThreadPowerThrottling,&state,sizeof(state));
    // The opt-out alone still leaves a thread of an unfocused window on a
    // slow core. A CPU set is a preference, not a fixed assignment: the
    // system may use other processors when these are taken.
    try {
        const auto& fast=topology().fast;
        if(!fast.empty())SetThreadSelectedCpuSets(GetCurrentThread(),fast.data(),ULONG(fast.size()));
    } catch(...){}
#endif
}

void prepare_frame_worker(unsigned index) noexcept {
#if defined(_WIN32) && defined(THREAD_POWER_THROTTLING_CURRENT_VERSION)
    // Keep latency-sensitive aircraft and packet work near the owner.
    // Leave overflow workers unrestricted so efficient cores can pull
    // independent batches, even on a machine with SMT on its fast cores.
    try {
        const auto& cpu=topology();
        if(!cpu.fast.empty() && index+1>=cpu.performance)return;
    }catch(...){return;}
#else
    (void)index;
#endif
    prefer_fast_core();
}

unsigned frame_worker_count(unsigned actors) noexcept {
    if(const char* value=std::getenv("PAC_FRAME_WORKERS")){
        unsigned count=0;
        const auto end=value+std::string_view(value).size();
        const auto parsed=std::from_chars(value,end,count);
        if(parsed.ec==std::errc{} && parsed.ptr==end && count<=max_frame_workers)return count;
    }
    const unsigned logical=std::thread::hardware_concurrency();
    if(logical<4 || actors<=1)return logical>=4?1:0;
    unsigned cores=logical/2;
#if defined(_WIN32) && defined(THREAD_POWER_THROTTLING_CURRENT_VERSION)
    try {if(topology().physical)cores=topology().physical;}catch(...){}
#endif
    // Idle slots sleep. An ordinary formation wakes at most actors-1;
    // only a large contact batch can occupy the remainder of this pool.
    return std::min(max_frame_workers,std::max(1u,cores-1));
}
} // namespace aircombat
