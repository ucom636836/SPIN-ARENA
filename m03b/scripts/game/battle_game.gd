class_name BattleGame
extends Node3D

# M2.0 playable prototype: one battle between the player's top and a CPU
# top, on the physics validated in M1. Only the launch is chosen; during
# the battle nothing but the physics acts on the tops. The world settings
# come from a test case (A5-02) through PhysicsStateReset, as in the tests.
#
# Controls (aim phase):
#   Left / Right (A / D)   launch direction
#   Up / Down (W / S)      spin (RPM)
#   hold Space             charge the launch speed, release to launch
# Any phase: R new battle (next CPU seed), Esc quit.
#
# Command line (after "--"):
#   seed=<n>       CPU seed of the first battle (default 1)
#   autoplay       the player's launch is chosen like the CPU's; battles
#                  run without input and each result is printed
#   battles=<n>    with autoplay: battles to run, then quit (default 1)
#   aim=<s>        with autoplay: hold the aim this long before launching, as
#                  a player would (default 0, or 1 with shots)
#   shots=<dir>    with autoplay, in a window: hold the aim for 1 s, save
#                  screenshots (aim, 0.3 s, 1 s, 3 s, result) and print frame
#                  times of the battle
#   player=<deg>,<m/s>,<rpm>   with autoplay: the player's launch (M2.1 sweep)
#   cpu=<deg>,<m/s>,<rpm>      the CPU's launch instead of its seed's
#
# Each battle prints a `check` line (M2.1): the deepest overlap the
# contacts started from (arena, other top), the fastest top, how far a top
# got from the centre, and whether every state stayed finite.

const BASE_CASE := "res://resources/test_cases/a5_02_fall_flat.tres"

# Launch ranges: inside what M1 validated (arena impacts to 5 m/s, tops
# meeting at 2 m/s each, spin 300 to 3000 RPM).
const SPEED_MIN := 0.3
const SPEED_MAX := 2.0
const RPM_MIN := 600.0
const RPM_MAX := 3000.0
const RPM_STEP := 100.0
const AIM_STEP_DEG := 90.0     # per second while held
const CHARGE_PERIOD_S := 1.6   # the power bar goes up and down in this time
const START_RADIUS := 0.07     # launch positions, opposite sides
const LAUNCH_TILT_DEG := 3.0

# M2.2: the CPU's launch (and the player's in autoplay), drawn from the
# seed: aimed within this angle of the opponent's start, speed and spin
# inside the player's ranges. Faster launches slide more, and the tip's
# friction tilts the top (about 70 deg/s at 1900 RPM), so a fast launch
# that meets the wall can knock its own top over (M2_PLAN.md, M2.2).
const CPU_AIM_SPREAD_DEG := 35.0
const CPU_SPEED_MIN := 0.6
const CPU_SPEED_MAX := 1.6
const CPU_RPM_MIN := 1000.0
const CPU_RPM_MAX := 2600.0

enum Phase { AIM, BATTLE, RESULT }

var phase: int = Phase.AIM
var base_case: PhysicsTestCase
var test: PhysicsTestCase
var arena: ArenaProfile

var player: DiagnosticTop
var cpu: DiagnosticTop
var floor_body: StaticBody3D
var floor_shape: CollisionShape3D
var wall_body: StaticBody3D
var wall_shape: CollisionShape3D
var edge_body: StaticBody3D
var camera: Camera3D
var aim_arrow: MeshInstance3D
var hud: Label
var result_label: Label

var aim_deg: float = 180.0      # player's launch direction (0 = +x)
var spin_rpm: float = 1500.0
var charge: float = 0.0
var charging: bool = false
var charge_t: float = 0.0

var seed_value: int = 1
var rng := RandomNumberGenerator.new()
var cpu_aim_deg: float = 0.0
var cpu_speed: float = 1.0
var cpu_rpm: float = 1500.0
var player_speed: float = 1.0

