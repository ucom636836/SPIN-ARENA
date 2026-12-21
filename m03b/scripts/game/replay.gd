extends Node3D

# Only visual nodes are copied. The live bodies, solver and score stay paused.
const ANGLES := ["斜視", "俯視", "側視", "追蹤"]
var frames: Array[Transform3D] = []
var hz := 960.0
var peak := -1.0
var cursor := 0.0
var angle := 0
var stopped := false
var end_hold := 0.0
var ghosts: Array[Node3D] = []
var hidden_nodes: Array[Node3D] = []
var lens := Camera3D.new()
var caption := Label.new()
var bar := ProgressBar.new()
var game

func duration() -> float:
    return maxf(0, (frames.size() / 2.0 - 1) / hz)

func _copy_meshes(source: Node3D, target: Node3D, relative: Transform3D) -> void:
    for child in source.get_children():
        if not child is Node3D or not child.visible or child.name == "SpinLight":
            continue
        var pose: Transform3D = relative * child.transform
        if child is MeshInstance3D and child.mesh:
            var visual := MeshInstance3D.new()
            visual.mesh = child.mesh
            visual.material_override = child.material_override
            target.add_child(visual)
            visual.transform = pose
        _copy_meshes(child, target, pose)

func _conceal(node: Node3D) -> void:
    if node and node.visible:
        hidden_nodes.append(node)
        node.hide()

func begin(owner_game, highlight: bool) -> void:
    game = owner_game
    process_mode = Node.PROCESS_MODE_ALWAYS
    game.add_child(self)
    get_tree().paused = true
    game.battle_ui.hide()
    for top in [game.player, game.cpu]:
        var ghost := Node3D.new()
        add_child(ghost)
        ghosts.append(ghost)
        _copy_meshes(top, ghost, Transform3D.IDENTITY)
        _conceal(top)
    for part in game.debris:
        _conceal(part)
    for ring in game._rings:
        _conceal(ring.node)
    _conceal(game.fx)
    add_child(lens)
    lens.near = 0.004
    lens.fov = 50
    lens.current = true
    var layer := CanvasLayer.new()
    add_child(layer)
    var panel := PanelContainer.new()
    layer.add_child(panel)
    panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
    panel.offset_top = -68
    var skin := StyleBoxFlat.new()
    skin.bg_color = Color("08182ef2")
    skin.border_color = Color("54e6db")
    skin.border_width_top = 2
    panel.add_theme_stylebox_override("panel", skin)
    var box := VBoxContainer.new()
    panel.add_child(box)
    box.add_child(caption)
    caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    caption.add_theme_font_size_override("font_size", 17)
    caption.add_theme_color_override("font_color", Color("8ffaf0"))
    box.add_child(bar)
    bar.show_percentage = false
    bar.custom_minimum_size.y = 5
    bar.max_value = duration()
    cursor = maxf(0, peak - 0.22) if highlight else 0.0
    angle = 3 if highlight else 0
    render_frame()

func speed() -> float:
    return 0.25 if peak >= 0 and absf(cursor - peak) <= 0.220001 else 1.0

func render_frame() -> void:
    var frame := cursor * hz
    var last := (frames.size() >> 1) - 1
    var index := mini(floori(frame), last)
    for i in 2:
        ghosts[i].transform = frames[index * 2 + i].interpolate_with(
            frames[mini(last, index + 1) * 2 + i], frame - index)
    var a := ghosts[0].position
    var b := ghosts[1].position
    var focus := Vector3.ZERO
    match angle:
        0: lens.position = Vector3(0, 0.30, 0.26)
        1: lens.position = Vector3(0, 0.40, 0.001)
        2: lens.position = Vector3(0.39, 0.15, 0)
        3:
            focus = (a + b) * 0.5
            lens.position = focus + Vector3(0, 0.8, 0.6) * (0.14 + a.distance_to(b) * 1.3)
    lens.look_at(focus)
    bar.value = cursor
    var state := "暫停" if stopped else ("強碰撞 ×0.25" if speed() < 1 else "×1")
    var hint := "H 最強碰撞    " if peak >= 0 else ""
    caption.text = "重播  %s   %.2f / %.2f 秒   %s\n空白鍵 暫停／繼續    ← → 跳轉    C 鏡頭    %sP／Esc 返回" % [
        state, cursor, duration(), ANGLES[angle], hint]

func _process(delta: float) -> void:
    if stopped:
        return
    if cursor >= duration():
        end_hold += delta
        if end_hold >= 0.55:
            finish()
        return
    end_hold = 0
    cursor = minf(duration(), cursor + delta * speed())
    render_frame()

func _input(event: InputEvent) -> void:
    if not event is InputEventKey:
        return
    get_viewport().set_input_as_handled()
    if not event.pressed or event.echo:
        return
    match event.keycode:
        KEY_ESCAPE, KEY_P:
            finish()
            return
        KEY_SPACE: stopped = not stopped
        KEY_C: angle = (angle + 1) % ANGLES.size()
        KEY_H:
            if peak >= 0:
                cursor = maxf(0, peak - 0.22)
                angle = 3
        KEY_LEFT: cursor = maxf(0, cursor - 0.5)
        KEY_RIGHT: cursor = minf(duration(), cursor + 0.5)
    render_frame()

func finish() -> void:
    for node in hidden_nodes:
        node.show()
    game.camera.current = true
    game.battle_ui.show()
    get_tree().paused = false
    set_process(false)
    set_process_input(false)
    hide()
    queue_free()
