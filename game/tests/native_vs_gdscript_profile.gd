extends SceneTree
## Headless script-call profiler for the native WorldCore modules versus local
## GDScript fallback kernels. Run with:
##   godot --headless --path game --script res://tests/native_vs_gdscript_profile.gd -- --iterations=200
##
## Output lines start with `native_profile` / `native_profile_compare` and are
## intended to be pasted into docs/profiles/2026-06-12_native_vs_gdscript.md.

const DEFAULT_BASE_ITERATIONS := 200
const WARMUP_ITERATIONS := 16
const TILE_ITERATION_MULTIPLIER := 4
const CROWD_ITERATION_MULTIPLIER := 50
const IMPOSTOR_ITERATION_MULTIPLIER := 200
const TRAFFIC_ITERATION_MULTIPLIER := 1000

const TILE_SIZE := 256.0
const TILE_LOAD_RADIUS := 800.0
const TILE_UNLOAD_RADIUS := 1100.0
const TILE_DIRECTION_BIAS := 0.8
const SPATIAL_CELL_SIZE := 8.0
const SPATIAL_AGENT_COUNT := 256
const SPATIAL_QUERY_COUNT := 32
const CROWD_MAX_FORCE := 8.0
const CROWD_MAX_SPEED := 6.0
const CROWD_NEIGHBOR_RADIUS := 4.0

var _had_error := false
var _score_less_callable: Callable


class GdSpatialHash:
	var cell_size := SPATIAL_CELL_SIZE
	var cells: Dictionary = {}
	var positions: Dictionary = {}

	func clear() -> void:
		cells.clear()
		positions.clear()

	func insert(id: int, xz: Vector2) -> void:
		if positions.has(id):
			var old_pos: Vector2 = positions[id]
			var old_cell := _cell_of(old_pos)
			var old_bucket: PackedInt32Array = cells.get(old_cell, PackedInt32Array())
			var old_index := old_bucket.find(id)
			if old_index >= 0:
				old_bucket.remove_at(old_index)
				cells[old_cell] = old_bucket

		var cell := _cell_of(xz)
		var bucket: PackedInt32Array = cells.get(cell, PackedInt32Array())
		bucket.append(id)
		cells[cell] = bucket
		positions[id] = xz

	func query_radius(xz: Vector2, radius: float) -> PackedInt32Array:
		var out := PackedInt32Array()
		if radius < 0.0:
			return out

		var min_cx := int(floor((xz.x - radius) / cell_size))
		var max_cx := int(floor((xz.x + radius) / cell_size))
		var min_cz := int(floor((xz.y - radius) / cell_size))
		var max_cz := int(floor((xz.y + radius) / cell_size))
		var radius_sq := radius * radius

		for cz in range(min_cz, max_cz + 1):
			for cx in range(min_cx, max_cx + 1):
				var bucket: PackedInt32Array = cells.get(Vector2i(cx, cz), PackedInt32Array())
				for id in bucket:
					if not positions.has(id):
						continue
					var pos: Vector2 = positions[id]
					if pos.distance_squared_to(xz) <= radius_sq:
						out.append(id)
		return out

	func size() -> int:
		return positions.size()

	func _cell_of(xz: Vector2) -> Vector2i:
		return Vector2i(int(floor(xz.x / cell_size)), int(floor(xz.y / cell_size)))


func _initialize() -> void:
	_score_less_callable = Callable(self, "_score_vector3_less")
	var base_iterations := _read_base_iterations()
	print("native_profile_info base_iterations=%d status=begin" % base_iterations)

	_bench_tile_streamer(base_iterations * TILE_ITERATION_MULTIPLIER)
	_bench_spatial_hash(base_iterations)
	_bench_crowd_steering(base_iterations * CROWD_ITERATION_MULTIPLIER)
	_bench_impostor(base_iterations * IMPOSTOR_ITERATION_MULTIPLIER)
	_bench_traffic_model(base_iterations * TRAFFIC_ITERATION_MULTIPLIER)

	print("native_profile_info status=end exit=%d" % (1 if _had_error else 0))
	quit(1 if _had_error else 0)


func _read_base_iterations() -> int:
	var iterations := DEFAULT_BASE_ITERATIONS
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--iterations="):
			var raw := arg.substr("--iterations=".length())
			if raw.is_valid_int():
				iterations = max(1, raw.to_int())
	return iterations


