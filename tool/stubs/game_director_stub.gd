extends Node
## Stand-in for the game's GameDirector autoload, registered under the same
## singleton name so every game script that mentions `GameDirector` compiles.
##
## Why this one is stubbed when the other seven autoloads are the real thing:
## the real GameDirector calls _boot() synchronously from _ready(), which
## resolves a seed and enters a world -- forging save data on disk just because
## the tool launched. It can also call get_tree().reload_current_scene(), which
## in this project would tear down the tool UI rather than a game world.
##
## Everything here is inert. The methods exist to satisfy the compiler for
## enemy.gd, player_controller.gd, death_screen.gd, debug_console.gd and
## dust_region.gd -- the tool never drives these paths. If you add a call to a
## new GameDirector method from game code, mirror its signature here or the
## tool stops loading that script.

## Seed the worldgen panel is previewing. The real director derives this from
## WorldState + CharacterState, neither of which is populated in the tool, so
## the panel sets it directly and anything that asks agrees with the preview.
var terrain_seed: int = 0

var pending_death: Variant = null


func current_terrain_seed() -> int:
	return terrain_seed


func enter_world(world_seed: int) -> void:
	terrain_seed = world_seed


func switch_world(world_seed: int) -> void:
	terrain_seed = world_seed


func report_death(_killer_id: StringName, _killer_name: String, _position: Vector3) -> void:
	pass


func confirm_death(_final_note: String = "") -> void:
	pass


func force_death(_killer_id: StringName = &"debug") -> void:
	pass


func claim_victory() -> void:
	pass


func reload_world_scene() -> void:
	pass