var judge: BattleJudge
var launch_frame: int = -1
var hold_steps: int = 0
var pending_launch: bool = false
var autoplay: bool = false
var battles_left: int = 1
var hits: int = 0
var _was_touching: bool = false
var shots_dir: String = ""
var _aim_wait: float = 0.0
var aim_hold_s: float = 0.0
var _shot_times: Array[float] = []
var _frame_ms: Array[float] = []
var _result_wait: int = -1
var player_launch: PackedFloat64Array = []
var cpu_launch: PackedFloat64Array = []
var _max_arena_overlap: float = 0.0
var _max_top_overlap: float = 0.0
var _arena_overlap_t: float = 0.0
var _top_overlap_t: float = 0.0
var _max_speed: float = 0.0
var _max_radius: float = 0.0
var _finite: bool = true


func _ready() -> void:
    var args := _parse_args()
    seed_value = int(args.get("seed", "1"))
    autoplay = args.has("autoplay")
    battles_left = int(args.get("battles", "1"))
    shots_dir = str(args.get("shots", ""))
    aim_hold_s = float(args.get("aim", "1.0" if not shots_dir.is_empty() else "0.0"))
    if not shots_dir.is_empty():
        DirAccess.make_dir_recursive_absolute(shots_dir)
    player_launch = _parse_launch(str(args.get("player", "")))
    cpu_launch = _parse_launch(str(args.get("cpu", "")))

    base_case = load(BASE_CASE)
    _build_world()
    _new_battle()


func _parse_args() -> Dictionary:
    var args := {}
    for a in OS.get_cmdline_user_args():
        var eq := a.find("=")
        if eq > 0:
            args[a.substr(0, eq)] = a.substr(eq + 1)
        else:
            args[a] = true
    return args


# "<deg>,<m/s>,<rpm>" -> [deg, m/s, rpm]; empty if not given. Speed and spin
# are clamped to the player's ranges.
func _parse_launch(s: String) -> PackedFloat64Array:
    var parts := s.split(",")
    if parts.size() != 3:
        return PackedFloat64Array()
    return PackedFloat64Array([float(parts[0]),
        clampf(float(parts[1]), SPEED_MIN, SPEED_MAX),
        clampf(float(parts[2]), RPM_MIN, RPM_MAX)])


# ========================================
# World
# ========================================

func _build_world() -> void:
    var env_node := WorldEnvironment.new()
    var env := Environment.new()
    env.background_mode = Environment.BG_COLOR
    env.background_color = Color(0.05, 0.06, 0.09)
    env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
    env.ambient_light_color = Color(0.35, 0.37, 0.42)
    env_node.environment = env
    add_child(env_node)

    var light := DirectionalLight3D.new()
    light.rotation_degrees = Vector3(-55.0, -30.0, 0.0)
    light.shadow_enabled = true
    # The arena is 0.3 m across: shadows only need to reach about 1 m.
    light.directional_shadow_max_distance = 1.0
    light.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
    light.shadow_normal_bias = 1.0
    add_child(light)

    camera = Camera3D.new()
    camera.near = 0.005
    camera.fov = 50.0
    add_child(camera)
    camera.position = Vector3(0.0, 0.30, 0.26)
    camera.look_at(Vector3(0.0, 0.0, 0.0))
    camera.current = true

    # Bodies PhysicsStateReset expects. The arena case turns the engine
    # floor, wall and edge off: the arena is the analytic profile.
    floor_body = StaticBody3D.new()
    add_child(floor_body)
    floor_shape = CollisionShape3D.new()
    var box := BoxShape3D.new()
    box.size = Vector3(0.7, 0.2, 0.7)
    floor_shape.shape = box
    floor_shape.position.y = -0.1
    floor_body.add_child(floor_shape)
    wall_body = StaticBody3D.new()
    add_child(wall_body)
    wall_shape = CollisionShape3D.new()
    var wall_box := BoxShape3D.new()
    wall_box.size = Vector3(0.02, 0.06, 0.7)
    wall_shape.shape = wall_box
    wall_body.add_child(wall_shape)
    edge_body = StaticBody3D.new()
    add_child(edge_body)

    player = DiagnosticTop.new()
    player.name = "Player"
    add_child(player)
    cpu = DiagnosticTop.new()
    cpu.name = "Cpu"
    add_child(cpu)
    _paint_top(player, Color(0.15, 0.6, 1.0))
    _paint_top(cpu, Color(1.0, 0.3, 0.25))

    aim_arrow = MeshInstance3D.new()
    var arrow_mesh := BoxMesh.new()
    arrow_mesh.size = Vector3(1.0, 0.002, 0.006)
    aim_arrow.mesh = arrow_mesh
    var arrow_mat := StandardMaterial3D.new()
    arrow_mat.albedo_color = Color(1.0, 0.9, 0.2)
    arrow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    aim_arrow.material_override = arrow_mat
    add_child(aim_arrow)

    var ui := CanvasLayer.new()
    add_child(ui)
    hud = Label.new()
    hud.position = Vector2(16, 12)
    hud.add_theme_font_size_override("font_size", 18)
    ui.add_child(hud)
    result_label = Label.new()
    result_label.add_theme_font_size_override("font_size", 40)
    result_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    result_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
    result_label.position = Vector2(-300, 80)
    result_label.size = Vector2(600, 60)
    ui.add_child(result_label)


