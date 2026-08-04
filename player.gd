extends CharacterBody2D

@onready var navigator := $NavigationAgent2D


func _physics_process(delta: float) -> void:
	start_moving()

func start_moving():
	navigator.move_to(Global.end_pos)
	pass
