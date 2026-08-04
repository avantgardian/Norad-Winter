extends Node2D
@onready var objects: Node2D = $objects
@onready var navigation_region_2d: NavigationRegion2D = $NavigationRegion2D
@onready var floor_map: TileMapLayer = $NavigationRegion2D/floor
@onready var wall_map: TileMapLayer = $walls
var rooms_data: Dictionary = {}       # room_id -> Array[Vector2i] (all floor tiles in that room)
var connectors_data: Dictionary = {}  # corridor_id -> {"room_a": {id, tile}, "room_b": {id, tile}}

func _ready():
	generate_dungeon()
	pass


func _on_reset_dungeon_pressed() -> void:
	generate_dungeon()
	pass # Replace with function body.

# --- Dungeon generation config ---
@export var room_count_min: int = 4
@export var room_count_max: int = 7

@export var room_min_width: int = 4
@export var room_max_width: int = 8
@export var room_min_height: int = 4
@export var room_max_height: int = 8
@export var room_square_chance: float = 0   # chance a room forces height = width (perfect square) instead of independent w/h  0 min, 1 max

@export var room_irregularity_chance: float = 0  # chance a room gets corner notch(es) carved out (L-shapes etc.) 0 min, 1 max
@export var room_max_notches: int = 4
@export var room_notch_min_size: int = 1
@export var room_notch_max_size: int = 2

@export var corridor_extra_bend_chance: float = 0.3  # chance a corridor gets a Z-shape (2 corners) instead of a simple L
@export var extra_connection_ratio: float = 0.6      # bonus loop corridors, relative to room count
@export var corridor_carve_attempts: int = 6
@export var slot_buffer: int = 6                      # spacing added around the largest possible room when sizing the placement grid

@export var max_generation_attempts: int = 20

const SOURCE_ID := 0
const FLOOR_ATLAS_COORDS := Vector2i(1, 0)
var floor_tiles = [Vector2i(1, 0),Vector2i(2, 0),Vector2i(3, 0),Vector2i(4, 0)]

enum TileType { ROOM, CORRIDOR }

var _grid: Dictionary = {}          # Vector2i -> {type: TileType, id: int}
var _rooms: Array = []              # Array of Rect2i
var _connected_pairs: Dictionary = {}  # "minId_maxId" -> true


func generate_dungeon() -> void:
	var attempt := 0
	while attempt < max_generation_attempts:
		attempt += 1
		objects.clear_objects_scene()
		floor_map.clear()
		_grid.clear()
		_rooms.clear()
		_connected_pairs.clear()
		rooms_data.clear()
		connectors_data.clear()
		_generate_rooms()
		_paint_rooms()
		if _connect_rooms(): #### DUNGEON COMPLETED SUCCESFULLY
			build_walls()
			_print_dungeon_data()
			_generate_stairs()
			navigation_region_2d.create_floor_for_pathing()
			teleport_player_to_start()
			start_moving_player_0()
			return
	push_error("Failed to generate a valid dungeon after %d attempts" % max_generation_attempts)

func start_moving_player_0():
	$"player_group/0".start_moving_to_stairs()

func teleport_player_to_start():
	var player0 = $"player_group/0"
	player0.position = floor_map.map_to_local(Global.starting_pos)

func _generate_stairs():
	### STARTING STAIRS
	var starting_tile = rooms_data[0].pick_random()
	objects.spawn_stair_up(starting_tile)
	Global.starting_pos = starting_tile
	### END STAIRS
	var end_tile = rooms_data[_rooms.size()-1].pick_random()
	objects.spawn_stair_down(end_tile)
	Global.end_pos = end_tile


func _print_dungeon_data() -> void:
	print("=== ROOMS ===")
	for room_id in rooms_data.keys():
		var tiles: Array = rooms_data[room_id]
		print("Room %d (%d tiles): %s" % [room_id, tiles.size(), tiles])

	print("=== CONNECTORS ===")
	for corridor_id in connectors_data.keys():
		var info: Dictionary = connectors_data[corridor_id]
		print("Corridor %d: room %d @ %s <-> room %d @ %s" % [
			corridor_id,
			info.room_a.id, info.room_a.tile,
			info.room_b.id, info.room_b.tile,
		])