# Colour the top's body and add a stripe across its top face, so its spin
# shows. Visual only: no collision shape is added.
func _paint_top(top: DiagnosticTop, color: Color) -> void:
    for child in top.get_children():
        if child is MeshInstance3D and child.mesh is CylinderMesh \
                and is_equal_approx(child.mesh.top_radius, DiagnosticTop.RADIUS):
            var mat := StandardMaterial3D.new()
            mat.albedo_color = color
            mat.metallic = 0.4
            mat.roughness = 0.35
            child.material_override = mat
    var stripe := MeshInstance3D.new()
    var stripe_mesh := BoxMesh.new()
    stripe_mesh.size = Vector3(DiagnosticTop.RADIUS * 1.8, 0.0008, 0.005)
    stripe.mesh = stripe_mesh
    stripe.position.y = DiagnosticTop.BODY_Y + DiagnosticTop.HEIGHT * 0.5 + 0.0004
    var smat := StandardMaterial3D.new()
    smat.albedo_color = Color(0.95, 0.95, 0.95)
    stripe.material_override = smat
    top.add_child(stripe)


# The arena's visible surface: its profile (floor, fillet, wall) turned
# about the vertical axis.
func _build_arena_mesh() -> void:
    var old := get_node_or_null("ArenaMesh")
    if old != null:
        old.queue_free()
    var profile := PackedVector2Array()
    var rho_start: float = arena._cx + arena.fillet * arena._t.x
    for i in 17:
        var rho: float = rho_start * float(i) / 16.0
        profile.append(Vector2(rho, arena.floor_height(rho)))
    var a0: float = atan2(arena._t.y, arena._t.x)
    for i in range(1, 17):
        var a: float = lerpf(a0, 0.0, float(i) / 16.0)
        profile.append(Vector2(arena._cx, arena._cy) + arena.fillet * Vector2(cos(a), sin(a)))
    profile.append(Vector2(arena.radius, arena._cy + 0.03))
    profile.append(Vector2(arena.radius + 0.01, arena._cy + 0.03))
    profile.append(Vector2(arena.radius + 0.01, -0.01))

    var st := SurfaceTool.new()
    st.begin(Mesh.PRIMITIVE_TRIANGLES)
    var segments := 96
    for s in segments:
        var t0: float = TAU * float(s) / segments
        var t1: float = TAU * float(s + 1) / segments
        for k in profile.size() - 1:
            var p0 := profile[k]
            var p1 := profile[k + 1]
            var a := Vector3(p0.x * cos(t0), p0.y, p0.x * sin(t0))
            var b := Vector3(p0.x * cos(t1), p0.y, p0.x * sin(t1))
            var c := Vector3(p1.x * cos(t1), p1.y, p1.x * sin(t1))
            var d := Vector3(p1.x * cos(t0), p1.y, p1.x * sin(t0))
            st.add_vertex(a)
            st.add_vertex(c)
            st.add_vertex(b)
            st.add_vertex(a)
            st.add_vertex(d)
            st.add_vertex(c)
    st.generate_normals()
    var mesh_node := MeshInstance3D.new()
    mesh_node.name = "ArenaMesh"
    mesh_node.mesh = st.commit()
    var mat := StandardMaterial3D.new()
    mat.albedo_color = Color(0.55, 0.57, 0.62)
    mat.roughness = 0.6
    mat.cull_mode = BaseMaterial3D.CULL_DISABLED
    mesh_node.material_override = mat
    add_child(mesh_node)


