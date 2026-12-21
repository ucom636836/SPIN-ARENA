extends Node3D

const NAMES := ["星環", "冰川", "熔岩"]
const GRIP := [1.0, 0.8, 1.2]
const FLOOR := ["818fa9", "619cb6", "995c52"]
const LIGHT := ["67eee6", "77caff", "ff903c"]
var lens: Camera3D
var lamps: Array[OmniLight3D] = []
var tracking := true
var flash := 0.0
var clock := 0.0
var home: Transform3D

func setup(camera: Camera3D) -> void:
    lens = camera
    home = camera.transform
    for i in 2:
        var lamp := OmniLight3D.new()
        lamp.omni_range = 0.24
        lamp.omni_attenuation = 1.4
        lamp.light_specular = 0.55
        add_child(lamp)
        lamps.append(lamp)

func reset(index: int) -> void:
    lens.transform = home
    lens.fov = 50
    clock = 0
    flash = 0
    for i in 2:
        lamps[i].light_color = Color(LIGHT[index])
        lamps[i].position = Vector3(0.13 if i == 0 else -0.13, 0.095, 0)
        lamps[i].light_energy = 0.36

func update_view(delta: float, a: Vector3, b: Vector3, fighting: bool) -> void:
    clock += delta * 0.72
    flash = move_toward(flash, 0.0, delta * 4.5)
    for i in 2:
        var angle := clock + PI * i
        lamps[i].position = Vector3(cos(angle) * 0.13, 0.095, sin(angle) * 0.13)
        lamps[i].light_energy = 0.36 + flash * 0.85 + 0.12 * sin(angle * 3)
    var focus := Vector3.ZERO
    var zoom := 0.0
    if tracking and fighting:
        var midpoint := (a + b) * 0.5
        focus = Vector3(midpoint.x, 0, midpoint.z).limit_length(0.032)
        zoom = 6.0 * clampf(1.0 - a.distance_to(b) / 0.18, 0, 1)
    var blend := 1.0 - exp(-delta * 8.0)
    lens.position = lens.position.lerp(home.origin + focus, blend)
    lens.fov = lerpf(lens.fov, 50.0 - zoom, blend)
