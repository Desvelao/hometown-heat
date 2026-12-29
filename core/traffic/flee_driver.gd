class_name FleeDriver
extends AiDriver
## A runner: drives the road network like AiDriver, but at each junction takes the way that leads farthest
## from `threat`.

var threat := Vector2.ZERO


## The lane of `options` whose far end is farthest from `from`, -1 when there is none. Pure.
static func away_lane(p_graph: RoadGraph, options: Array, from: Vector2) -> int:
	var best := -1
	var best_d := -1.0
	for l in options:
		var p := p_graph.path(l, 0.0)
		var d: float = (RoadGraph.sample(p, RoadGraph.length(p))[0] as Vector2).distance_squared_to(from)
		if d > best_d:
			best = l
			best_d = d
	return best


func _set_lane(l: int) -> void:
	super(l)
	_next = away_lane(graph, graph.next_lanes(l), threat)


## Call when the threat has moved: the choice at the next junction follows it.
func look_back(from: Vector2) -> void:
	threat = from
	_next = away_lane(graph, graph.next_lanes(lane), threat)
