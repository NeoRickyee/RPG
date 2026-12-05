class_name SimAgent
extends Node
## The node a LimboAI behavior tree runs on for one sim unit: the tree's agent, and the "custom player node" that
## owns its instance (`BehaviorTree.instantiate`, then `BTInstance.update`, as LimboAI's class reference describes).
## The sim is plain objects, so this node only stands for the unit: tasks read `unit` and `world` (`ai/tasks/`), and
## a task that picks an action writes it to the blackboard variable `action`. The tree is ticked once per decision
## and its tasks only answer SUCCESS or FAILURE, so asking again gives the same answer (deciding changes nothing).
## It is its own scene root (`custom_scene_root`), so it runs outside the scene tree, headless; its brain frees it.
## LimboAI's debugger can only show a tree whose node is in the scene tree, so the room view adopts the nodes of
## the enemies it shows (`RoomView`) and the tree is registered while the node is there.

## The blackboard variable a task writes the chosen `Action` to.
const ACTION_VAR: StringName = &"action"

## The view the current decision reads (set only while the tree runs).
var world: WorldView = null
## The unit it stands for, held weakly (the unit owns the brain that owns this node).
var unit: Enemy:
	get:
		return _unit_ref.get_ref() as Enemy
var _unit_ref: WeakRef
var _instance: BTInstance


func _init(p_unit: Enemy, tree: BehaviorTree) -> void:
	name = "SimAgent_%s" % p_unit.id
	_unit_ref = weakref(p_unit)
	var plan: BlackboardPlan = tree.blackboard_plan
	var blackboard: Blackboard = plan.create_blackboard(self) if plan != null else Blackboard.new()
	_instance = tree.instantiate(self, blackboard, self, self) # Its own scene root: it stands alone


## In the scene tree, its tree shows in the LimboAI debugger while the game runs from the editor.
func _notification(what: int) -> void:
	if what == NOTIFICATION_ENTER_TREE:
		_instance.register_with_debugger()
	elif what == NOTIFICATION_EXIT_TREE:
		_instance.unregister_with_debugger()


## Runs the tree once and returns the action it picked (null for none).
func run(p_world: WorldView) -> Action:
	world = p_world
	var blackboard: Blackboard = _instance.get_blackboard()
	blackboard.set_var(ACTION_VAR, null)
	_instance.update(0.0)
	world = null
	return blackboard.get_var(ACTION_VAR, null, false) as Action


## The brain of the unit it stands for.
func brain() -> EnemyBrain:
	return unit.brain as EnemyBrain