func _bench_tile_streamer(iterations: int) -> void:
	var cams := PackedVector2Array()
	var velocities := PackedVector2Array()
	for i in range(64):
		cams.append(Vector2(float((i * 73) % 4096) - 2048.0, float((i * 97) % 4096) - 2048.0))
		velocities.append(Vector2(float((i % 9) - 4), float(((i * 3) % 11) - 5)).normalized())

	var resident: Array[Vector2i] = []
	for z in range(-5, 6):
		for x in range(-5, 6):
			resident.append(Vector2i(x, z))

	_run_tile_streamer_gd(_warmup_count(iterations), cams, velocities, resident)
	var gd_start := Time.get_ticks_usec()
	var gd_checksum := _run_tile_streamer_gd(iterations, cams, velocities, resident)
	var gd_elapsed := Time.get_ticks_usec() - gd_start
	_emit_result("TileStreamer", "gdscript", "ok", iterations, gd_elapsed, gd_checksum, "")

	if not ClassDB.class_exists("TileStreamer"):
		_emit_skip("TileStreamer", "native", "class_absent")
		return

	var ts: Object = ClassDB.instantiate("TileStreamer")
	ts.set("tile_size", TILE_SIZE)
	ts.set("load_radius", TILE_LOAD_RADIUS)
	ts.set("unload_radius", TILE_UNLOAD_RADIUS)
	ts.set("direction_bias", TILE_DIRECTION_BIAS)
	if not _tile_streamer_native_matches(ts, resident):
		_emit_skip("TileStreamer", "native", "parity_failed")
		_had_error = true
		return

	_run_tile_streamer_native(ts, _warmup_count(iterations), cams, velocities, resident)
	var native_start := Time.get_ticks_usec()
	var native_checksum := _run_tile_streamer_native(ts, iterations, cams, velocities, resident)
	var native_elapsed := Time.get_ticks_usec() - native_start
	_emit_result("TileStreamer", "native", "ok", iterations, native_elapsed, native_checksum, "")
	_emit_compare("TileStreamer", iterations, gd_elapsed, native_elapsed)


func _bench_spatial_hash(iterations: int) -> void:
	var positions := PackedVector2Array()
	var queries := PackedVector2Array()
	for i in range(SPATIAL_AGENT_COUNT):
		positions.append(
			Vector2(float((i * 37) % 257) - 128.0, float((i * 53) % 263) - 131.0) * 0.75
		)
	for i in range(SPATIAL_QUERY_COUNT):
		queries.append(Vector2(float((i * 41) % 193) - 96.0, float((i * 29) % 197) - 98.0) * 0.65)

	_run_spatial_hash_gd(_warmup_count(iterations), positions, queries)
	var gd_start := Time.get_ticks_usec()
	var gd_checksum := _run_spatial_hash_gd(iterations, positions, queries)
	var gd_elapsed := Time.get_ticks_usec() - gd_start
	_emit_result("SpatialHash", "gdscript", "ok", iterations, gd_elapsed, gd_checksum, "")

	if not ClassDB.class_exists("SpatialHash"):
		_emit_skip("SpatialHash", "native", "class_absent")
		return

	var hash: Object = ClassDB.instantiate("SpatialHash")
	hash.set("cell_size", SPATIAL_CELL_SIZE)
	if not _spatial_hash_native_matches(hash):
		_emit_skip("SpatialHash", "native", "parity_failed")
		_had_error = true
		return

	_run_spatial_hash_native(hash, _warmup_count(iterations), positions, queries)
	var native_start := Time.get_ticks_usec()
	var native_checksum := _run_spatial_hash_native(hash, iterations, positions, queries)
	var native_elapsed := Time.get_ticks_usec() - native_start
	_emit_result("SpatialHash", "native", "ok", iterations, native_elapsed, native_checksum, "")
	_emit_compare("SpatialHash", iterations, gd_elapsed, native_elapsed)


