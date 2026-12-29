class_name Dialogue
extends RefCounted
## Conversations as data: nodes of lines and choices; a choice shows
## only if its conditions hold and runs its effects. Pure: the UI shows, this decides.
##   conditions: {"done": [ids], "not_done": [ids], "respect_at_least": {crew: n}, "any_respect_at_least": n,
##                "money_at_least": n}
##   effects:    {"start_mission": id}, {"money": n}, {"respect": {crew: n}}, {"mark_done": id}, {"end": true}


static func check(cond: Dictionary, progress: Progress) -> bool:
	for id in cond.get("done", []):
		if not progress.is_done(str(id)):
			return false
	for id in cond.get("not_done", []):
		if progress.is_done(str(id)):
			return false
	for crew in cond.get("respect_at_least", {}):
		if progress.respect_of(crew) < int(cond["respect_at_least"][crew]):
			return false
	if cond.has("any_respect_at_least"):
		var best := -999999
		for crew in progress.respect:
			best = maxi(best, int(progress.respect[crew]))
		if best < int(cond["any_respect_at_least"]):
			return false
	if progress.money < int(cond.get("money_at_least", 0)):
		return false
	return true


## Choices of a node the player may pick now, as [{index, text}].
static func choices(conv: Dictionary, node_id: String, progress: Progress) -> Array:
	var out := []
	var list: Array = conv["nodes"][node_id].get("choices", [])
	for i in list.size():
		if check(list[i].get("if", {}), progress):
			out.append({"index": i, "text": str(list[i]["text"])})
	return out


## Applies a choice's money / respect / mark_done effects to `progress`.
## Returns {next: node id or "", end: bool, start_mission: id or ""}.
static func pick(conv: Dictionary, node_id: String, index: int, progress: Progress) -> Dictionary:
	var choice: Dictionary = conv["nodes"][node_id]["choices"][index]
	var out := {"next": str(choice.get("next", "")), "end": false, "start_mission": ""}
	for e in choice.get("do", []):
		if e.has("money"):
			progress.add_money(int(e["money"]))
		if e.has("respect"):
			for crew in e["respect"]:
				progress.add_respect(crew, int(e["respect"][crew]))
		if e.has("mark_done"):
			progress.mark_done(str(e["mark_done"]))
		if e.has("start_mission"):
			out["start_mission"] = str(e["start_mission"])
		if e.get("end", false):
			out["end"] = true
	if out["next"] == "":
		out["end"] = true
	return out


## True if the conversation has anything to offer beyond leaving (a giver "rings" or shows "!"). Choices
## marked "chat" are small talk and do not count.
static func has_offer(conv: Dictionary, progress: Progress) -> bool:
	for c in choices(conv, "start", progress):
		var choice: Dictionary = conv["nodes"]["start"]["choices"][c["index"]]
		if choice.has("next") and not choice.get("chat", false):
			return true
	return false
