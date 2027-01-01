# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## A chart can disappear while another view still needs the same file.
## Jobs belong to the scene tree. Readers own their buffers until joined,
## then the main thread publishes the finished layer once for all views.
static var jobs:Dictionary={}

static func pending(path:String)->bool:
    return jobs.has(path)

static func request(path:String,read:Callable,publish:Callable)->void:
    if jobs.has(path):return
    var tree:=Engine.get_main_loop() as SceneTree
    if jobs.is_empty():
        tree.process_frame.connect(_poll)
        if not tree.root.tree_exiting.is_connected(_finish):
            tree.root.tree_exiting.connect(_finish)
    var id:=WorkerThreadPool.add_task(read,false,"Chart "+path.get_file())
    jobs[path]=[id,publish]

static func join(path:String)->void:
    if not jobs.has(path):return
    var job:Array=jobs[path]
    WorkerThreadPool.wait_for_task_completion(job[0])
    jobs.erase(path)
    if jobs.is_empty():
        var tree:=Engine.get_main_loop() as SceneTree
        tree.process_frame.disconnect(_poll)
    job[1].call()

static func _poll()->void:
    for path:String in jobs.keys():
        if WorkerThreadPool.is_task_completed(jobs[path][0]):join(path)

static func _finish()->void:
    for path:String in jobs.keys():join(path)