func _bench_crowd_steering(iterations: int) -> void:
	var neighbor_positions := PackedVector2Array()
	var neighbor_velocities := PackedVector2Array()
	var obstacle_positions := PackedVector2Array()
	var obstacle_radii := PackedFloat32Array()
	for i in range(16):
		neighbor_positions.append(Vector2(cos(float(i) * 0.73), sin(float(i) * 0.73)) * 3.0)
		neighbor_velocities.append(Vector2(sin(float(i) * 0.41), cos(float(i) * 0.41)))
	for i in range(5):
		obstacle_positions.append(Vector2(float(i) * 1.7 - 3.0, float((i * 2) % 5) - 2.0))
		obstacle_radii.append(1.0 + float(i % 3) * 0.35)

	_run_crowd_steering_gd(
		_warmup_count(iterations),
		neighbor_positions,
		neighbor_velocities,
		obstacle_positions,
		obstacle_radii
	)
	var gd_start := Time.get_ticks_usec()
	var gd_checksum := _run_crowd_steering_gd(
		iterations, neighbor_positions, neighbor_velocities, obstacle_positions, obstacle_radii
	)
	var gd_elapsed := Time.get_ticks_usec() - gd_start
	_emit_result("CrowdSteering", "gdscript", "ok", iterations, gd_elapsed, gd_checksum, "")

	if not ClassDB.class_exists("CrowdSteering"):
		_emit_skip("CrowdSteering", "native", "class_absent")
		return

	var steering: Object = ClassDB.instantiate("CrowdSteering")
	steering.set("separation_weight", 1.5)
	steering.set("alignment_weight", 1.0)
	steering.set("cohesion_weight", 1.0)
	steering.set("neighbor_radius", CROWD_NEIGHBOR_RADIUS)
	steering.set("max_force", CROWD_MAX_FORCE)
	steering.set("max_speed", CROWD_MAX_SPEED)
	if not _crowd_steering_native_matches(
		steering, neighbor_positions, neighbor_velocities, obstacle_positions, obstacle_radii
	):
		_emit_skip("CrowdSteering", "native", "parity_failed")
		_had_error = true
		return

	_run_crowd_steering_native(
		steering,
		_warmup_count(iterations),
		neighbor_positions,
		neighbor_velocities,
		obstacle_positions,
		obstacle_radii
	)
	var native_start := Time.get_ticks_usec()
	var native_checksum := _run_crowd_steering_native(
		steering,
		iterations,
		neighbor_positions,
		neighbor_velocities,
		obstacle_positions,
		obstacle_radii
	)
	var native_elapsed := Time.get_ticks_usec() - native_start
	_emit_result("CrowdSteering", "native", "ok", iterations, native_elapsed, native_checksum, "")
	_emit_compare("CrowdSteering", iterations, gd_elapsed, native_elapsed)


func _bench_impostor(iterations: int) -> void:
	var view_dirs := PackedVector3Array()
	for i in range(64):
		view_dirs.append(
			Vector3(sin(float(i) * 0.37), cos(float(i) * 0.29), sin(float(i) * 0.53 + 0.4))
		)

	_run_impostor_gd(_warmup_count(iterations), view_dirs)
	var gd_start := Time.get_ticks_usec()
	var gd_checksum := _run_impostor_gd(iterations, view_dirs)
	var gd_elapsed := Time.get_ticks_usec() - gd_start
	_emit_result("Impostor", "gdscript", "ok", iterations, gd_elapsed, gd_checksum, "")

	if not ClassDB.class_exists("Impostor"):
		_emit_skip("Impostor", "native", "class_absent")
		return

	var impostor: Object = ClassDB.instantiate("Impostor")
	impostor.set("grid_size", 8)
	impostor.set("fov_y_degrees", 60.0)
	impostor.set("viewport_height", 1080.0)
	impostor.set("switch_threshold_px", 32.0)
	if not _impostor_native_matches(impostor):
		_emit_skip("Impostor", "native", "parity_failed")
		_had_error = true
		return

	_run_impostor_native(impostor, _warmup_count(iterations), view_dirs)
	var native_start := Time.get_ticks_usec()
	var native_checksum := _run_impostor_native(impostor, iterations, view_dirs)
	var native_elapsed := Time.get_ticks_usec() - native_start
	_emit_result("Impostor", "native", "ok", iterations, native_elapsed, native_checksum, "")
	_emit_compare("Impostor", iterations, gd_elapsed, native_elapsed)


func _bench_traffic_model(iterations: int) -> void:
	_run_traffic_model_gd(_warmup_count(iterations))
	var gd_start := Time.get_ticks_usec()
	var gd_checksum := _run_traffic_model_gd(iterations)
	var gd_elapsed := Time.get_ticks_usec() - gd_start
	_emit_result("TrafficModel", "gdscript", "ok", iterations, gd_elapsed, gd_checksum, "")

	if not ClassDB.class_exists("TrafficModel"):
		_emit_skip("TrafficModel", "native", "class_absent")
		return

	var traffic: Object = ClassDB.instantiate("TrafficModel")
	traffic.set("desired_speed", 30.0)
	traffic.set("max_accel", 1.5)
	traffic.set("comfort_decel", 2.0)
	traffic.set("min_gap", 2.0)
	traffic.set("time_headway", 1.5)
	if not _traffic_model_native_matches(traffic):
		_emit_skip("TrafficModel", "native", "parity_failed")
		_had_error = true
		return

	_run_traffic_model_native(traffic, _warmup_count(iterations))
	var native_start := Time.get_ticks_usec()
	var native_checksum := _run_traffic_model_native(traffic, iterations)
	var native_elapsed := Time.get_ticks_usec() - native_start
	_emit_result("TrafficModel", "native", "ok", iterations, native_elapsed, native_checksum, "")
	_emit_compare("TrafficModel", iterations, gd_elapsed, native_elapsed)


