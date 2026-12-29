// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <array>
#include <condition_variable>
#include <exception>
#include <memory>
#include <mutex>
#include <thread>
#include <system_error>

namespace aircombat {
// A frame borrows the world for read-only work. Jobs are launched together
// and joined before the next step, so no pending callback can refer to an
// old session, an old airframe or an expired stack frame.
template<unsigned Count>
class FrameJobs {
    struct Slot {
        std::mutex mutex;
        std::condition_variable signal;
        void* job=nullptr;
        void (*invoke)(void*,unsigned)=nullptr;
        bool stop=false;
        std::exception_ptr error;
        std::thread thread;
        void start(unsigned index){
            thread=std::thread([this,index]{
                std::unique_lock lock(mutex);
                for(;;){
                    signal.wait(lock,[this]{return job || stop;});
                    if(stop)return;
                    lock.unlock();
                    try {invoke(job,index);}
                    catch(...){error=std::current_exception();}
                    lock.lock();
                    job=nullptr;
                    signal.notify_one();
                }
            });
        }
        template<class Job> void post(Job& fn){
            std::lock_guard lock(mutex);
            error={};
            invoke=[](void* ptr,unsigned i){(*static_cast<Job*>(ptr))(i);};
            job=&fn;
            signal.notify_one();
        }
        std::exception_ptr wait(){
            std::unique_lock lock(mutex);
            signal.wait(lock,[this]{return !job;});
            return error;
        }
        ~Slot(){
            if(!thread.joinable())return;
            {
                std::lock_guard lock(mutex);
                stop=true;
            }
            signal.notify_one();
            thread.join();
        }
    };
    std::array<Slot,Count> slots;
    unsigned workers=0;
public:
    explicit FrameJobs(unsigned requested){
#if !defined(__EMSCRIPTEN__)
        for(;workers<requested && workers<Count;++workers){
            try {slots[workers].start(workers);}
            catch(const std::system_error&){break;}
        }
#else
        (void)requested;
#endif
    }
    unsigned size()const{return workers;}
    // Job Count always runs on the calling thread. This also supports
    // single-threaded hosts and thread creation failure without dropping data.
    template<class Job> void run(Job fn){
        for(unsigned i=0;i<workers;++i)slots[i].post(fn);
        std::exception_ptr failure;
        try {for(unsigned i=workers;i<=Count;++i)fn(i);}
        catch(...){failure=std::current_exception();}
        for(unsigned i=0;i<workers;++i){
            auto e=slots[i].wait();
            if(e && !failure)failure=e;
        }
        if(failure)std::rethrow_exception(failure);
    }
};
using FrameWorkers=FrameJobs<3>;

} // namespace aircombat
