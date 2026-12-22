class_name UnitAI
extends RefCounted

## Simple greedy unit AI: attack when adjacent, otherwise march toward
## the nearest enemy unit or city. Runs one full turn for a faction.

const MAX_SEARCH_DEPTH := 30


static func take_turn(faction: Faction) -> void:
	_choose_production(faction)
	var acting: Array[Unit] = []
	for u in GameState.units:
		if u.owner == faction:
			acting.append(u)
	for u in acting:
		if not GameState.units.has(u):  # may have been destroyed by a friend
			continue
		_act(u)


static func _act(u: Unit) -> void:
	while true:
		if _try_attack(u):
			return
		var target := _nearest_threat(u)
		if target == Vector2i.MAX:
			return
		var step := _best_step_toward(u, target)
		if step == Vector2i.MAX:
			return
		var before := u.position
		GameState.move_unit(u, step)
		if u.position == before:  # defensive: move no-oped (blocked/not ours)
			return


## Build cavalry while scarce (fewer than 2 in the whole army), else warriors.
static func _choose_production(faction: Faction) -> void:
	var own := 0
	var cavalry := 0
	for u in GameState.units:
		if u.owner == faction:
			own += 1
			if u.type == Unit.Type.CAVALRY:
				cavalry += 1
	for c in GameState.cities:
		if c.owner != faction:
			continue
		c.production_target = Unit.Type.CAVALRY if (own >= 2 and cavalry < 2) \
			else Unit.Type.WARRIOR


## Attack the weakest adjacent enemy if one exists.
static func _try_attack(u: Unit) -> bool:
	var weakest: Unit = null
	for d in HexMath.NEIGHBORS:
		var t: Unit = GameState.unit_at(u.position + d)
		if t == null or t.owner == u.owner:
			continue
		if weakest == null or t.effective_defense() < weakest.effective_defense():
			weakest = t
	if weakest == null:
		return false
	GameState.attack(u, weakest)
	return true


## Nearest enemy unit or city hex, or INVALID if none.
static func _nearest_threat(u: Unit) -> Vector2i:
	var best := Vector2i.MAX
	var best_dist := 99999
	for t in GameState.units:
		if t.owner == u.owner:
			continue
		var d := HexMath.axial_distance(u.position, t.position)
		if d < best_dist:
			best_dist = d
			best = t.position
	for c in GameState.cities:
		if c.owner == u.owner:
			continue
		var d := HexMath.axial_distance(u.position, c.position)
		if d < best_dist:
			best_dist = d
			best = c.position
	return best


## Pick the passable neighbor hex that gets closest to the target while
## staying within remaining movement. Returns INVALID if nothing is usable.
static func _best_step_toward(u: Unit, target: Vector2i) -> Vector2i:
	var best := Vector2i.MAX
	var best_dist := HexMath.axial_distance(u.position, target)
	if u.movement_points < 1:
		return Vector2i.MAX
	for d in HexMath.NEIGHBORS:
		var next := u.position + d
		if not _passable(next) or not _free(next, u):
			continue
		var dist := HexMath.axial_distance(next, target)
		if dist < best_dist:
			best_dist = dist
			best = next
	return best


static func _passable(pos: Vector2i) -> bool:
	return GameState.map == null or GameState.map.is_passable(pos)


static func _free(pos: Vector2i, u: Unit) -> bool:
	var occ := GameState.unit_at(pos)
	return occ == null or occ == u