func _run_tile_streamer_gd(
	iterations: int,
	cams: PackedVector2Array,
	velocities: PackedVector2Array,
	resident: Array[Vector2i]
) -> float:
	var checksum := 0.0
	for i in range(iterations):
		var sample := i % cams.size()
		var desired := _gd_desired_tiles(
			cams[sample], velocities[sample], TILE_SIZE, TILE_LOAD_RADIUS, TILE_DIRECTION_BIAS
		)
		var drop := _gd_tiles_to_unload(resident, cams[sample], TILE_SIZE, TILE_UNLOAD_RADIUS)
		checksum += _checksum_tiles(desired) + _checksum_tiles(drop) + float(desired.size())
	return checksum


func _run_tile_streamer_native(
	ts: Object,
	iterations: int,
	cams: PackedVector2Array,
	velocities: PackedVector2Array,
	resident: Array[Vector2i]
) -> float:
	var checksum := 0.0
	for i in range(iterations):
		var sample := i % cams.size()
		var desired: Array = ts.call("desired_tiles", cams[sample], velocities[sample])
		var drop: Array = ts.call("tiles_to_unload", resident, cams[sample])
		checksum += _checksum_tiles(desired) + _checksum_tiles(drop) + float(desired.size())
	return checksum


func _run_spatial_hash_gd(
	iterations: int, positions: PackedVector2Array, queries: PackedVector2Array
) -> float:
	var hash := GdSpatialHash.new()
	var checksum := 0.0
	for i in range(iterations):
		hash.clear()
		for id in range(positions.size()):
			hash.insert(id, positions[id])
		for q in range(queries.size()):
			var ids := hash.query_radius(queries[(q + i) % queries.size()], 6.0)
			checksum += _checksum_ids(ids)
		checksum += float(hash.size())
	return checksum


func _run_spatial_hash_native(
	hash: Object, iterations: int, positions: PackedVector2Array, queries: PackedVector2Array
) -> float:
	var checksum := 0.0
	for i in range(iterations):
		hash.call("clear")
		for id in range(positions.size()):
			hash.call("insert", id, positions[id])
		for q in range(queries.size()):
			var ids: PackedInt32Array = hash.call(
				"query_radius", queries[(q + i) % queries.size()], 6.0
			)
			checksum += _checksum_ids(ids)
		checksum += float(int(hash.call("size")))
	return checksum


func _run_crowd_steering_gd(
	iterations: int,
	neighbor_positions: PackedVector2Array,
	neighbor_velocities: PackedVector2Array,
	obstacle_positions: PackedVector2Array,
	obstacle_radii: PackedFloat32Array
) -> float:
	var checksum := 0.0
	for i in range(iterations):
		var self_pos := Vector2(float((i % 31) - 15) * 0.07, float((i % 17) - 8) * 0.09)
		var self_vel := Vector2(float((i % 7) - 3) * 0.11, float((i % 5) - 2) * 0.13)
		var steer := _gd_crowd_steer(self_pos, self_vel, neighbor_positions, neighbor_velocities)
		var arrive := _gd_crowd_arrive(self_pos, self_vel, Vector2(50.0, -8.0), 5.0)
		var avoid := _gd_crowd_avoid(self_pos, obstacle_positions, obstacle_radii, 1.0)
		checksum += _checksum_vector2(steer) + _checksum_vector2(arrive) + _checksum_vector2(avoid)
	return checksum


