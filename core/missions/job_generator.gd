class_name JobGenerator
extends RefCounted
## Side jobs made up from a pack's `job_templates`: a mission whose numbers given as [min, max] are rolled
## each time. Places given as road points are already different every time. Pure: pass the generator in.

const MONEY_STEP := 50 ## rolled money is a multiple of this


static func make(template: Dictionary, rng: RandomNumberGenerator, n: int) -> Dictionary:
	var job: Dictionary = _roll(template.duplicate(true), rng, "")
	job["id"] = "gen_%s_%d" % [template.get("id", "job"), n]
	job["giver"] = "phone"
	job["repeat"] = true
	job["generated"] = true
	return job


static func _roll(v: Variant, rng: RandomNumberGenerator, key: String) -> Variant:
	if typeof(v) == TYPE_DICTIONARY:
		for k in v:
			v[k] = _roll(v[k], rng, str(k))
		return v
	if typeof(v) != TYPE_ARRAY:
		return v
	if v.size() == 2 and v.all(func(x): return typeof(x) in [TYPE_INT, TYPE_FLOAT]):
		var step := MONEY_STEP if key in ["money", "bonus_money"] else 1
		return rng.randi_range(int(v[0]) / step, int(v[1]) / step) * step
	return v.map(func(x): return _roll(x, rng, key))