func _generate_rooms() -> void:
	var room_count: int = randi_range(room_count_min, room_count_max)
	var slot_cols: int = ceili(sqrt(float(room_count)))
	var slot_rows: int = ceili(float(room_count) / float(slot_cols))
	var slot_size: int = max(room_max_width, room_max_height) + slot_buffer

	var slots := []
	for y in range(slot_rows):
		for x in range(slot_cols):
			slots.append(Vector2i(x, y))
	slots.shuffle()

	for i in range(room_count):
		var w: int = randi_range(room_min_width, room_max_width)
		var h: int
		if randf() < room_square_chance:
			h = w
		else:
			h = randi_range(room_min_height, room_max_height)

		var slot: Vector2i = slots[i]
		var slot_origin := Vector2i(slot.x * slot_size, slot.y * slot_size)
		var max_offset_x: int = max(slot_size - w - 1, 1)
		var max_offset_y: int = max(slot_size - h - 1, 1)
		var ox: int = randi_range(1, max_offset_x)
		var oy: int = randi_range(1, max_offset_y)
		var origin := slot_origin + Vector2i(ox, oy)
		_rooms.append(Rect2i(origin, Vector2i(w, h)))


func _paint_rooms() -> void:
	for id in range(_rooms.size()):
		var room: Rect2i = _rooms[id]
		var notches := _generate_room_notches(room)
		var tiles: Array = []
		for x in range(room.position.x, room.position.x + room.size.x):
			for y in range(room.position.y, room.position.y + room.size.y):
				var pos := Vector2i(x, y)
				if notches.has(pos):
					continue
				_grid[pos] = {"type": TileType.ROOM, "id": id}
				floor_map.set_cell(pos, SOURCE_ID, floor_tiles.pick_random())
				tiles.append(pos)
		rooms_data[id] = tiles


# Randomly carves 1+ square notches out of a room's corners, so not every
# room is a plain rectangle. Connection points are always chosen away from
# corners (see _random_wall_tile), so this never interferes with corridors.
func _generate_room_notches(room: Rect2i) -> Dictionary:
	var notches: Dictionary = {}
	if randf() > room_irregularity_chance:
		return notches

	var corners := [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]
	corners.shuffle()

	var max_notch: int = max(1, min(room.size.x, room.size.y) / 2 - 1)
	var notch_count: int = randi_range(1, room_max_notches)

	for i in range(min(notch_count, corners.size())):
		var corner: Vector2i = corners[i]
		var size: int = randi_range(room_notch_min_size, min(room_notch_max_size, max_notch))
		var start_x: int = room.position.x if corner.x == 0 else room.position.x + room.size.x - size
		var start_y: int = room.position.y if corner.y == 0 else room.position.y + room.size.y - size
		for x in range(start_x, start_x + size):
			for y in range(start_y, start_y + size):
				notches[Vector2i(x, y)] = true

	return notches


func _connect_rooms() -> bool:
	var order := range(_rooms.size())
	order.shuffle()

	var connected: Array = [order[0]]
	var remaining: Array = order.slice(1, order.size())
	var corridor_id := 0
	var safety := 0
	var max_safety := 500

	while remaining.size() > 0 and safety < max_safety:
		safety += 1
		var idx := randi_range(0, remaining.size() - 1)
		var a: int = remaining[idx]

		var candidates: Array = connected.duplicate()
		candidates.shuffle()

		var linked := false
		for b in candidates:
			if _connected_pairs.has(_pair_key(a, b)):
				continue
			if _carve_corridor(a, b, corridor_id):
				_connected_pairs[_pair_key(a, b)] = true
				corridor_id += 1
				connected.append(a)
				remaining.remove_at(idx)
				linked = true
				break

		if not linked:
			remaining.remove_at(idx)
			remaining.append(a)

	if remaining.size() > 0:
		return false

	_add_extra_connections(connected, corridor_id)
	return true


func _add_extra_connections(connected: Array, start_id: int) -> void:
	var corridor_id := start_id
	var extra_tries := int(_rooms.size() * extra_connection_ratio)

	for i in range(extra_tries):
		if connected.size() < 2:
			break
		var a: int = connected[randi_range(0, connected.size() - 1)]
		var b: int = connected[randi_range(0, connected.size() - 1)]
		if a == b:
			continue
		if _connected_pairs.has(_pair_key(a, b)):
			continue
		if _carve_corridor(a, b, corridor_id):
			_connected_pairs[_pair_key(a, b)] = true
			corridor_id += 1


