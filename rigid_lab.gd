extends Node3D

const TopScript = preload("res://rigid_top.gd")

const CSV_HEADER: String = (
    "time_s,rpm,tilt_deg,contact_count,"
    + "height_m,linear_speed_mps,"
    + "angular_speed_radps,kinetic_energy_j,"
    + "tip_clearance_m,rim_clearance_m,abnormal"
)

# Physics rates to compare for spin stability.
const TICK_RATES: Array[int] = [60, 120, 240]

var top: RigidTop
var label: Label

var running: bool = false
var samples: Array[String] = []
var sample_timer: float = 0.0


func _ready() -> void:
    _build_world()
    _build_ui()
    _reset()


func _build_world() -> void:
    # Environment
    var world := WorldEnvironment.new()

    var env := Environment.new()

    env.background_mode = Environment.BG_COLOR
    env.background_color = Color(
        0.055,
        0.075,
        0.12
    )

    world.environment = env
    add_child(world)

    # Camera
    var camera := Camera3D.new()

    camera.position = Vector3(
        0.13,
        0.11,
        0.17
    )

    add_child(camera)

    camera.look_at(
        Vector3(0, 0.012, 0),
        Vector3.UP
    )

    camera.current = true

    # Light
    var light := DirectionalLight3D.new()

    light.rotation_degrees = Vector3(
        -50,
        -30,
        0
    )

    add_child(light)

    # Ground
    var ground := StaticBody3D.new()

    ground.name = "Ground"

    add_child(ground)

    var physics_material := PhysicsMaterial.new()

    physics_material.friction = 0.45
    physics_material.bounce = 0.0

    ground.physics_material_override = (
        physics_material
    )

    # Ground collision
    var shape_node := CollisionShape3D.new()

    var shape := BoxShape3D.new()

    # Thick slab (top surface stays at y = 0) so a
    # deep contact cannot tunnel through to the far side.
    shape.size = Vector3(
        0.7,
        0.2,
        0.7
    )

    shape_node.shape = shape

    shape_node.position.y = -0.1

    ground.add_child(shape_node)

    # Ground visual
    var mesh_node := MeshInstance3D.new()

    var mesh := BoxMesh.new()

    mesh.size = shape.size

    mesh_node.mesh = mesh
    mesh_node.position.y = -0.1

    var mat := StandardMaterial3D.new()

    mat.albedo_color = Color(
        0.15,
        0.19,
        0.27
    )

    mesh_node.material_override = mat

    ground.add_child(mesh_node)

    # Spinning top
    top = TopScript.new()

    top.name = "RigidTop"

    add_child(top)


func _build_ui() -> void:
    var layer := CanvasLayer.new()
    add_child(layer)

    var panel := PanelContainer.new()

    panel.position = Vector2(18, 18)
    panel.custom_minimum_size = Vector2(330, 0)

    layer.add_child(panel)

    var stack := VBoxContainer.new()
    panel.add_child(stack)

    var title := Label.new()
    title.text = "SPIN ARENA | M0.2 RIGID BODY"
    stack.add_child(title)

    label = Label.new()
    stack.add_child(label)

    var tick_select := OptionButton.new()

    for hz in TICK_RATES:
        tick_select.add_item("Physics: %d Hz" % hz)

    tick_select.select(
        maxi(
            0,
            TICK_RATES.find(
                Engine.physics_ticks_per_second
            )
        )
    )

    tick_select.item_selected.connect(_set_tick_rate)
    stack.add_child(tick_select)

    var launch_button := Button.new()
    launch_button.text = "Launch / Restart"
    launch_button.pressed.connect(_launch)
    stack.add_child(launch_button)

    var reset_button := Button.new()
    reset_button.text = "Reset"
    reset_button.pressed.connect(_reset)
    stack.add_child(reset_button)

    var export_button := Button.new()
    export_button.text = "Export telemetry CSV"
    export_button.pressed.connect(_export_csv)
    stack.add_child(export_button)

    var note := Label.new()
    note.text = (
        "3D contact + gravity + tilt.\n"
        + "No collisions with other tops yet.\n"
        + "RPM is capped to a conservative\n"
        + "900 for this first rigid-body test."
    )

    stack.add_child(note)


func _set_tick_rate(index: int) -> void:
    var hz: int = TICK_RATES[index]

    Engine.physics_ticks_per_second = hz

    # Let slow frames catch up at high tick rates.
    Engine.max_physics_steps_per_frame = maxi(8, ceili(hz / 15.0))

    _reset()


func _launch() -> void:
    top.request_launch()

    running = true
    sample_timer = 0.0

    samples = [CSV_HEADER]


func _reset() -> void:
    running = false

    top.request_reset()

    samples = [CSV_HEADER]

    sample_timer = 0.0

    _update_label()


func _physics_process(delta: float) -> void:
    if running:

        if top.abnormal_state:
            running = false

            push_warning(
                "Abnormal rigid-body state."
            )

        else:
            sample_timer += delta

            if sample_timer >= 0.1:
                sample_timer -= 0.1
                _sample()

            if (
                top.elapsed >= 120.0
                or (
                    top.elapsed > 1.0
                    and top.rpm < top.stop_rpm
                )
            ):
                running = false

    _update_label()


func _sample() -> void:
    # Build the full format string first, then apply %.
    # ("a" + "b" % args would apply % to "b" only.)
    var fmt: String = (
        "%.4f,%.3f,%.3f,%d,%.5f,"
        + "%.5f,%.5f,%.7f,%.6f,%.6f,%d"
    )

    samples.append(
        fmt % [
            top.elapsed,
            top.rpm,
            top.tilt_degrees,
            top.contact_count,
            top.global_position.y,
            top.linear_speed,
            top.angular_speed,
            top.kinetic_energy_j,
            top.ground_clearance_m,
            top.rim_clearance_m,
            int(top.abnormal_state)
        ]
    )


func _update_label() -> void:
    if label == null:
        return

    label.text = (
        "Physics: %d Hz\n"
        + "Time: %.2f s\n"
        + "Spin: %.1f RPM\n"
        + "Tilt: %.1f deg\n"
        + "Contacts: %d\n"
        + "Height: %.4f m\n"
        + "Speed: %.3f m/s\n"
        + "Kinetic E: %.6f J\n"
        + "Tip clearance: %.5f m\n"
        + "Rim clearance: %.5f m\n"
        + "Abnormal: %s"
    ) % [
        Engine.physics_ticks_per_second,
        top.elapsed,
        top.rpm,
        top.tilt_degrees,
        top.contact_count,
        top.global_position.y,
        top.linear_speed,
        top.kinetic_energy_j,
        top.ground_clearance_m,
        top.rim_clearance_m,
        str(top.abnormal_state)
    ]


func _export_csv() -> void:
    # One file per tick rate, so 60/120/240 Hz runs
    # can be compared side by side.
    var path: String = (
        "user://m02_rigidbody_%dhz.csv"
        % Engine.physics_ticks_per_second
    )

    var file := FileAccess.open(
        path,
        FileAccess.WRITE
    )

    if file == null:
        label.text = (
            "Export failed: %s"
            % error_string(
                FileAccess.get_open_error()
            )
        )
        return

    for line in samples:
        file.store_line(line)

    file.close()

    print(
        "Telemetry: ",
        ProjectSettings.globalize_path(path)
    )
