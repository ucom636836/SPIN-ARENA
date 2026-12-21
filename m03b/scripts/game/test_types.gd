extends SceneTree

func _initialize():
    call_deferred("run")

func run():
    var game = load("res://scenes/game/battle.tscn").instantiate()
    root.add_child(game)
    await process_frame
    assert(game.player.mass_model == "uniform")
    press(game, KEY_Q)
    press(game, KEY_E)
    press(game, KEY_E)
    assert(is_equal_approx(game.player.center_of_mass.y, 0.01418))
    assert(is_equal_approx(game.cpu.center_of_mass.y, 0.02058))
    assert(game.cpu.inertia_valid and game.player.inertia_valid)
    press(game, KEY_SPACE)
    press(game, KEY_Q)
    assert(game.player_type == 1)
    press(game, KEY_SPACE, false)
    press(game, KEY_E)
    assert(game.cpu_type == 2)
    await physics_frame
    press(game, KEY_R)
    assert(is_equal_approx(game.player.center_of_mass.y, 0.01418))
    assert(is_equal_approx(game.cpu.center_of_mass.y, 0.02058))
    press(game, KEY_E)
    assert(game.cpu.mass_model == "uniform")
    print("INPUT PASS")
    quit()

func press(game, code, down = true):
    var event := InputEventKey.new()
    event.keycode = code
    event.pressed = down
    game._unhandled_input(event)