func _carve_corridor(room_a_id: int, room_b_id: int, corridor_id: int) -> bool:
	var room_a: Rect2i = _rooms[room_a_id]
	var room_b: Rect2i = _rooms[room_b_id]

	for attempt in range(corridor_carve_attempts):
		var conn_a := _random_wall_tile(room_a, room_b, room_a_id)
		var conn_b := _random_wall_tile(room_b, room_a, room_b_id)
		if conn_a.is_empty() or conn_b.is_empty():
			continue

		var stub_a: Vector2i = conn_a.tile + conn_a.dir
		var stub_b: Vector2i = conn_b.tile + conn_b.dir

		var path_variants: Array = []
		for horizontal_first in [true, false]:
			path_variants.append(_build_l_path(stub_a, stub_b, horizontal_first))
			if randf() < corridor_extra_bend_chance:
				path_variants.append(_build_z_path(stub_a, stub_b, horizontal_first))
		path_variants.shuffle()

		for path in path_variants:
			if path.is_empty():
				continue
			if _can_place_corridor(path, conn_a.tile, conn_b.tile):
				for tile in path:
					_grid[tile] = {"type": TileType.CORRIDOR, "id": corridor_id}
					floor_map.set_cell(tile, SOURCE_ID, floor_tiles.pick_random())

				connectors_data[corridor_id] = {
					"room_a": {"id": room_a_id, "tile": conn_a.tile},
					"room_b": {"id": room_b_id, "tile": conn_b.tile},
				}
				return true
	return false


# A 3-segment path (extra bend) for corridors that want more "gusto"
# than a plain L. Same overlap/adjacency rules still apply on placement.
func _build_z_path(start: Vector2i, end: Vector2i, horizontal_first: bool) -> Array:
	var path := [start]
	var t: float = randf_range(0.3, 0.7)

	if horizontal_first:
		var mid_x: int = start.x + int(round(float(end.x - start.x) * t))
		var corner1 := Vector2i(mid_x, start.y)
		var corner2 := Vector2i(mid_x, end.y)
		_append_line(path, start, corner1)
		_append_line(path, corner1, corner2)
		_append_line(path, corner2, end)
	else:
		var mid_y: int = start.y + int(round(float(end.y - start.y) * t))
		var corner1 := Vector2i(start.x, mid_y)
		var corner2 := Vector2i(end.x, mid_y)
		_append_line(path, start, corner1)
		_append_line(path, corner1, corner2)
		_append_line(path, corner2, end)

	return path
	
func _pair_key(a: int, b: int) -> String:
	return "%d_%d" % [min(a, b), max(a, b)]

func _random_wall_tile(room: Rect2i, other: Rect2i, room_id: int) -> Dictionary:
	var center: Vector2 = Vector2(room.position) + Vector2(room.size) / 2.0
	var other_center: Vector2 = Vector2(other.position) + Vector2(other.size) / 2.0
	var delta: Vector2 = other_center - center

	var horizontal: bool = abs(delta.x) >= abs(delta.y)
	var dir: Vector2i
	var candidates: Array = []

	if horizontal:
		var x: int
		if delta.x > 0:
			dir = Vector2i(1, 0)
			x = room.position.x + room.size.x - 1
		else:
			dir = Vector2i(-1, 0)
			x = room.position.x
		for y in range(room.position.y + 1, room.position.y + room.size.y - 1):
			var pos := Vector2i(x, y)
			if _is_room_floor(pos, room_id):
				candidates.append(pos)
	else:
		var y: int
		if delta.y > 0:
			dir = Vector2i(0, 1)
			y = room.position.y + room.size.y - 1
		else:
			dir = Vector2i(0, -1)
			y = room.position.y
		for x in range(room.position.x + 1, room.position.x + room.size.x - 1):
			var pos := Vector2i(x, y)
			if _is_room_floor(pos, room_id):
				candidates.append(pos)

	if candidates.is_empty():
		return {}

	return {"tile": candidates[randi_range(0, candidates.size() - 1)], "dir": dir}

