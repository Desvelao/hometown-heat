class_name Warmup
extends RefCounted
## Makes things on a worker thread ahead of their first use (synthesized sounds), one after another, so playing
## them does not stall a frame. The jobs must be pure: they touch no node and no shared state.

var _lock := Mutex.new()
var _jobs := {} ## id -> Callable still to run
var _made := {} ## id -> result, until taken
var _task := -1
var _stop := false


func start(jobs: Dictionary) -> void:
	stop()
	_stop = false
	_jobs = jobs.duplicate()
	if not _jobs.is_empty():
		_task = WorkerThreadPool.add_task(_run, false, "warm up sounds")


## Still on its way: ask again later to avoid making it here.
func pending(id: String) -> bool:
	_lock.lock()
	var out := _jobs.has(id)
	_lock.unlock()
	return out


## The result for `id`, handed over once; null when it is not ready (or was never asked for). The caller then
## makes it itself, and the worker skips it.
func take(id: String) -> Variant:
	_lock.lock()
	var out: Variant = _made.get(id)
	_made.erase(id)
	_jobs.erase(id)
	_lock.unlock()
	return out


## Drops what is left and waits for the job in hand.
func stop() -> void:
	if _task < 0:
		return
	_lock.lock()
	_stop = true
	_lock.unlock()
	WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1


func _run() -> void:
	while true:
		_lock.lock()
		if _stop or _jobs.is_empty():
			_lock.unlock()
			return
		var id: String = _jobs.keys()[0]
		var job: Callable = _jobs[id]
		_lock.unlock()
		var result: Variant = job.call()
		_lock.lock()
		if _jobs.erase(id): # not taken meanwhile
			_made[id] = result
		_lock.unlock()
