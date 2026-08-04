extends Node2D
@onready var floor_map: TileMapLayer = $"../NavigationRegion2D/floor"
@onready var y_sort_root: Node2D = $"." 

func spawn_stair_up(tile_pos: Vector2i) -> Sprite2D:
	var sprite := Sprite2D.new()
	sprite.texture = load("res://assets/objects/stair_up.png")
	y_sort_root.add_child(sprite)
	sprite.global_position = floor_map.to_global(floor_map.map_to_local(tile_pos))
	return sprite

func spawn_stair_down(tile_pos: Vector2i) -> Sprite2D:
	var sprite := Sprite2D.new()
	sprite.texture = load("res://assets/objects/stair_down.png")
	y_sort_root.add_child(sprite)
	sprite.global_position = floor_map.to_global(floor_map.map_to_local(tile_pos))
	return sprite

func clear_objects_scene():
	for child in get_children():
		child.queue_free()
	pass
