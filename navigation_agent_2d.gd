extends NavigationAgent2D
@onready var floor_node: TileMapLayer = $"../../../NavigationRegion2D/floor"
@export var speed := 100.0
@onready var body: CharacterBody2D = get_parent()

func move_to(tile: Vector2i):
	target_position = floor_node.to_global(tile)
	

func _physics_process(_delta):
	if is_navigation_finished():
		body.velocity = Vector2.ZERO
		body.move_and_slide()
		return
	var next := get_next_path_position()
	body.velocity = body.global_position.direction_to(next) * speed
	body.move_and_slide()