# ========================================
# Battle flow
# ========================================

# One launch from the seed's sequence: (aim offset deg, m/s, RPM). Three
# draws in this order, so a seed gives the same battles as before.
func _random_launch() -> PackedFloat64Array:
    var aim: float = rng.randf_range(-CPU_AIM_SPREAD_DEG, CPU_AIM_SPREAD_DEG)
    var speed: float = rng.randf_range(CPU_SPEED_MIN, CPU_SPEED_MAX)
    var rpm: float = roundf(rng.randf_range(CPU_RPM_MIN, CPU_RPM_MAX) / RPM_STEP) * RPM_STEP
    return PackedFloat64Array([aim, speed, rpm])


func _new_battle() -> void:
    rng.seed = seed_value
    test = base_case.duplicate()
    var hz_scale: int = maxi(1, int(ProjectSettings.get_setting(
        "spin_arena/physics_hz_scale", 1)))
    test.physics_hz *= hz_scale
    test.battle_time_limit_s = 30.0
    arena = ArenaProfile.from_test(test)
    _build_arena_mesh()

    # The CPU's launch for this seed: aimed roughly at the player's side.
    var cpu_pick: PackedFloat64Array = _random_launch()
    cpu_aim_deg = cpu_pick[0]
    cpu_speed = cpu_pick[1]
    cpu_rpm = cpu_pick[2]
    if autoplay:
        var pick: PackedFloat64Array = _random_launch()
        aim_deg = 180.0 + pick[0]
        player_speed = pick[1]
        spin_rpm = pick[2]
        if not player_launch.is_empty():
            aim_deg = player_launch[0]
            player_speed = player_launch[1]
            spin_rpm = player_launch[2]
    if not cpu_launch.is_empty():
        cpu_aim_deg = cpu_launch[0]
        cpu_speed = cpu_launch[1]
        cpu_rpm = cpu_launch[2]

    PhysicsStateReset.reset(test, player, floor_body, floor_shape,
        wall_body, wall_shape, edge_body, cpu)
    edge_body.visible = false
    wall_body.visible = false
    player.hold(_start_xform(Vector2(START_RADIUS, 0.0), LAUNCH_TILT_DEG))
    cpu.hold(_start_xform(Vector2(-START_RADIUS, 0.0), -LAUNCH_TILT_DEG))
    judge = null
    hits = 0
    _was_touching = false
    charge = 0.0
    charging = false
    phase = Phase.AIM
    result_label.text = ""
    _shot_times = [0.3, 1.0, 3.0]
    _frame_ms = []
    _aim_wait = aim_hold_s
    if autoplay and _aim_wait <= 0.0:
        _launch()


func _start_xform(offset: Vector2, tilt_deg: float) -> Transform3D:
    var o := Vector3(offset.x, test.start_height_m, offset.y)
    o.y += arena.floor_height(offset.length())
    return Transform3D(Basis(Vector3.RIGHT, deg_to_rad(tilt_deg)), o)


func _launch() -> void:
    if not autoplay:
        player_speed = lerpf(SPEED_MIN, SPEED_MAX, charge)
    var dir := Vector3(cos(deg_to_rad(aim_deg)), 0.0, -sin(deg_to_rad(aim_deg)))
    var cpu_dir := Vector3(cos(deg_to_rad(cpu_aim_deg)), 0.0, -sin(deg_to_rad(cpu_aim_deg)))
    test.launch_offset_m = Vector2(START_RADIUS, 0.0)
    test.launch_tilt_deg = LAUNCH_TILT_DEG
    test.launch_rpm = spin_rpm
    test.launch_linear_velocity = dir * player_speed
    test.top2_launch_offset_m = Vector2(-START_RADIUS, 0.0)
    test.top2_launch_tilt_deg = -LAUNCH_TILT_DEG
    test.top2_launch_rpm = cpu_rpm
    test.top2_launch_linear_velocity = cpu_dir * cpu_speed
    judge = BattleJudge.new(test)
    _max_arena_overlap = 0.0
    _max_top_overlap = 0.0
    _max_speed = 0.0
    _max_radius = 0.0
    _finite = true
    hold_steps = 0
    pending_launch = true
    phase = Phase.BATTLE


