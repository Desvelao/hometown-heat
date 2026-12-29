class_name ParentGate
extends RefCounted
## The parent PIN in front of anything that makes the game more mature (ContentRules), kept in the settings
## (`parent_code`). Restricting the game needs a PIN first (it is chosen then); making it gentler never asks for it.
## Pure (no nodes): the settings menu shows the keypad and asks this.

const CODE_LENGTH := 4
const FREE_TRIES := 3 ## wrong PINs before the keypad starts to wait
const WAIT := 30.0 ## seconds after the first wrong one too many; doubles each time
const WAIT_MAX := 900.0

var code := ""


func _init(p_code: String = "") -> void:
	code = p_code


static func from_settings(s: GameSettings) -> ParentGate:
	return ParentGate.new(str(s.get_value("parent_code")))


## Moving from toggle values `from` to `to` needs the PIN when anything gets more mature.
static func needed(from: Dictionary, to: Dictionary) -> bool:
	return ContentRules.more_mature(from, to)


## Toggle values `to` hold anything back from the full game (so a PIN must exist before they apply).
static func restricts(to: Dictionary) -> bool:
	return ContentRules.more_mature(to, ContentRules.preset("full"))


static func valid_code(c: String) -> bool:
	return c.length() == CODE_LENGTH and c.is_valid_int() and not c.begins_with("-") and not c.begins_with("+")


func has_code() -> bool:
	return code != ""


## Seconds the keypad stays shut after `fails` wrong PINs in a row. Pure.
static func wait_after(fails: int) -> float:
	return 0.0 if fails < FREE_TRIES else minf(WAIT_MAX, WAIT * pow(2.0, fails - FREE_TRIES))


## Seconds still to wait at time `now` (unix). Kept in the settings, so restarting the game does not skip it.
static func locked_for(s: GameSettings, now: float) -> float:
	# Capped: a clock that was moved back must not lock the parent out for longer than the longest wait.
	return clampf(float(s.get_value("parent_locked_until")) - now, 0.0, WAIT_MAX)


static func note_wrong(s: GameSettings, now: float) -> void:
	var fails := int(s.get_value("parent_fails")) + 1
	s.set_value("parent_fails", fails)
	s.set_value("parent_locked_until", now + wait_after(fails))
	s.save()


static func note_right(s: GameSettings) -> void:
	s.set_value("parent_fails", 0)
	s.set_value("parent_locked_until", 0.0)
	s.save()


## Whether `entered` is the PIN (never true while no PIN is set).
func opens(entered: String) -> bool:
	return has_code() and entered == code
