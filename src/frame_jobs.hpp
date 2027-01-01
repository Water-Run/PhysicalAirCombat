// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <aircombat/flight.hpp>
#include <algorithm>
#include <array>
#include <atomic>
#include <condition_variable>
#include <exception>
#include <memory>
#include <mutex>
#include <thread>
#include <system_error>

namespace aircombat {
// The picture waits for the calling thread. Ask the system for a fast core,
// on processors that have two kinds. Cheap to call again.
void prefer_fast_core() noexcept;
unsigned frame_worker_count(unsigned actors) noexcept;
void prepare_frame_worker(unsigned index) noexcept;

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
        bool stop=false,running=false;
        std::exception_ptr error;
        std::thread thread;
        void start(unsigned index){
            thread=std::thread([this,index]{
                prepare_frame_worker(index);
                std::unique_lock lock(mutex);
                for(;;){
                    signal.wait(lock,[this]{return job || stop;});
                    if(stop)return;
                    running=true;
                    lock.unlock();
                    try {invoke(job,index);}
                    catch(...){error=std::current_exception();}
                    lock.lock();
                    running=false;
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
        std::exception_ptr wait(bool drained){
            std::unique_lock lock(mutex);
            // The owner has already claimed the last dynamic index.
            // A worker that has not left its wait cannot contribute. Drop
            // only its wake-up, not a running job or a fixed-lane task.
            if(drained && !running)job=nullptr;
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
    // The last of the Lanes jobs always runs on the calling thread. This also
    // supports single-threaded hosts and thread creation failure without
    // dropping data.
    template<unsigned Lanes,class Job> void run(Job fn){dispatch(std::min(workers,Lanes-1),Lanes-1,fn);}
    // Whoever is free takes the next index, so that a slow core or one costly
    // aircraft does not hold up a fixed share of the others.
    template<class Job> void for_each(unsigned count,Job fn){
        if(count==0)return;
        const unsigned active=std::min(workers,count-1);
        std::atomic<unsigned> next{0};
        auto loop=[&](unsigned){
            for(unsigned i;(i=next.fetch_add(1,std::memory_order_relaxed))<count;)fn(i);
        };
        dispatch(active,active,loop,true);
    }
private:
    template<class Job> void dispatch(unsigned active,unsigned last,Job& fn,bool dynamic=false){
        // Reused workers may have served another session or another
        // subdivision. Copy the actual interval, not just 1 / rate.
        auto worker=[&fn,rate=physics_hz,interval=fixed_dt](unsigned index){
            physics_hz=rate;
            fixed_dt=interval;
            fn(index);
        };
        for(unsigned i=0;i<active;++i)slots[i].post(worker);
        std::exception_ptr failure;
        try {for(unsigned i=active;i<=last;++i)fn(i);}
        catch(...){failure=std::current_exception();}
        for(unsigned i=0;i<active;++i){
            auto e=slots[i].wait(dynamic && !failure);
            if(e && !failure)failure=e;
        }
        if(failure)std::rethrow_exception(failure);
    }
};

} // namespace aircombat