func _physics_process(delta: float) -> void:
    if phase != Phase.BATTLE:
        return
    if pending_launch:
        # Launch on a step already at the case's rate (see the runner).
        var want: float = 1.0 / test.physics_hz
        if absf(delta - want) > want * 1e-6:
            return
        hold_steps += 1
        if hold_steps < 3:
            return
        PhysicsStateReset.launch(test, player)
        PhysicsStateReset.launch_second(test, cpu)
        pending_launch = false
        launch_frame = Engine.get_physics_frames()
        return
    if not (player.active and cpu.active):
        return
    # The state after the last physics step.
    var step: int = Engine.get_physics_frames() - launch_frame
    var t: float = float(step) / test.physics_hz
    var touching := player.touching_other_top()
    if touching and not _was_touching:
        hits += 1
    _was_touching = touching
    for top in [player, cpu]:
        var o: Vector2 = top.last_overlaps()
        if o.x > _max_arena_overlap:
            _max_arena_overlap = o.x
            _arena_overlap_t = t
        if o.y > _max_top_overlap:
            _max_top_overlap = o.y
            _top_overlap_t = t
        _max_speed = maxf(_max_speed, top.linear_velocity.length())
        var p: Vector3 = top.global_position
        _max_radius = maxf(_max_radius, Vector2(p.x, p.z).length())
        if not (p.is_finite() and top.linear_velocity.is_finite()
                and top.angular_velocity.is_finite()):
            _finite = false
    judge.add(1, step, t, player.current_rpm(), player.body_on_floor())
    judge.add(2, step, t, cpu.current_rpm(), cpu.body_on_floor())
    if judge.finished():
        _end_battle()


func _end_battle() -> void:
    phase = Phase.RESULT
    var text: String
    match judge.winner:
        0:
            text = "平手"
        1:
            text = "你贏了"
        _:
            text = "你輸了"
    var why := {"fall": "倒地", "spin_out": "停轉", "time_limit": "時間到",
        "both_fall": "同時倒地", "both_spin_out": "同時停轉"}
    result_label.text = "%s（%s）" % [text, why.get(judge.reason, judge.reason)]
    print("battle seed=%d player=(%.0f deg, %.2f m/s, %.0f rpm) cpu=(%.0f deg, %.2f m/s, %.0f rpm) hits=%d -> %s" % [
        seed_value, aim_deg, player_speed, spin_rpm, cpu_aim_deg, cpu_speed,
        cpu_rpm, hits, judge.summary()])
    print("check seed=%d arena_overlap=%.4f mm (t=%.3f s) top_overlap=%.4f mm (t=%.3f s) max_speed=%.3f m/s max_radius=%.4f m finite=%s" % [
        seed_value, _max_arena_overlap * 1000.0, _arena_overlap_t,
        _max_top_overlap * 1000.0, _top_overlap_t,
        _max_speed, _max_radius, _finite])
    if not _frame_ms.is_empty():
        var sorted_ms := _frame_ms.duplicate()
        sorted_ms.sort()
        var total := 0.0
        for ms in sorted_ms:
            total += ms
        print("frames seed=%d: %d frames, mean %.2f ms, p95 %.2f ms, max %.2f ms" % [
            seed_value, sorted_ms.size(), total / sorted_ms.size(),
            sorted_ms[int(sorted_ms.size() * 0.95)], sorted_ms[-1]])
    if autoplay:
        if not shots_dir.is_empty():
            _result_wait = 20   # frames, so the result shows in the shot
            return
        _next_autoplay()


func _next_autoplay() -> void:
    battles_left -= 1
    if battles_left <= 0:
        get_tree().quit(0)
        return
    seed_value += 1
    _new_battle()


func _shot(tag: String) -> void:
    if shots_dir.is_empty() or DisplayServer.get_name() == "headless":
        return
    var img := get_viewport().get_texture().get_image()
    img.save_png(shots_dir.path_join("seed%d_%s.png" % [seed_value, tag]))


# ========================================
# Input, HUD
# ========================================