func _run_crowd_steering_native(
	steering: Object,
	iterations: int,
	neighbor_positions: PackedVector2Array,
	neighbor_velocities: PackedVector2Array,
	obstacle_positions: PackedVector2Array,
	obstacle_radii: PackedFloat32Array
) -> float:
	var checksum := 0.0
	for i in range(iterations):
		var self_pos := Vector2(float((i % 31) - 15) * 0.07, float((i % 17) - 8) * 0.09)
		var self_vel := Vector2(float((i % 7) - 3) * 0.11, float((i % 5) - 2) * 0.13)
		var steer: Vector2 = steering.call(
			"steer", self_pos, self_vel, neighbor_positions, neighbor_velocities
		)
		var arrive: Vector2 = steering.call("arrive", self_pos, self_vel, Vector2(50.0, -8.0), 5.0)
		var avoid: Vector2 = steering.call(
			"avoid", self_pos, obstacle_positions, obstacle_radii, 1.0
		)
		checksum += _checksum_vector2(steer) + _checksum_vector2(arrive) + _checksum_vector2(avoid)
	return checksum


func _run_impostor_gd(iterations: int, view_dirs: PackedVector3Array) -> float:
	var checksum := 0.0
	for i in range(iterations):
		var view_dir := view_dirs[i % view_dirs.size()]
		var distance := 30.0 + float(i % 997) * 0.75
		var cell := _gd_impostor_atlas_cell_for_view(view_dir, 8)
		var radius_px := _gd_impostor_projected_radius_px(10.0, distance, deg_to_rad(60.0), 1080.0)
		var should_swap := _gd_impostor_should_impostor(
			10.0, distance, deg_to_rad(60.0), 1080.0, 32.0
		)
		checksum += float(cell.x * 17 + cell.y * 31) + radius_px + (7.0 if should_swap else 0.0)
	return checksum


func _run_impostor_native(
	impostor: Object, iterations: int, view_dirs: PackedVector3Array
) -> float:
	var checksum := 0.0
	for i in range(iterations):
		var view_dir := view_dirs[i % view_dirs.size()]
		var distance := 30.0 + float(i % 997) * 0.75
		var cell: Vector2i = impostor.call("atlas_cell_for_view", view_dir)
		var radius_px: float = impostor.call("projected_radius_px", 10.0, distance)
		var should_swap: bool = impostor.call("should_impostor", 10.0, distance)
		checksum += float(cell.x * 17 + cell.y * 31) + radius_px + (7.0 if should_swap else 0.0)
	return checksum


func _run_traffic_model_gd(iterations: int) -> float:
	var checksum := 0.0
	for i in range(iterations):
		var speed := 3.0 + float(i % 70) * 0.4
		var gap := 4.0 + float((i * 37) % 400)
		var leader_speed := 2.0 + float((i * 19) % 60) * 0.45
		checksum += _gd_traffic_acceleration(speed, gap, leader_speed, 30.0, 1.5, 2.0, 2.0, 1.5)
	return checksum


func _run_traffic_model_native(traffic: Object, iterations: int) -> float:
	var checksum := 0.0
	for i in range(iterations):
		var speed := 3.0 + float(i % 70) * 0.4
		var gap := 4.0 + float((i * 37) % 400)
		var leader_speed := 2.0 + float((i * 19) % 60) * 0.45
		checksum += traffic.call("acceleration", speed, gap, leader_speed)
	return checksum


func _tile_streamer_native_matches(ts: Object, resident: Array[Vector2i]) -> bool:
	var sample_cam := Vector2(128.0, 128.0)
	var sample_velocity := Vector2(10.0, 0.0)
	if (
		ts.call("world_to_tile", Vector2(257.0, 0.0))
		!= _gd_world_to_tile(Vector2(257.0, 0.0), TILE_SIZE)
	):
		return false

	var native_desired: Array = ts.call("desired_tiles", sample_cam, sample_velocity)
	var gd_desired := _gd_desired_tiles(
		sample_cam, sample_velocity, TILE_SIZE, TILE_LOAD_RADIUS, TILE_DIRECTION_BIAS
	)
	if native_desired.size() != gd_desired.size():
		return false
	if native_desired.is_empty() or native_desired[0] != gd_desired[0]:
		return false

	var native_drop: Array = ts.call("tiles_to_unload", resident, sample_cam)
	var gd_drop := _gd_tiles_to_unload(resident, sample_cam, TILE_SIZE, TILE_UNLOAD_RADIUS)
	return native_drop.size() == gd_drop.size()


func _spatial_hash_native_matches(hash: Object) -> bool:
	var gd_hash := GdSpatialHash.new()
	hash.call("clear")
	for id in range(8):
		var pos := Vector2(float(id) * 2.25, float((id * 3) % 7) * 1.5)
		gd_hash.insert(id, pos)
		hash.call("insert", id, pos)

	var native_ids: PackedInt32Array = hash.call("query_radius", Vector2(4.0, 3.0), 5.0)
	var gd_ids := gd_hash.query_radius(Vector2(4.0, 3.0), 5.0)
	return native_ids.size() == gd_ids.size() and _checksum_ids(native_ids) == _checksum_ids(gd_ids)


