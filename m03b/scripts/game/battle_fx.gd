extends MeshInstance3D

# Batch all streaks and afterimages in one transparent, unlit surface.
const COLORS := [Color("42edff"), Color("ff765a")]
const FINISH_SPEED := 0.45
var surface := ImmediateMesh.new()
var waves: Array[Dictionary] = []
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
    waves.clear()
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
    if power >= 0.25:
        waves.append({"origin": point, "power": power, "age": 0.0, "life": 0.14 + power * 0.08})
        if waves.size() > 6:
            waves.pop_front()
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

# Three broken arcs expand quickly, then thin and fade without covering the tops.
func _wave(w: Dictionary) -> void:
    var u: float = w.age / w.life
    var fade := 1.0 - u
    var radius: float = 0.008 + (0.025 + 0.042 * w.power) * (1.0 - fade * fade)
    var center: Vector3 = w.origin
    var tint := Color("72efff").lerp(Color("ffc566"), smoothstep(0.55, 1.0, w.power))
    for i in 36:
        if i % 12 >= 10:
            continue
        var a := TAU * i / 36 + u * 0.65
        var b := a + TAU / 36
        var left := Vector3(cos(a), 0, sin(a))
        var right := Vector3(cos(b), 0, sin(b))
        var width := 0.004 * fade * (1.0 - (i % 12) * 0.08)
        surface.surface_set_color(Color(tint, 0.84 * fade))
        _quad(center + left * radius, center + right * radius,
            center + right * (radius - width), center + left * (radius - width))
        surface.surface_set_color(Color(tint, 0.18 * fade))
        _quad(center + left * (radius - width), center + right * (radius - width),
            center + right * (radius - width * 3), center + left * (radius - width * 3))

func _spark(s: Dictionary) -> void:
    var t: float = s.age
    var fade: float = 1.0 - t / s.life
    var v: Vector3 = s.v
    var p: Vector3 = s.origin + v * t + Vector3.DOWN * 1.8 * t * t
    var axis := (v + Vector3.DOWN * 3.6 * t).normalized()
    var width := axis.cross(Vector3.UP).normalized() * 0.0014 * fade
    surface.surface_set_color(Color(1, 0.36 + 0.62 * fade, 0.08 + 0.53 * fade, fade))
    _quad(p + axis * 0.003, p + width, p - axis * 0.012 * fade, p - width)
    var core := axis.cross(width) * 0.62
    surface.surface_set_color(Color(1.0, 0.98, 0.84, fade * fade))
    _quad(p + axis * 0.004, p + core, p - axis * 0.006 * fade, p - core)

func advance(delta: float) -> void:
    if echoes.is_empty() and sparks.is_empty() and waves.is_empty():
        return
    surface.clear_surfaces()
    for group in [echoes, sparks, waves]:
        for i in range(group.size() - 1, -1, -1):
            group[i].age += delta * speed
            if group[i].age >= group[i].life:
                group.remove_at(i)
    if echoes.is_empty() and sparks.is_empty() and waves.is_empty():
        return
    surface.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
    for e in echoes:
        _echo(e)
    for w in waves:
        _wave(w)
    for s in sparks:
        _spark(s)
    surface.surface_end()
