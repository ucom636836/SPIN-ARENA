extends RefCounted

# M4.2. Component positions in the catalogue are stable replay IDs (1-based
# on the command line). The contact solvers require equal 50 g tops.
const CAPS := ["烈牙", "雷角", "鐵壁", "玄龜", "流雲", "月輪", "星輝", "赤鬼"]
const LOCKS := ["三刃低", "三刃高", "四刃中", "五刃中", "七刃低", "九刃高"]
const TIPS := ["平頭", "齒輪平頭", "寬平頭", "跳刺頭", "錐頭", "球頭", "圓盤頭", "尖頭"]
const CATALOG := [CAPS, LOCKS, TIPS]
const LABELS := ["上蓋", "固鎖", "軸心"]
const PRESETS := [Vector3i(6, 2, 4), Vector3i(2, 4, 5), Vector3i(0, 0, 1), Vector3i(4, 3, 7)]
const ROLES := [2, 2, 1, 1, 3, 3, 0, 0]
const SPOKES := [3, 2, 6, 8, 5, 9, 4, 7]
const BLADES := [3, 3, 4, 5, 7, 9]
# Effective RMS radius / body radius. Uniform disc has RMS radius R/sqrt(2).
const RMS := [0.66, 0.64, 0.74, 0.73, 0.79, 0.78, 0.71, 0.70]
# Keep the 3 mm disc clear of the tip and of the main body (14..22 mm).
const HEIGHT_MM := [8.0, 25.0, 11.0, 12.0, 9.0, 26.0]
const MU := [0.48, 0.51, 0.54, 0.46, 0.42, 0.39, 0.36, 0.33]
const COLORS := ["ff8059", "ffe16b", "79f7ce", "53cee9", "e6edff", "c39dff", "fff3a1", "ff96ab"]

var parts: Vector3i
var active := false
var panel := VBoxContainer.new()
var selectors: Array[OptionButton] = []
var preview := Node3D.new()
var stats := Label.new()


static func parse(value: String) -> Vector3i:
    var fields := value.split(",")
    var result := Vector3i.ZERO
    for i in 3:
        if fields.size() != 3 or not fields[i].is_valid_int():
            return -Vector3i.ONE
        var n := fields[i].to_int()
        if n < 1 or n > CATALOG[i].size():
            return -Vector3i.ONE
        result[i] = n - 1
    return result


func _init(top: DiagnosticTop, box: VBoxContainer, callback: Callable) -> void:
    top.add_child(preview)
    box.add_child(panel)
    var row := HBoxContainer.new()
    panel.add_child(row)
    for i in 3:
        var column := VBoxContainer.new()
        column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        row.add_child(column)
        var label := Label.new()
        label.text = LABELS[i]
        label.add_theme_font_size_override("font_size", 13)
        label.modulate = Color("b2c4dc")
        column.add_child(label)
        var menu := OptionButton.new()
        menu.allow_reselect = true
        menu.focus_mode = Control.FOCUS_NONE
        menu.custom_minimum_size.y = 34
        menu.add_theme_font_size_override("font_size", 14)
        for item in CATALOG[i]:
            menu.add_item(item)
        menu.item_selected.connect(callback.bind(i))
        column.add_child(menu)
        selectors.append(menu)
    stats.add_theme_font_size_override("font_size", 14)
    panel.add_child(stats)


func preset(index: int) -> void:
    active = false
    preview.visible = false
    parts = PRESETS[index]
    stats.text = "點選任一零件套用自訂組合"
    for i in 3:
        selectors[i].select(parts[i])


func apply(top: DiagnosticTop, selection: Vector3i) -> void:
    active = true
    parts = selection
    for i in 3:
        selectors[i].select(parts[i])
    top.get_node("Patterns").hide()
    var height: float = HEIGHT_MM[parts.y] * 0.001
    top.configure_mass("parts", DiagnosticTop.parts_com_y(height))
    # Redistribute the 28 g body radially, preserving axial symmetry.
    var delta_iy: float = DiagnosticTop.PART_BODY_MASS * DiagnosticTop.RADIUS ** 2 * (RMS[parts.x] ** 2 - 0.5)
    top.inertia += Vector3(0.5, 1.0, 0.5) * delta_iy
    top.inertia_valid = top._check_inertia()
    top.arena_floor_friction = MU[parts.z]
    stats.text = "軸慣量 %.2f g·cm²   地面摩擦 %.2f" % [top.inertia.y * 1e7, top.arena_floor_friction]
    _paint(height)


func _paint(height: float) -> void:
    for child in preview.get_children():
        child.free()
    preview.visible = true
    preview.position.y = maxf(DiagnosticTop.BODY_Y + DiagnosticTop.HEIGHT / 2.0,
        height + DiagnosticTop.WEIGHT_HEIGHT / 2.0)
    # Inlaid spokes identify the cap, perimeter marks the lock, centre the tip.
    _marks(SPOKES[parts.x], 0.010, 0.009, 0.003, Color(COLORS[parts.x]), 0.32)
    _marks(BLADES[parts.y], 0.0175, 0.0025, 0.004, Color("17213d"), 0.0)
    var hub := MeshInstance3D.new()
    var mesh := CylinderMesh.new()
    mesh.radial_segments = 3 + parts.z
    mesh.top_radius = 0.0045
    mesh.bottom_radius = 0.0045
    mesh.height = 0.0008
    hub.mesh = mesh
    hub.position.y = 0.0004
    var mat := StandardMaterial3D.new()
    mat.albedo_color = Color(COLORS[parts.z])
    hub.material_override = mat
    preview.add_child(hub)


func _marks(count: int, radius: float, length: float, width: float, color: Color, skew: float) -> void:
    var mesh := BoxMesh.new()
    mesh.size = Vector3(length, 0.0006, width)
    var mat := StandardMaterial3D.new()
    mat.albedo_color = color
    for i in count:
        var mark := MeshInstance3D.new()
        mark.mesh = mesh
        mark.material_override = mat
        mark.rotation.y = TAU * i / count
        mark.position = mark.basis.x * radius
        mark.position.y = 0.0003
        mark.rotation.y += skew
        preview.add_child(mark)
