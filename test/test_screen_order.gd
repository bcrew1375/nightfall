extends SceneTree

# Which of two overlapping screens is drawn in front: clearly nearer ones, else by the
# list. It doesn't change as the viewer looks round.

class BareScreen extends VRScreen:
	func _ready() -> void: pass
	func _process(_delta: float) -> void: pass

class Stability extends RefCounted:
	var centre: Variant = Transform3D(Basis(), Vector3(0, 1, 0))

class Owner extends Node3D:
	var screens: Array[VRScreen] = []
	var primary_screen: VRScreen
	var layout := ScreenLayout.new()
	var xr_camera: Camera3D
	var workspace_stability = Stability.new()

var owner: Owner

func _add(id: String, at: Vector3, desktop: Variant = null) -> VRScreen:
	var screen := BareScreen.new()
	screen.monitor_id = id
	screen.curvature = 0
	owner.add_child(screen)
	screen.global_position = Vector3(0, 1, 0) + at
	owner.screens.append(screen)
	if desktop is Vector2i:
		var monitor := ScreenLayout.MonitorSpec.new()
		monitor.id = id
		monitor.desktop_rect = Rect2i(desktop, Vector2i(2560, 1440))
		owner.layout.monitors.append(monitor)
	return screen

## The ids from front to back.
func _front_to_back() -> Array:
	var orders := ScreenOrder.orders(owner)
	var sorted := owner.screens.duplicate()
	sorted.sort_custom(func(a, b): return orders[a.get_instance_id()] > orders[b.get_instance_id()])
	var places := orders.values()
	places.sort()
	for i in places.size():
		assert(places[i] > 0 and places[i] + 1 < 997)
		# The primary's second layer fits in between.
		if i > 0: assert(places[i] - places[i - 1] >= 2)
	return sorted.map(func(screen): return String(screen.monitor_id))

func _init() -> void: _run.call_deferred()

func _run() -> void:
	owner = Owner.new()
	root.add_child(owner)
	owner.xr_camera = Camera3D.new()
	owner.add_child(owner.xr_camera)
	# As on a Quest 3: all 10 m away, the main one and the next overlapping.
	var browser := _add("browser-screen:1", Vector3(-10, 0, 0))
	var second := _add("v2", Vector3(6.2, 0.98, 7.78), Vector2i(5120, 0))
	var first := _add("v1", Vector3(9.836, 0.861, -1.516), Vector2i(2560, 0))
	var main_screen := _add("m0", Vector3(6.19, 1.114, -7.757), Vector2i(7680, 0))
	owner.primary_screen = main_screen
	var listed := ["m0", "v1", "v2", "browser-screen:1"]
	assert(_front_to_back() == listed, str(_front_to_back()))
	# Wherever the head goes, and in whatever order the screens were turned on.
	for at: Vector3 in [Vector3(0.3, 1.2, 0), Vector3(-0.4, 0.8, 0.5), Vector3(3, 1, -3), Vector3(9, 1, 0)]:
		owner.xr_camera.global_position = at
		assert(_front_to_back() == listed)
	owner.screens.reverse()
	assert(_front_to_back() == listed)
	# A little nearer doesn't count, clearly nearer does, also one off the end of the list.
	first.global_position = Vector3(0, 1, -9.6)
	assert(_front_to_back() == listed)
	first.global_position = Vector3(0, 1, -9.4)
	assert(_front_to_back() == ["v1", "m0", "v2", "browser-screen:1"], str(_front_to_back()))
	browser.global_position = Vector3(0, 1, -3)
	assert(_front_to_back() == ["browser-screen:1", "v1", "m0", "v2"])
	# Another main screen comes first instead.
	first.global_position = Vector3(0, 1, -10)
	browser.global_position = Vector3(-10, 1, 0)
	owner.primary_screen = second
	assert(_front_to_back() == ["v2", "v1", "m0", "browser-screen:1"], str(_front_to_back()))
	# What the layers get, worked out again when a screen is added in the same frame.
	assert(ScreenOrder.order_of(owner, second) > ScreenOrder.order_of(owner, first))
	var late := _add("v3", Vector3(0, 0, -2), Vector2i(9000, 0))
	assert(ScreenOrder.order_of(owner, late) > ScreenOrder.order_of(owner, second))
	await process_frame
	late.global_position = Vector3(0, 1, -10)
	await process_frame
	assert(ScreenOrder.order_of(owner, late) < ScreenOrder.order_of(owner, second))
	# Not placed yet: from the viewer.
	owner.workspace_stability.centre = null
	owner.xr_camera.global_position = Vector3(0, 1, 5)
	assert(_front_to_back().size() == 5)
	# The native renderer's layers go by it, and stay put as the head moves.
	owner.workspace_stability.centre = Transform3D(Basis(), Vector3(0, 1, 0))
	var renderer := NativeXrRendererManager.new(owner)
	for at: Vector3 in [Vector3(0.5, 1, 0), Vector3(-0.5, 1, 0)]:
		await process_frame
		owner.xr_camera.global_position = at
		assert(renderer._layer_geometry(second).sort_order == ScreenOrder.FRONT)
		assert(renderer._layer_geometry(first).sort_order < ScreenOrder.FRONT)
	print("All screen_order tests passed")
	quit()
