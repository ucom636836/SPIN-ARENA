extends Node3D

# All lengths in metres. Visual meshes have no collision layers.
var pieces: Array[Node3D] = []
var motion: Tween


func _metal(color: Color, roughness := 0.28) -> StandardMaterial3D:
    var mat := StandardMaterial3D.new()
    mat.albedo_color = color
    preload("res://scripts/game/top_finish.gd").polish(mat, 0.63, roughness)
    mat.emission_enabled = true
    mat.emission = color * 0.13
    return mat


func _mesh(parent: Node3D, shape: Mesh, material: Material, y: float) -> MeshInstance3D:
    var node := MeshInstance3D.new()
    node.mesh = shape
    node.material_override = material
    node.position.y = y
    parent.add_child(node)
    return node


func _disc(parent: Node3D, upper: float, lower: float, h: float, y: float,
        mat: Material, sides := 48) -> void:
    var disc := CylinderMesh.new()
    disc.top_radius = upper
    disc.bottom_radius = lower
    disc.height = h
    disc.radial_segments = sides
    _mesh(parent, disc, mat, y)


func _teeth(parent: Node3D, count: int, radius: float, y: float, skew: float,
        size: Vector3, mat: Material) -> void:
    var shape := BoxMesh.new()
    shape.size = size
    for i in count:
        var tooth := _mesh(parent, shape, mat, y)
        tooth.rotation.y = TAU * i / count
        tooth.position += tooth.basis.x * radius
        tooth.rotation.y += skew


func build(parts: Vector3i, height: float, spokes: int, blades: int,
        enamel: Color, team: Color) -> void:
    if motion != null:
        motion.kill()
    for child in pieces:
        child.free()
    pieces.clear()
    for y in [0.018, height, 0.005]:
        var group := Node3D.new()
        add_child(group)
        group.position.y = y
        pieces.append(group)
    var steel := _metal(Color("c4d6ea"))
    var dark := _metal(Color("354968"), 0.4)
    var gold := _metal(Color("ffb64c"))
    var paint := _metal(enamel, 0.21)
    paint.metallic = 0.32
    var cap := pieces[0]
    _disc(cap, 0.022, 0.024, 0.003, -0.002, dark)
    _disc(cap, 0.020, 0.022, 0.004, 0.001, _metal(team))
    var twist: float = [0.48, -0.52, 0.12, 0.0, -0.18, 0.20, 0.33, -0.32][parts.x]
    _teeth(cap, spokes, 0.018, 0.0004, twist, Vector3(0.012, 0.006, 0.008), steel)
    _teeth(cap, spokes, 0.014, 0.0034, twist, Vector3(0.014, 0.0013, 0.0045), paint)
    _disc(cap, 0.008, 0.009, 0.0015, 0.0032, dark, 8)
    _disc(cap, 0.005, 0.006, 0.001, 0.0042, paint, spokes + 3)
    _disc(cap, 0.0022, 0.0027, 0.0008, 0.0049, gold, 6)
    var lock := pieces[1]
    _disc(lock, 0.016, 0.017, 0.0025, 0.0, gold)
    _teeth(lock, blades, 0.017, 0, 0.16, Vector3(0.005, 0.003, 0.005), dark)
    _disc(lock, 0.007, 0.008, 0.0008, 0.0014, steel, blades + 3)
    var tip := pieces[2]
    var width: float = [3.2, 3.6, 4.2, 1.5, 1.0, 2.5, 4.5, 0.45][parts.z] * 0.001
    _disc(tip, 0.0024, 0.0024, 0.009, 0.0045, steel)
    _disc(tip, 0.004, width, 0.004, -0.002, dark, 12 + parts.z)
    if parts.z == 5:
        var ball := SphereMesh.new()
        ball.radius = width
        ball.height = width * 2
        _mesh(tip, ball, steel, -0.0025)
    else:
        _disc(tip, width, width * 0.85, 0.001, -0.0045, gold)
    if parts.z == 1 or parts.z == 6:
        _teeth(tip, 12, width, -0.002, 0, Vector3(0.0015, 0.002, 0.001), steel)
    visible = true


func assemble() -> void:
    if motion != null:
        motion.kill()
    motion = create_tween().set_parallel()
    for i in 3:
        var part := pieces[i]
        var target := part.position.y
        var offset: float = [0.014, 0.006 if target > 0.018 else -0.005, -0.012][i]
        part.position.y += offset
        part.rotation.y = -0.8
        var delay := (2 - i) * 0.085
        motion.tween_property(part, "position:y", target, 0.36).set_delay(delay).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
        motion.tween_property(part, "rotation:y", 0.0, 0.36).set_delay(delay).set_trans(Tween.TRANS_SINE)


# Post-decision animation, independent of the physics tick rate.
func scatter(direction: float) -> void:
    var origins: Array[Transform3D] = []
    for part in pieces:
        origins.append(part.transform)
    motion = create_tween()
    motion.tween_method(_flight.bind(origins, direction), 0.0, 0.65, 0.65)


func _flight(t: float, origins: Array[Transform3D], direction: float) -> void:
    for i in 3:
        var part := pieces[i]
        var angle := direction + TAU * i / 3
        var travel := Vector3(cos(angle), 0, sin(angle)) * (0.045 + 0.008 * i)
        var u := minf(1.0, t / (0.4 + 0.09 * i))
        var floor_y: float = [0.004, 0.002, 0.005][i]
        var destination := origins[i].origin + travel
        var centre := Vector2(global_position.x, global_position.z)
        var landing := (centre + Vector2(destination.x, destination.z)).limit_length(0.115) - centre
        destination.x = landing.x
        destination.z = landing.y
        destination.y = floor_y
        part.position = origins[i].origin.lerp(destination, u)
        part.position.y += (0.14 + 0.02 * i) * u * (1.0 - u)
        var base := origins[i].basis.orthonormalized().slerp(Basis(Vector3.UP, direction), u)
        part.basis = base * Basis(Vector3.UP, TAU * (2 * u - u * u)) * Basis(Vector3.RIGHT, TAU * u)