func _process(delta: float) -> void:
    if Input.is_key_pressed(KEY_ESCAPE):
        get_tree().quit(0)
    if autoplay and phase == Phase.AIM and _aim_wait > 0.0:
        _aim_wait -= delta
        if _aim_wait <= 0.0:
            _shot("aim")
            _launch()
    if phase == Phase.BATTLE and launch_frame >= 0 and not pending_launch:
        _frame_ms.append(delta * 1000.0)
        var t: float = float(Engine.get_physics_frames() - launch_frame) / test.physics_hz
        if not _shot_times.is_empty() and t >= _shot_times[0]:
            _shot("t%.1f" % _shot_times.pop_front())
    if _result_wait > 0:
        _result_wait -= 1
        if _result_wait == 0:
            _result_wait = -1
            _shot("result")
            _next_autoplay()
    if phase == Phase.AIM and not autoplay:
        var turn := 0.0
        if Input.is_key_pressed(KEY_LEFT) or Input.is_key_pressed(KEY_A):
            turn += 1.0
        if Input.is_key_pressed(KEY_RIGHT) or Input.is_key_pressed(KEY_D):
            turn -= 1.0
        aim_deg = fposmod(aim_deg + turn * AIM_STEP_DEG * delta, 360.0)
        if charging:
            charge_t += delta
            charge = 0.5 - 0.5 * cos(TAU * charge_t / CHARGE_PERIOD_S)
    _update_arrow()
    _update_hud()


func _unhandled_input(event: InputEvent) -> void:
    if not (event is InputEventKey) or event.echo:
        return
    var key: int = event.keycode
    if event.pressed and key == KEY_R:
        seed_value += 1
        _new_battle()
        return
    if phase != Phase.AIM or autoplay:
        return
    if event.pressed and (key == KEY_UP or key == KEY_W):
        spin_rpm = minf(RPM_MAX, spin_rpm + RPM_STEP)
    elif event.pressed and (key == KEY_DOWN or key == KEY_S):
        spin_rpm = maxf(RPM_MIN, spin_rpm - RPM_STEP)
    elif key == KEY_SPACE:
        if event.pressed and not charging:
            charging = true
            charge_t = 0.0
            charge = 0.0
        elif not event.pressed and charging:
            charging = false
            _launch()


func _update_arrow() -> void:
    aim_arrow.visible = phase == Phase.AIM
    if not aim_arrow.visible:
        return
    var length: float = 0.02 + 0.08 * (charge if charging else 0.5)
    var dir := Vector3(cos(deg_to_rad(aim_deg)), 0.0, -sin(deg_to_rad(aim_deg)))
    var start := Vector3(START_RADIUS, 0.004, 0.0)
    # Scale the arrow along its own length, then turn it to the aim.
    aim_arrow.basis = Basis(Vector3.UP, deg_to_rad(aim_deg)) * Basis.from_scale(Vector3(length, 1.0, 1.0))
    aim_arrow.position = start + dir * (length * 0.5 + 0.03)


func _update_hud() -> void:
    var lines: PackedStringArray = []
    lines.append("SPIN ARENA 原型    CPU 種子 %d" % seed_value)
    match phase:
        Phase.AIM:
            lines.append("方向 %.0f°（←/→）  轉速 %.0f RPM（↑/↓）" % [aim_deg, spin_rpm])
            lines.append("按住空白鍵蓄力，放開發射    力道 %.2f m/s" % lerpf(SPEED_MIN, SPEED_MAX, charge))
        _:
            var t: float = 0.0
            if launch_frame >= 0 and not pending_launch:
                t = float(Engine.get_physics_frames() - launch_frame) / test.physics_hz
            lines.append("時間 %.1f / %.0f 秒    碰撞 %d 次" % [minf(t, 30.0), test.battle_time_limit_s, hits])
            lines.append("你   %5.0f RPM  傾斜 %4.1f°" % [player.current_rpm(), player.current_tilt_deg()])
            lines.append("CPU  %5.0f RPM  傾斜 %4.1f°" % [cpu.current_rpm(), cpu.current_tilt_deg()])
            if phase == Phase.RESULT:
                lines.append("按 R 開始下一場")
    hud.text = "\n".join(lines)