func _crowd_steering_native_matches(
	steering: Object,
	neighbor_positions: PackedVector2Array,
	neighbor_velocities: PackedVector2Array,
	obstacle_positions: PackedVector2Array,
	obstacle_radii: PackedFloat32Array
) -> bool:
	var self_pos := Vector2(0.1, -0.2)
	var self_vel := Vector2(0.3, -0.1)
	var native_steer: Vector2 = steering.call(
		"steer", self_pos, self_vel, neighbor_positions, neighbor_velocities
	)
	var gd_steer := _gd_crowd_steer(self_pos, self_vel, neighbor_positions, neighbor_velocities)
	var native_arrive: Vector2 = steering.call(
		"arrive", self_pos, self_vel, Vector2(50.0, -8.0), 5.0
	)
	var gd_arrive := _gd_crowd_arrive(self_pos, self_vel, Vector2(50.0, -8.0), 5.0)
	var native_avoid: Vector2 = steering.call(
		"avoid", self_pos, obstacle_positions, obstacle_radii, 1.0
	)
	var gd_avoid := _gd_crowd_avoid(self_pos, obstacle_positions, obstacle_radii, 1.0)
	return (
		native_steer.distance_to(gd_steer) < 0.001
		and native_arrive.distance_to(gd_arrive) < 0.001
		and native_avoid.distance_to(gd_avoid) < 0.001
	)


func _impostor_native_matches(impostor: Object) -> bool:
	var view_dir := Vector3(0.25, 0.8, -0.4)
	var native_cell: Vector2i = impostor.call("atlas_cell_for_view", view_dir)
	var gd_cell := _gd_impostor_atlas_cell_for_view(view_dir, 8)
	var native_px: float = impostor.call("projected_radius_px", 10.0, 500.0)
	var gd_px := _gd_impostor_projected_radius_px(10.0, 500.0, deg_to_rad(60.0), 1080.0)
	var native_swap: bool = impostor.call("should_impostor", 10.0, 500.0)
	var gd_swap := _gd_impostor_should_impostor(10.0, 500.0, deg_to_rad(60.0), 1080.0, 32.0)
	return native_cell == gd_cell and absf(native_px - gd_px) < 0.001 and native_swap == gd_swap


func _traffic_model_native_matches(traffic: Object) -> bool:
	var native_clear: float = traffic.call("acceleration", 5.0, 1000.0, 30.0)
	var gd_clear := _gd_traffic_acceleration(5.0, 1000.0, 30.0, 30.0, 1.5, 2.0, 2.0, 1.5)
	var native_brake: float = traffic.call("acceleration", 20.0, 5.0, 0.0)
	var gd_brake := _gd_traffic_acceleration(20.0, 5.0, 0.0, 30.0, 1.5, 2.0, 2.0, 1.5)
	return absf(native_clear - gd_clear) < 0.001 and absf(native_brake - gd_brake) < 0.001


func _gd_world_to_tile(world_xz: Vector2, tile_size: float) -> Vector2i:
	return Vector2i(int(floor(world_xz.x / tile_size)), int(floor(world_xz.y / tile_size)))


func _gd_tile_center(tile: Vector2i, tile_size: float) -> Vector2:
	return Vector2((float(tile.x) + 0.5) * tile_size, (float(tile.y) + 0.5) * tile_size)


func _gd_desired_tiles(
	cam_xz: Vector2, velocity_xz: Vector2, tile_size: float, load_radius: float, bias: float
) -> Array[Vector2i]:
	var scored: Array[Vector3] = []
	var center := _gd_world_to_tile(cam_xz, tile_size)
	var reach := int(ceil(load_radius / tile_size)) + 1
	var speed := velocity_xz.length()
	var moving := speed > 0.000001
	var direction := velocity_xz / speed if moving else Vector2.ZERO
	var clamped_bias := clampf(bias, 0.0, 0.95)

	for dz in range(-reach, reach + 1):
		for dx in range(-reach, reach + 1):
			var tile := Vector2i(center.x + dx, center.y + dz)
			var offset := _gd_tile_center(tile, tile_size) - cam_xz
			var dist := offset.length()
			if dist > load_radius:
				continue
			var fdot := offset.dot(direction) / dist if dist > 0.000001 else 0.0
			var score := dist * (1.0 - clamped_bias * fdot) if moving else dist
			scored.append(Vector3(score, float(tile.x), float(tile.y)))

	scored.sort_custom(_score_less_callable)
	var out: Array[Vector2i] = []
	for item in scored:
		out.append(Vector2i(int(item.y), int(item.z)))
	return out


