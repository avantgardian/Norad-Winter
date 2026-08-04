extends CharacterBody2D
@onready var floor_map: TileMapLayer = $"../../NavigationRegion2D/floor"
@onready var navigator := $NavigationAgent2D



func start_moving_to_stairs():
	navigator.move_to(floor_map.map_to_local(Global.end_pos))
	pass
