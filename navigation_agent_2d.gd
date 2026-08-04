extends NavigationAgent2D
@onready var floor_node: TileMapLayer = $"../../../NavigationRegion2D/floor"


@export var speed := 200.0

@onready var body: CharacterBody2D = get_parent()

func move_to(target: Vector2):
	print(target)
	var next_target = floor_node.map_to_local(target)
	print(next_target)
	target_position = next_target

func _physics_process(_delta):
	if is_navigation_finished():
		body.velocity = Vector2.ZERO
		body.move_and_slide()
		return
	var next := get_next_path_position()
	body.velocity = body.global_position.direction_to(next) * speed
	body.move_and_slide()