func _gd_tiles_to_unload(
	resident: Array[Vector2i], cam_xz: Vector2, tile_size: float, unload_radius: float
) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for tile in resident:
		if _gd_tile_center(tile, tile_size).distance_to(cam_xz) > unload_radius:
			out.append(tile)
	return out


func _score_vector3_less(a: Vector3, b: Vector3) -> bool:
	return a.x < b.x


func _gd_crowd_steer(
	self_pos: Vector2,
	_self_vel: Vector2,
	neighbor_positions: PackedVector2Array,
	neighbor_velocities: PackedVector2Array
) -> Vector2:
	var separation := _gd_crowd_separation(self_pos, neighbor_positions, CROWD_NEIGHBOR_RADIUS)
	var alignment := _gd_crowd_alignment(neighbor_positions.size(), neighbor_velocities)
	var cohesion := _gd_crowd_cohesion(self_pos, neighbor_positions)
	var force := separation * 1.5 + alignment + cohesion
	return _clamp_vector2(force, CROWD_MAX_FORCE)


func _gd_crowd_separation(
	self_pos: Vector2, neighbor_positions: PackedVector2Array, radius: float
) -> Vector2:
	var force := Vector2.ZERO
	var count := 0
	for pos in neighbor_positions:
		var delta := self_pos - pos
		var dist := delta.length()
		if dist > 0.000001 and dist < radius:
			force += delta.normalized() / dist
			count += 1
	if count > 0:
		force /= float(count)
	return force


func _gd_crowd_alignment(position_count: int, neighbor_velocities: PackedVector2Array) -> Vector2:
	var paired: int = min(position_count, neighbor_velocities.size())
	if paired == 0:
		return Vector2.ZERO
	var avg := Vector2.ZERO
	for i in range(paired):
		avg += neighbor_velocities[i]
	return avg / float(paired)


func _gd_crowd_cohesion(self_pos: Vector2, neighbor_positions: PackedVector2Array) -> Vector2:
	if neighbor_positions.is_empty():
		return Vector2.ZERO
	var center := Vector2.ZERO
	for pos in neighbor_positions:
		center += pos
	return center / float(neighbor_positions.size()) - self_pos


func _gd_crowd_arrive(
	self_pos: Vector2, self_vel: Vector2, target: Vector2, slow_radius: float
) -> Vector2:
	var to_target := target - self_pos
	var dist := to_target.length()
	if dist < 0.000001:
		return _clamp_vector2(-self_vel, CROWD_MAX_FORCE)
	var speed := CROWD_MAX_SPEED
	if slow_radius > 0.000001 and dist < slow_radius:
		speed = CROWD_MAX_SPEED * (dist / slow_radius)
	var desired := to_target.normalized() * speed
	return _clamp_vector2(desired - self_vel, CROWD_MAX_FORCE)


func _gd_crowd_avoid(
	self_pos: Vector2,
	obstacle_positions: PackedVector2Array,
	obstacle_radii: PackedFloat32Array,
	margin: float
) -> Vector2:
	var force := Vector2.ZERO
	var count: int = min(obstacle_positions.size(), obstacle_radii.size())
	for i in range(count):
		var safe := float(obstacle_radii[i]) + margin
		if safe <= 0.000001:
			continue
		var delta := self_pos - obstacle_positions[i]
		var dist := delta.length()
		if dist <= 0.000001:
			force += Vector2.RIGHT
		elif dist < safe:
			force += delta.normalized() * ((safe - dist) / safe)
	return _clamp_vector2(force, CROWD_MAX_FORCE)


func _gd_impostor_atlas_cell_for_view(view_dir: Vector3, grid_size: int) -> Vector2i:
	var uv := _gd_impostor_octa_encode(view_dir)
	return Vector2i(
		clamp(int(floor(uv.x * float(grid_size))), 0, grid_size - 1),
		clamp(int(floor(uv.y * float(grid_size))), 0, grid_size - 1)
	)


