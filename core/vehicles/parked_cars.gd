class_name ParkedCars
extends Node3D
## Parked cars that come and go with the city chunks (Parking picks the spots). A car the player takes
## leaves its chunk's group and is never freed by streaming.

const SKIP := ["bus", "police", "ambulance", "firetruck", "truck", "tow"] ## not left parked on a street

var vehicles: Array[VehicleDef] = []
var amount := "normal" ## setting `vehicle_amount` (Parking.LEVELS)
var _by_chunk := {} ## chunk id -> Array[Car]
var _chunks := {} ## chunk id -> the loaded chunk's data
var _claimed: Array[Car] = [] ## taken by the player: kept (and enterable) wherever they are left


func attach(streamer: CityStreamer) -> void:
	streamer.chunk_built.connect(_on_built)
	streamer.chunk_freed.connect(_on_freed)


## Changes how many cars are parked, in the loaded chunks at once. Cars the player took stay.
func set_amount(value: String) -> void:
	if value == amount:
		return
	amount = value
	for id in _chunks:
		for car in _by_chunk.get(id, []):
			remove_child(car) # frees its name for the new one
			car.queue_free()
		_fill(id)


## A two-wheeler still parked at the kerb of a narrow street: traffic drives past it.
func is_tucked_away(car: Car) -> bool:
	return car.has_meta("narrow") and is_parked(car)


func count() -> int:
	var n := 0
	for cars in _by_chunk.values():
		n += cars.size()
	return n


func all_cars() -> Array[Car]:
	var out: Array[Car] = []
	for c in _claimed:
		if is_instance_valid(c):
			out.append(c)
	for cars in _by_chunk.values():
		for c in cars:
			if is_instance_valid(c):
				out.append(c)
	return out


## Still one of the street's parked cars (not taken by the player, not added from outside).
func is_parked(car: Car) -> bool:
	return car.has_meta("parked") # a flag, not a search: traffic asks for every parked car every frame


## A car leaves the world (stored in a garage): drop it from every list.
func forget(car: Car) -> void:
	car.remove_meta("parked")
	_claimed.erase(car)
	for id in _by_chunk:
		_by_chunk[id].erase(car)


## Takes a car out of streaming (the player drives it away).
func claim(car: Car) -> void:
	for id in _by_chunk:
		if _by_chunk[id].has(car):
			_by_chunk[id].erase(car)
			_claimed.append(car)
			car.remove_meta("parked")


## A car added from outside (taken out of the garage): kept like a taken car.
func claim_new(car: Car) -> void:
	if not _claimed.has(car):
		_claimed.append(car)


func clear() -> void:
	for id in _by_chunk.keys():
		_on_freed(id)


func _on_built(id: String, chunk: Dictionary) -> void:
	_chunks[id] = chunk
	_fill(id)


func _fill(id: String) -> void:
	var pool := vehicles.filter(func(v): return not v.id in SKIP)
	if pool.is_empty():
		return
	var two_wheelers := pool.filter(func(v): return v.two_wheeler())
	var cars: Array[Car] = []
	for s in Parking.spots(_chunks[id], id, -1, amount):
		var from: Array = two_wheelers if s["narrow"] else pool
		if from.is_empty() or _claimed_at(s["position"]):
			continue
		var key := "Parked_%s_%d" % [id, cars.size()]
		var car := Car.new()
		car.name = key
		car.set_meta("parked", true)
		if s["narrow"]:
			car.set_meta("narrow", true)
		add_child(car)
		car.configure(from[rand_from_seed(hash(key))[0] % from.size()])
		car.place(s["position"], s["heading"])
		cars.append(car)
	_by_chunk[id] = cars


## A car the player took stands there.
func _claimed_at(at: Vector3) -> bool:
	return _claimed.any(func(c): return is_instance_valid(c) and Vector2(c.position.x - at.x, c.position.z - at.z).length() < 3.0)


func _on_freed(id: String) -> void:
	for car in _by_chunk.get(id, []):
		car.queue_free()
	_by_chunk.erase(id)
	_chunks.erase(id)