func _is_room_floor(pos: Vector2i, room_id: int) -> bool:
	if not _grid.has(pos):
		return false
	var info = _grid[pos]
	return info.type == TileType.ROOM and info.id == room_id

func _build_l_path(start: Vector2i, end: Vector2i, horizontal_first: bool) -> Array:
	var path := [start]
	var corner: Vector2i = Vector2i(end.x, start.y) if horizontal_first else Vector2i(start.x, end.y)
	_append_line(path, start, corner)
	_append_line(path, corner, end)
	return path

func _can_place_corridor(path: Array, conn_a: Vector2i, conn_b: Vector2i) -> bool:
	for tile in path:
		if _grid.has(tile):
			return false
		for n in _neighbors4(tile):
			if not _grid.has(n):
				continue
			var info = _grid[n]
			if info.type == TileType.ROOM:
				if n != conn_a and n != conn_b:
					return false
			elif info.type == TileType.CORRIDOR:
				if not path.has(n):
					return false
	return true

func _neighbors4(pos: Vector2i) -> Array:
	return [
		pos + Vector2i(1, 0),
		pos + Vector2i(-1, 0),
		pos + Vector2i(0, 1),
		pos + Vector2i(0, -1),
	]

func _append_line(path: Array, from: Vector2i, to: Vector2i) -> void:
	var pos := from
	while pos != to:
		pos += Vector2i(sign(to.x - pos.x), sign(to.y - pos.y))
		if not path.has(pos):
			path.append(pos)

const WALL_SOURCE_ID := 0

const WALL_RULES := [
	{
		"atlas": Vector2i(0, 1),
		"checks": [
			{"offset": Vector2i(0, 0), "floor": true},
			{"offset": Vector2i(0, -1), "floor": false},
		],
		"place": Vector2i(0, -1),
	},
	{
		"atlas": Vector2i(1, 1),
		"checks": [
			{"offset": Vector2i(0, 0), "floor": true},
			{"offset": Vector2i(1, 0), "floor": false},
		],
		"place": Vector2i(1, 0),
	},
	{
		"atlas": Vector2i(2, 1),
		"checks": [
			{"offset": Vector2i(0, 0), "floor": true},
			{"offset": Vector2i(-1, 0), "floor": false},
			{"offset": Vector2i(0, 1), "floor": false},
		],
		"place": Vector2i(0, 0),
	},
	{
		"atlas": Vector2i(1, 1),
		"checks": [
			{"offset": Vector2i(0, 0), "floor": true},
			{"offset": Vector2i(-1, 0), "floor": false},
		],
		"place": Vector2i(0, 0),
	},
	{
		"atlas": Vector2i(0, 1),
		"checks": [
			{"offset": Vector2i(0, 0), "floor": true},
			{"offset": Vector2i(0, 1), "floor": false},
		],
		"place": Vector2i(0, 0),
	},
	{
		"atlas": Vector2i(2, 1),
		"checks": [
			{"offset": Vector2i(0, 0), "floor": true},
			{"offset": Vector2i(1, 0), "floor": true},
			{"offset": Vector2i(0, -1), "floor": true},
			{"offset": Vector2i(1, -1), "floor": false},
		],
		"place": Vector2i(1, -1),
	},
]


func build_walls() -> void:
	wall_map.clear()
	var wall_tiles: Dictionary = {}  # pos -> {"atlas": Vector2i, "priority": int}

	for floor_pos in _grid.keys():
		for rule in WALL_RULES:
			var passes := true
			for check in rule.checks:
				var check_pos: Vector2i = floor_pos + check.offset
				var is_floor: bool = _grid.has(check_pos)
				if is_floor != check.floor:
					passes = false
					break

			if not passes:
				continue

			var place_pos: Vector2i = floor_pos + rule.place
			var priority: int = rule.checks.size()

			if not wall_tiles.has(place_pos) or wall_tiles[place_pos].priority <= priority:
				wall_tiles[place_pos] = {"atlas": rule.atlas, "priority": priority}

	for pos in wall_tiles.keys():
		wall_map.set_cell(pos, WALL_SOURCE_ID, wall_tiles[pos].atlas)
