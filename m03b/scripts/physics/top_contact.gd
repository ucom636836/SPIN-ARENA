class_name TopContact
extends RefCounted

# M1.3: contact between two tops from their geometry, not the engine's
# collision shapes (Jolt gives two upright cylinders side by side a single
# contact point on the upper or lower rim, 3.7 mm off the centre of mass,
# and the torque it adds tumbles them).
#
# For this contact each top is a union of rounded shapes: the body and the
# weight disc are flat discs swept by a sphere of half their thickness
# (rounded rims, same outer radius), the tip is a sphere. For every pair of
# parts the closest points of the two cores (discs or points) come from
# alternating projections; depth = sum of sweep radii - distance.
#
# Both tops' normal and Coulomb friction impulses are solved together with
# sequential impulses, as DiagnosticTop._solve_edge does for the arena.
# The first top callback of a step runs the step for both tops: each top's
# own start (folding the engine's changes, arena contacts), then the pair,
# then each top's finish (drag, sample, hand-over); the other top's
# callback of that step then does nothing. Writing the other top's state
# before its callback keeps every write ahead of the engine's handling of
# that body. The pair solve always runs in the order (a, b), so the result
# does not depend on which callback comes first.
const ITERATIONS: int = 8
const PROJECTIONS: int = 1000
# Pairs of parts whose bounding spheres are further apart than this plus
# what the two tops can close in one step are skipped.
const CULL_MARGIN: float = 0.001

var a: DiagnosticTop
var b: DiagnosticTop
var friction: float = 0.0
var bounce: float = 0.0
var _frame: int = -1


func _init(top_a: DiagnosticTop, top_b: DiagnosticTop, mu: float, e: float) -> void:
    a = top_a
    b = top_b
    friction = mu
    bounce = e


# True if this physics step has already been run for both tops.
func handled_this_frame(_me: DiagnosticTop) -> bool:
    return _frame == Engine.get_physics_frames()


# From the first callback of a step, after me.prepare_step: start the other
# top's step, solve the pair, finish the other top's step.
func run_pair(me: DiagnosticTop, state: PhysicsDirectBodyState3D) -> void:
    var other: DiagnosticTop = b if me == a else a
    if not other.active:
        return
    var other_state := PhysicsServer3D.body_get_direct_state(other.get_rid())
    if other_state == null:
        return
    _frame = Engine.get_physics_frames()
    other.prepare_step(other_state)
    if me == a:
        _solve(state, other_state)
    else:
        _solve(other_state, state)
    other.finish_step(other_state)

