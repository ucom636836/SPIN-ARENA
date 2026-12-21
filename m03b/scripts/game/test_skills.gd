extends SceneTree

func _initialize() -> void:
    run.call_deferred()

func press(game, code: Key) -> void:
    var event := InputEventKey.new()
    event.keycode = code
    event.pressed = true
    game._unhandled_input(event)

func run() -> void:
    var game = load("res://scenes/game/battle.tscn").instantiate()
    root.size = Vector2i(960, 540)
    root.add_child(game)
    await process_frame
    game.local_duel = true
    for role in 4:
        game._new_battle()
        assert(game.skill_art.is_empty() and game.skills.energy == [50.0, 50.0])
        game._select_type(game.player, role)
        press(game, KEY_Z)
        press(game, KEY_O)
        press(game, KEY_O)
        assert(game.skills.armed == [true, false])
        game.skills.tick(game, 0.1, 0.1, true)
        game.skills.tick(game, 0.11, 0.01, true)
        assert(game.skills.energy[0] < 81)
        press(game, KEY_O)
        game._launch()
        game.skills.energy.fill(100.0)
        for frame in 4:
            await process_frame
        assert(game.skills.used == [true, true])
        assert(game.skill_art.size() == 2 and game.skill_art[0].kind == role)
        assert(game.audio.clips.has(game.skills.CUES[role]))
        assert(game.player.linear_velocity.is_finite())
        press(game, KEY_Z)
        assert(game.skills.energy[0] == 0)
    game._new_battle()
    game.local_duel = false
    game.skills.tick(game, 1.0, 1.0, false)
    assert(game.skills.used == [false, true])
    print("SKILLS PASS")
    quit()
