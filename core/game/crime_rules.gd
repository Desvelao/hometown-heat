class_name CrimeRules
extends RefCounted
## Which crime hurting a person is, the same for every way of doing it (shots, punches, toys, blasts). Pure.


## "" when it is none: nobody was hurt (`soft`), or they are an `enemy` of the moment (a mission's thug, a street
## event's hostile). `officer`: a police officer.
static func for_person(officer: bool, enemy: bool, soft: bool) -> String:
	if soft or enemy:
		return ""
	return "hurt_police" if officer else "hit_pedestrian"
