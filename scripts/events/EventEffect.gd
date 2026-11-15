@tool
class_name EventEffect
extends Resource
## One change an event makes after its presentation (`GameEvent.effects`), through the same functions gameplay
## uses, so the mana and Peak rules always hold. A new kind is a new script in `effects/` that overrides `apply`.


func apply(_ctx: GameEvent.Context) -> void:
	pass
