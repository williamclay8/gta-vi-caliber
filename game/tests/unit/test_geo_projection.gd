extends RefCounted
## Unit tests for GeoProjection. Validates the real-world → local-metre mapping
## that the whole city geometry is built on: get this wrong and every building
## lands in the wrong place.


func test_origin_maps_to_zero() -> bool:
	var proj := GeoProjection.new(25.7743, -80.1937)
	var p := proj.to_local(25.7743, -80.1937)
	return p.length() < 0.001


func test_one_degree_latitude_is_111km_north() -> bool:
	var proj := GeoProjection.new(0.0, 0.0)
	# One degree north of the equator origin → -Z (north), ~111.32 km.
	var p := proj.to_local(1.0, 0.0)
	var ok_axis := absf(p.x) < 0.001 and absf(p.y) < 0.001
	var ok_dist := absf(-p.z - GeoProjection.METRES_PER_DEG_LAT) < 1.0
	return ok_axis and ok_dist


func test_longitude_shrinks_with_latitude() -> bool:
	# A degree of longitude is ~111 km at the equator but shrinks with Miami's
	# latitude (cos 25.7743° ≈ 0.900). East is +X.
	var proj := GeoProjection.new(25.7743, -80.1937)
	var p := proj.to_local(25.7743, -80.1937 + 1.0)
	var expected := GeoProjection.METRES_PER_DEG_LAT * cos(deg_to_rad(25.7743))
	return p.z == 0.0 and absf(p.x - expected) < 1.0 and p.x < GeoProjection.METRES_PER_DEG_LAT


func test_east_is_positive_x_north_is_negative_z() -> bool:
	var proj := GeoProjection.new(25.7743, -80.1937)
	var north := proj.to_local(25.7843, -80.1937)
	var east := proj.to_local(25.7743, -80.1837)
	return north.z < 0.0 and absf(north.x) < 0.001 and east.x > 0.0 and absf(east.z) < 0.001


func test_inverse_round_trips() -> bool:
	var proj := GeoProjection.new(25.7743, -80.1937)
	var geo := Vector2(25.7781, -80.1901)
	var local := proj.to_local(geo.x, geo.y)
	var back := proj.to_geo(local)
	return absf(back.x - geo.x) < 1e-6 and absf(back.y - geo.y) < 1e-6


func test_to_local_2d_matches_3d() -> bool:
	var proj := GeoProjection.new(25.7743, -80.1937)
	var p3 := proj.to_local(25.7781, -80.1901)
	var p2 := proj.to_local_2d(25.7781, -80.1901)
	return absf(p2.x - p3.x) < 0.001 and absf(p2.y - p3.z) < 0.001