func _solve(sa: PhysicsDirectBodyState3D, sb: PhysicsDirectBodyState3D) -> void:
    var me: DiagnosticTop = a
    var other: DiagnosticTop = b
    var h: float = 1.0 / Engine.physics_ticks_per_second
    var rot_a: Basis = sa.transform.basis.orthonormalized()
    var rot_b: Basis = sb.transform.basis.orthonormalized()
    var com_a: Vector3 = sa.transform.origin + rot_a * me.center_of_mass
    var com_b: Vector3 = sb.transform.origin + rot_b * other.center_of_mass
    var inv_a: Basis = me.world_inverse(rot_a)
    var inv_b: Basis = other.world_inverse(rot_b)
    var m: float = DiagnosticTop.MASS
    var va: Vector3 = sa.linear_velocity
    var vb: Vector3 = sb.linear_velocity
    var dla := Vector3.ZERO
    var dlb := Vector3.ZERO
    var wa: Vector3 = me.contact_omega(rot_a, dla)
    var wb: Vector3 = other.contact_omega(rot_b, dlb)

    # Furthest the two tops can close in one step: centre speeds plus rim
    # speeds.
    var reach: float = ((va - vb).length() + wa.length() * DiagnosticTop.RADIUS
        + wb.length() * DiagnosticTop.RADIUS) * h + CULL_MARGIN
    var rows: Array[Dictionary] = []
    for pa in me.contact_parts(sa.transform.origin, rot_a.y):
        for pb in other.contact_parts(sb.transform.origin, rot_b.y):
            # Bounding spheres: a disc's radius, or a segment's half length.
            var bound: float = (maxf(float(pa.core_radius), float(pa.get("core_half", 0.0)))
                + float(pa.sweep)
                + maxf(float(pb.core_radius), float(pb.get("core_half", 0.0)))
                + float(pb.sweep))
            if Vector3(pa.center).distance_to(pb.center) > bound + reach:
                continue
            var hit: Dictionary = _closest(pa, pb)
            if hit.is_empty():
                continue
            var sep: float = -float(hit.depth)
            var n: Vector3 = hit.normal   # from b to a
            var point: Vector3 = hit.point
            var ra: Vector3 = point - com_a
            var rb: Vector3 = point - com_b
            var vrel: Vector3 = (va + wa.cross(ra)) - (vb + wb.cross(rb))
            var vn: float = vrel.dot(n)
            var target: float = 0.0
            if sep > DiagnosticTop.CONTACT_GAP:
                target = -sep / h
                # Meeting within this step: bounce now (see _solve_edge).
                if bounce > 0.0 and vn < -DiagnosticTop.EDGE_BOUNCE_THRESHOLD and vn * h < -sep:
                    target = maxf(target, -bounce * vn)
            elif vn < -DiagnosticTop.EDGE_BOUNCE_THRESHOLD:
                target = -bounce * vn
            # Far apart and not approaching fast enough to meet this step.
            if vn >= target and sep > DiagnosticTop.CONTACT_GAP:
                continue
            var kn: float = (2.0 / m + n.dot((inv_a * ra.cross(n)).cross(ra))
                + n.dot((inv_b * rb.cross(n)).cross(rb)))
            rows.append({"pa": pa.part, "pb": pb.part, "point": point, "n": n,
                "ra": ra, "rb": rb, "sep": sep, "depth": hit.depth, "target": target,
                "kn": kn, "v0": vrel, "jn": 0.0, "jt": Vector3.ZERO})
    if rows.is_empty():
        return

    for it in ITERATIONS:
        # Unchanged impulses and passes are skipped (see _solve_edge).
        var changed: bool = false
        for c in rows:
            var n: Vector3 = c.n
            var ra: Vector3 = c.ra
            var rb: Vector3 = c.rb
            var vn: float = ((va + wa.cross(ra)) - (vb + wb.cross(rb))).dot(n)
            var jn: float = maxf(0.0, c.jn + (c.target - vn) / c.kn)
            if jn != c.jn:
                changed = true
                var j: Vector3 = n * (jn - c.jn)
                c.jn = jn
                va += j / m
                vb -= j / m
                dla += ra.cross(j)
                dlb -= rb.cross(j)
                wa = me.contact_omega(rot_a, dla)
                wb = other.contact_omega(rot_b, dlb)

            if friction <= 0.0:
                continue
            var vrel: Vector3 = (va + wa.cross(ra)) - (vb + wb.cross(rb))
            var vt: Vector3 = vrel - n * vrel.dot(n)
            var vt_len: float = vt.length()
            if vt_len < 1e-12:
                continue
            var t: Vector3 = vt / vt_len
            var kt: float = (2.0 / m + t.dot((inv_a * ra.cross(t)).cross(ra))
                + t.dot((inv_b * rb.cross(t)).cross(rb)))
            var jt: Vector3 = c.jt - t * (vt_len / kt)
            var limit: float = friction * c.jn
            if jt.length() > limit:
                jt = jt.normalized() * limit if jt.length() > 0.0 else Vector3.ZERO
            if jt == c.jt:
                continue
            changed = true
            var jf: Vector3 = jt - c.jt
            c.jt = jt
            va += jf / m
            vb -= jf / m
            dla += ra.cross(jf)
            dlb -= rb.cross(jf)
            wa = me.contact_omega(rot_a, dla)
            wb = other.contact_omega(rot_b, dlb)
        if not changed:
            break

    # M2.1: depth beyond the arena's slop is removed by moving the two tops
    # apart along the normal, half each (equal masses: the pair's centre of
    # mass stays, no velocity is added), as _solve_edge does for the arena.
    # The step's finite rotation drives two curved surfaces in sustained
    # contact into each other a little every step, and target 0 never
    # lifts them back: rims rubbing at about 10 m/s sank 0.005 mm per step,
    # to 0.8 mm, in a battle.
    var shift := Vector3.ZERO   # of a relative to b
    for c in rows:
        var depth: float = float(c.depth) - shift.dot(c.n)
        if depth > DiagnosticTop.ARENA_SLOP:
            shift += c.n * (depth - DiagnosticTop.ARENA_SLOP)
    if shift != Vector3.ZERO:
        var xa: Transform3D = sa.transform
        xa.origin += shift * 0.5
        sa.transform = xa
        var xb: Transform3D = sb.transform
        xb.origin -= shift * 0.5
        sb.transform = xb

    var mine: Array[Dictionary] = []
    var theirs: Array[Dictionary] = []
    for c in rows:
        if c.sep > me.touch_tolerance and c.jn <= 0.0:
            continue
        var impulse: Vector3 = c.n * c.jn + c.jt
        mine.append({"part": c.pa, "other": String(other.name).to_lower(),
            "position": c.point, "collider_position": c.point, "normal": c.n,
            "velocity": c.v0, "separation": c.sep, "impulse": impulse})
        theirs.append({"part": c.pb, "other": String(me.name).to_lower(),
            "position": c.point, "collider_position": c.point, "normal": -c.n,
            "velocity": -c.v0, "separation": c.sep, "impulse": -impulse})

    me.apply_contact_change(sa, va - sa.linear_velocity, dla, mine)
    other.apply_contact_change(sb, vb - sb.linear_velocity, dlb, theirs)