func _gd_impostor_octa_encode(view_dir: Vector3) -> Vector2:
	var l1 := absf(view_dir.x) + absf(view_dir.y) + absf(view_dir.z)
	if l1 < 0.000000000001:
		return Vector2(0.5, 0.5)
	var x := view_dir.x / l1
	var y := view_dir.y / l1
	var z := view_dir.z / l1
	if y < 0.0:
		var ox := (1.0 - absf(z)) * (1.0 if x >= 0.0 else -1.0)
		var oz := (1.0 - absf(x)) * (1.0 if z >= 0.0 else -1.0)
		x = ox
		z = oz
	return Vector2(x * 0.5 + 0.5, z * 0.5 + 0.5)


func _gd_impostor_projected_radius_px(
	radius: float, distance: float, fov_y_rad: float, viewport_height: float
) -> float:
	if distance <= 0.000001:
		return viewport_height
	var half_extent := distance * tan(fov_y_rad * 0.5)
	if half_extent <= 0.000000001:
		return viewport_height
	return (radius / half_extent) * (viewport_height * 0.5)


func _gd_impostor_should_impostor(
	radius: float, distance: float, fov_y_rad: float, viewport_height: float, threshold_px: float
) -> bool:
	return (
		_gd_impostor_projected_radius_px(radius, distance, fov_y_rad, viewport_height)
		< threshold_px
	)


func _gd_traffic_acceleration(
	speed: float,
	gap: float,
	leader_speed: float,
	desired_speed: float,
	max_accel: float,
	comfort_decel: float,
	min_gap: float,
	time_headway: float
) -> float:
	var desired := desired_speed if desired_speed > 0.000001 else 0.000001
	var free_term := 1.0 - pow(speed / desired, 4.0)
	var interaction := 0.0
	if gap > 0.000001:
		var brake_product := max_accel * comfort_decel
		var brake_denom := 2.0 * sqrt(brake_product) if brake_product > 0.000000000001 else 0.0
		var approach := (
			speed * (speed - leader_speed) / brake_denom if brake_denom > 0.000000001 else 0.0
		)
		var desired_gap: float = min_gap + max(0.0, speed * time_headway + approach)
		var ratio: float = desired_gap / gap
		interaction = ratio * ratio
	else:
		interaction = 1000000.0
	return max_accel * (free_term - interaction)


func _clamp_vector2(value: Vector2, max_length: float) -> Vector2:
	if max_length <= 0.0:
		return Vector2.ZERO
	var length := value.length()
	if length > max_length and length > 0.000000001:
		return value * max_length / length
	return value


func _checksum_tiles(tiles: Array) -> float:
	var checksum := 0.0
	for tile: Vector2i in tiles:
		checksum += float(tile.x * 31 + tile.y * 17)
	return checksum


func _checksum_ids(ids: PackedInt32Array) -> float:
	var checksum := 0.0
	for id in ids:
		checksum += float(id * 37 + id * id)
	return checksum


func _checksum_vector2(value: Vector2) -> float:
	return value.x * 31.0 + value.y * 17.0


func _warmup_count(iterations: int) -> int:
	return min(iterations, WARMUP_ITERATIONS)


func _emit_result(
	module_name: String,
	impl: String,
	status: String,
	iterations: int,
	elapsed_us: int,
	checksum: float,
	reason: String
) -> void:
	var avg_us := float(elapsed_us) / float(max(1, iterations))
	var parts := PackedStringArray(
		[
			"native_profile",
			"module=%s" % module_name,
			"impl=%s" % impl,
			"status=%s" % status,
			"iterations=%d" % iterations,
			"total_us=%d" % elapsed_us,
			"avg_us=%.3f" % avg_us,
			"checksum=%.6f" % checksum,
		]
	)
	if not reason.is_empty():
		parts.append("reason=%s" % reason)
	print(" ".join(parts))


func _emit_skip(module_name: String, impl: String, reason: String) -> void:
	print("native_profile module=%s impl=%s status=skipped reason=%s" % [module_name, impl, reason])


func _emit_compare(
	module_name: String, iterations: int, gd_elapsed_us: int, native_elapsed_us: int
) -> void:
	var gd_avg_us := float(gd_elapsed_us) / float(max(1, iterations))
	var native_avg_us := float(native_elapsed_us) / float(max(1, iterations))
	var speedup := gd_avg_us / native_avg_us if native_avg_us > 0.0 else 0.0
	print(
		(
			(
				"native_profile_compare module=%s iterations=%d gdscript_avg_us=%.3f "
				+ "native_avg_us=%.3f native_speedup=%.3f"
			)
			% [module_name, iterations, gd_avg_us, native_avg_us, speedup]
		)
	)
