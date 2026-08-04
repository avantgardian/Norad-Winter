extends NavigationRegion2D

@onready var floor: TileMapLayer = $floor

func create_floor_for_pathing():
	bake_navigation_polygon()