# Closest points of two rounded parts: {depth, normal (from b to a), point
# midway between the two surfaces}; empty if the cores cannot be resolved.
func _closest(pa: Dictionary, pb: Dictionary) -> Dictionary:
    var qa: Vector3 = pa.center
    var qb: Vector3 = pb.center
    var last_moved: float = INF
    for k in PROJECTIONS:
        # Both from the previous pair (not b from a's new point), so the
        # result does not depend on which top is a: alternating in a fixed
        # order converges slowly for nearly parallel discs and stops at a
        # different point for a mirror-image pair.
        var na: Vector3 = _project(pa, qb)
        var nb: Vector3 = _project(pb, qa)
        var moved: float = na.distance_to(qa) + nb.distance_to(qb)
        qa = na
        qb = nb
        if moved < 1e-10:
            break
        # Vector3 is single precision: at the arena's coordinates (about
        # 0.05 m) one step is a few 1e-9 m, so a converged pair can keep
        # moving by a step or two and never pass the test above (M2: rim to
        # rim pairs ran all 1000 projections, converged after 20 to 40).
        # Below 0.1 um a move that no longer shrinks is that rounding.
        if moved < 1e-7 and moved >= last_moved:
            break
        last_moved = moved
    var d: Vector3 = qa - qb
    var dist: float = d.length()
    if dist < 1e-9:
        return {}
    var n: Vector3 = d / dist
    var depth: float = float(pa.sweep) + float(pb.sweep) - dist
    # Midway between the two surface points.
    var surf_a: Vector3 = qa - n * float(pa.sweep)
    var surf_b: Vector3 = qb + n * float(pb.sweep)
    return {"depth": depth, "normal": n, "point": (surf_a + surf_b) * 0.5}


# Nearest point of a part's core (a disc, a segment along the axis of half
# length core_half, or a point) to p.
static func _project(part: Dictionary, p: Vector3) -> Vector3:
    var c: Vector3 = part.center
    var r: float = part.core_radius
    if r <= 0.0:
        var half: float = part.get("core_half", 0.0)
        if half <= 0.0:
            return c
        var ax: Vector3 = part.axis
        return c + ax * clampf((p - c).dot(ax), -half, half)
    var axis: Vector3 = part.axis
    var q: Vector3 = p - axis * (p - c).dot(axis)
    var d: Vector3 = q - c
    if d.length() > r:
        q = c + d.normalized() * r
    return q
