extends MeshInstance3D

# Batch all streaks and afterimages in one transparent, unlit surface.
const COLORS := [Color("42edff"), Color("ff765a")]
const FINISH_SPEED := 0.45
var surface := ImmediateMesh.new()
var sparks: Array[Dictionary] = []
var echoes: Array[Dictionary] = []
var next_echo := [0.0, 0.0]
var next_hit := 0.0
var speed := 1.0

func _ready() -> void:
    mesh = surface
    cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    var mat := StandardMaterial3D.new()
    mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    mat.vertex_color_use_as_albedo = true
    mat.cull_mode = BaseMaterial3D.CULL_DISABLED
    material_override = mat

func reset() -> void:
    surface.clear_surfaces()
    sparks.clear()
    echoes.clear()
    next_echo.fill(0.0)
    next_hit = 0.0
    speed = 1.0

func impact(point: Vector3, strength: float, t: float) -> void:
    if t < next_hit:
        return
    next_hit = t + 0.035
    var power := clampf(strength / 2.0, 0, 1)
    for i in 8 + roundi(8 * power):
        var a := i * 2.39996 + t * 17
        var v := Vector3(cos(a), 0.3 + 0.16 * (i % 4), sin(a))
        v *= (0.18 + power * 0.22) * (0.75 + 0.12 * (i % 5))
        sparks.append({"origin": point, "v": v, "age": 0.0, "life": 0.12 + 0.023 * (i % 5)})
    while sparks.size() > 96:
        sparks.pop_front()

func trace(team: int, pose: Transform3D, t: float) -> void:
    if t < next_echo[team]:
        return
    next_echo[team] = t + 0.009
    var basis := pose.basis.orthonormalized()
    echoes.append({"center": pose.origin + basis.y * DiagnosticTop.BODY_Y,
        "x": basis.x, "z": basis.z, "team": team, "age": 0.0, "life": 0.105})
    if echoes.size() > 28:
        echoes.pop_front()

func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
    surface.surface_add_vertex(a)
    surface.surface_add_vertex(b)
    surface.surface_add_vertex(c)
    surface.surface_add_vertex(a)
    surface.surface_add_vertex(c)
    surface.surface_add_vertex(d)

func _echo(e: Dictionary) -> void:
    var fade: float = 1.0 - e.age / e.life
    surface.surface_set_color(Color(COLORS[e.team], 0.48 * fade))
    var p: Vector3 = e.center
    var u: Vector3 = e.x
    var radius := 0.013 + 0.005 * fade
    for j in 20:
        var a := TAU * (j + 1) / 20
        var v: Vector3 = e.x * cos(a) + e.z * sin(a)
        _quad(p + u * radius, p + v * radius, p + v * (radius - 0.003), p + u * (radius - 0.003))
        u = v

func _spark(s: Dictionary) -> void:
    var t: float = s.age
    var fade: float = 1.0 - t / s.life
    var v: Vector3 = s.v
    var p: Vector3 = s.origin + v * t + Vector3.DOWN * 1.8 * t * t
    var axis := (v + Vector3.DOWN * 3.6 * t).normalized()
    var width := axis.cross(Vector3.UP).normalized() * 0.0014 * fade
    surface.surface_set_color(Color(1, 0.36 + 0.62 * fade, 0.08 + 0.53 * fade, fade))
    _quad(p + axis * 0.003, p + width, p - axis * 0.012 * fade, p - width)

func advance(delta: float) -> void:
    if echoes.is_empty() and sparks.is_empty():
        return
    surface.clear_surfaces()
    for group in [echoes, sparks]:
        for i in range(group.size() - 1, -1, -1):
            group[i].age += delta * speed
            if group[i].age >= group[i].life:
                group.remove_at(i)
    if echoes.is_empty() and sparks.is_empty():
        return
    surface.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
    for e in echoes:
        _echo(e)
    for s in sparks:
        _spark(s)
    surface.surface_end()
