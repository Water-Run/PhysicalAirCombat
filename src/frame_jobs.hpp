// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <algorithm>
#include <array>
#include <condition_variable>
#include <exception>
#include <memory>
#include <mutex>
#include <thread>
#include <system_error>

namespace aircombat {
// A batch borrows the session until every callback has joined. Jobs
// either read snapshots or own disjoint aircraft. Never advance clocks
// or publish events on a worker.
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
    template<class Job> void run(Job fn){dispatch(workers,Count,fn);}
    template<class Job> void for_each(unsigned count,Job fn){
        if(count==0)return;
        const unsigned active=std::min(workers,count-1);
        auto loop=[&](unsigned lane){
            for(unsigned i=lane;i<count;i+=active+1)fn(i);
        };
        dispatch(active,active,loop);
    }
private:
    template<class Job> void dispatch(unsigned active,unsigned last,Job& fn){
        for(unsigned i=0;i<active;++i)slots[i].post(fn);
        std::exception_ptr failure;
        try {for(unsigned i=active;i<=last;++i)fn(i);}
        catch(...){failure=std::current_exception();}
        for(unsigned i=0;i<active;++i){
            auto e=slots[i].wait();
            if(e && !failure)failure=e;
        }
        if(failure)std::rethrow_exception(failure);
    }
};
using FrameWorkers=FrameJobs<3>;

} // namespace aircombat
