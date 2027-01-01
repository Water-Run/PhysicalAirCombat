# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Solves recorded physics steps on a thread of its own while the main thread
## submits the picture and waits for the display. No script runs on the main
## thread in that span, so nothing else can reach the simulator meanwhile.
## The steps, their inputs and their order are the same as without it.
const PLAIN:='{"op":"frame","steps":1,"archive":true,"packedDebris":true}'
var thread:=Thread.new()
var wake:=Semaphore.new()
var finished:=Semaphore.new()
var out:=false
var stopping:=false
var simulator:RefCounted
var requests:Array[Dictionary]=[]
var samples:Array[Array]=[]
var elapsed_us:=0

static func request(motion:Dictionary,buttons:Array)->Dictionary:
    var result:={"op":"frame","steps":1,"archive":true,"packedDebris":true}
    result.merge(motion)
    if not buttons.is_empty():result.buttons=buttons
    return result

# One step. The row holds the packet, the member table, skin, debris, burn
# sites, the request and the decoded packet.
static func solve(sim:RefCounted,req:Dictionary)->Array:
    var sample:Array=sim.recorded_frame(PLAIN if req.size()==4 else JSON.stringify(req,"",false,true))
    sample.append(req)
    sample.append(null)
    return sample

# Decoder tasks own no simulator or rendering objects.
static func decode(sample:Array)->void:
    sample[6]=JSON.parse_string(sample[0])

func start()->bool:
    if thread.is_started():return true
    stopping=false
    # The next picture waits for this thread. Streaming tasks may go to the
    # slower cores, this one should not.
    return thread.start(_loop,Thread.PRIORITY_HIGH)==OK

func launch(sim:RefCounted,list:Array[Dictionary])->bool:
    if out or list.is_empty() or not start():return false
    simulator=sim
    requests=list
    samples=[]
    out=true
    wake.post()
    return true

func collect()->Array[Array]:
    if not out:return []
    finished.wait()
    out=false
    simulator=null
    return samples

func close()->void:
    collect()
    if not thread.is_started():return
    stopping=true
    wake.post()
    thread.wait_to_finish()

func _loop()->void:
    while true:
        wake.wait()
        if stopping:return
        var began:=Time.get_ticks_usec()
        var tasks:=PackedInt64Array()
        for req in requests:
            var sample:=solve(simulator,req)
            samples.append(sample)
            # An empty member table is an error reply. Leave the rest undone.
            if sample[1].is_empty() or samples.size()==requests.size():break
            tasks.append(WorkerThreadPool.add_task(decode.bind(sample),true,"Flight readout"))
        decode(samples.back())
        for task in tasks:WorkerThreadPool.wait_for_task_completion(task)
        # The caller cannot publish these steps until decoding has joined.
        elapsed_us=Time.get_ticks_usec()-began
        finished.post()
