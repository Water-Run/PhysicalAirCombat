# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Reads and unpacks the pages of a streamed layer on worker threads. Opening
## or reading a file that is not in the disk cache suspends the caller for
## several milliseconds, so the scene thread only asks for pages and places
## the finished ones. A job is a static function with bound values. It opens
## its own files and touches no node.
var lanes:=2
## Short jobs of a layer that covers the whole view run ahead of the long ones.
## They share the pool with the frame itself, so such a reader stays narrow.
var urgent:=false
var jobs:Array=[]
## Without spare cores a page is read when it is asked for.
var threaded:=OS.get_processor_count()>=4 and not OS.has_feature("web")

func _init(count:=2,first:=false)->void:
    lanes=count
    urgent=first

func full()->bool:return jobs.size()>=lanes

func holds(key:Variant)->bool:
    for job in jobs:
        if job[0]==key:return true
    return false

func ask(key:Variant,work:Callable)->void:
    var slot:=[null]
    var id:=-1
    if threaded:id=WorkerThreadPool.add_task(func()->void:slot[0]=work.call(),urgent,"Scenery page")
    if id<0:slot[0]=work.call()
    jobs.append([key,slot,id])

## Up to `limit` finished pages as [key, result], in the order of the requests.
func collect(limit:int)->Array:
    var out:=[]
    var i:=0
    while i<jobs.size() and out.size()<limit:
        var job:Array=jobs[i]
        if job[2]>=0:
            if not WorkerThreadPool.is_task_completed(job[2]):
                i+=1
                continue
            WorkerThreadPool.wait_for_task_completion(job[2])
        jobs.remove_at(i)
        out.append([job[0],job[1][0]])
    return out

func close()->void:
    for job in jobs:
        if job[2]>=0:WorkerThreadPool.wait_for_task_completion(job[2])
    jobs.clear()
