extends Node3D

const TopScript = preload("res://top.gd")

var top: DiagnosticTop
var status: Label

var running: bool = false


# ========================================
# Initialization
# ========================================

func _ready() -> void:

    var environment := WorldEnvironment.new()

    var settings := Environment.new()

    settings.background_mode = (
        Environment.BG_COLOR
    )

    settings.background_color = Color(
        0.06,
        0.08,
        0.12
    )

    environment.environment = settings

    add_child(environment)

    # Camera
    var camera := Camera3D.new()

    camera.position = Vector3(
        0.13,
        0.12,
        0.17
    )

    add_child(camera)

    camera.look_at(
        Vector3(0.0, 0.016, 0.0)
    )

    camera.current = true

    # Light
    var light := DirectionalLight3D.new()

    light.rotation_degrees = Vector3(
        -45.0,
        -30.0,
        0.0
    )

    add_child(light)

    # ====================================
    # Ground
    # ====================================

    var ground := StaticBody3D.new()

    ground.name = "Floor"

    var friction := PhysicsMaterial.new()

    friction.friction = 0.45
    friction.bounce = 0.0

    ground.physics_material_override = friction

    add_child(ground)

    # Thick slab (top surface at y = 0), as validated
    # in M0.2: a thin slab lets a deep contact tunnel
    # through to the far side.
    var shape_node := CollisionShape3D.new()

    var box := BoxShape3D.new()

    box.size = Vector3(
        0.7,
        0.2,
        0.7
    )

    shape_node.shape = box

    shape_node.position.y = -0.1

    ground.add_child(shape_node)

    # Ground visual
    var floor_mesh := MeshInstance3D.new()

    var visual_box := BoxMesh.new()

    visual_box.size = box.size

    floor_mesh.mesh = visual_box

    floor_mesh.position.y = -0.1

    ground.add_child(floor_mesh)

    # ====================================
    # Spinning top
    # ====================================

    top = TopScript.new()

    top.name = "DiagnosticTop"

    add_child(top)

    # ====================================
    # UI
    # ====================================

    var ui := CanvasLayer.new()

    add_child(ui)

    var panel := PanelContainer.new()

    panel.position = Vector2(20, 20)

    panel.custom_minimum_size = Vector2(
        350,
        0
    )

    ui.add_child(panel)

    var stack := VBoxContainer.new()

    panel.add_child(stack)

    var title := Label.new()

    title.text = (
        "SPIN ARENA | M0.3-A DIAGNOSTICS"
    )

    stack.add_child(title)

    status = Label.new()

    stack.add_child(status)

    # Launch
    var launch_button := Button.new()

    launch_button.text = (
        "Launch / Restart (900 RPM, 4 deg)"
    )

    launch_button.pressed.connect(_launch)

    stack.add_child(launch_button)

    # Reset
    var reset_button := Button.new()

    reset_button.text = "Reset"

    reset_button.pressed.connect(_reset)

    stack.add_child(reset_button)

    # Export
    var export_button := Button.new()

    export_button.text = (
        "Export per-step CSV + events"
    )

    export_button.pressed.connect(_export)

    stack.add_child(export_button)

    var note := Label.new()

    note.text = (
        "Logs every 120 Hz physics step.\n"
        + "No artificial stabilization added.\n"
        + "Tip/body contacts come from the engine;\n"
        + "rim crossing is geometric."
    )

    stack.add_child(note)


# ========================================
# Launch
# ========================================

func _launch() -> void:

    top.request_launch()

    running = true


# ========================================
# Reset
# ========================================

func _reset() -> void:

    running = false

    top.request_reset()


# ========================================
# Physics Update
# ========================================

func _physics_process(
    _delta: float
) -> void:

    if running and top.active:

        if (
            top.anomaly
            or top.time_s >= 120.0
            or (
                top.time_s > 1.0
                and top.last_rpm < 60.0
            )
        ):

            running = false

            top.active = false

            print(
                "M0.3-A complete: ",
                top.save_logs()
            )

    if status != null:

        status.text = (
            "t: %.3f s | steps: %d\n"
            + "RPM: %.2f | tilt: %.2f deg\n"
            + "contacts: %d (tip %d, body %d)\n"
            + "rim clearance: %.3f mm\n"
            + "CSV rows: %d | anomaly: %s"
        ) % [
            top.time_s,
            top.step_index,
            top.last_rpm,
            top.last_tilt,
            top.last_contact,
            top.last_tip_contacts,
            top.last_body_contacts,
            top.last_rim_clearance * 1000.0,
            top.lines.size(),
            str(top.anomaly)
        ]


# ========================================
# Export
# ========================================

func _export() -> void:

    print(
        top.save_logs()
    )
