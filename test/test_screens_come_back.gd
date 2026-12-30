extends "res://test/test_screen_twist_persistence.gd"
## Screens are where they were left after a disconnect, a restart of the app and a change of
## host; not one that was closed; and none starts behind the viewer (Around You).

const FRAME := Vector2i(2560, 4320)

## The host's settings aren't what is tested, but the screens are made for real.
class Making extends QuietSettings:
	func apply_screen_layout(layout): real.apply_screen_layout(layout)
	var real: SettingsController

## As main.gd: new ones come up next to the last in the row, and a new main screen is saved.
class Row extends Fixture:
	var state_manager: StateManager
	func set_primary_screen(screen):
		primary_screen = screen
		state_manager.save_host_state()
	func add_screen(id, _x = 0, _primary = false) -> VRScreen:
		var screen := super(id)
		if primary_screen == null: return screen
		screen.mesh_size = primary_screen.mesh_size
		screen.curvature = primary_screen.curvature
		var last: VRScreen = primary_screen
		for other in screens: if other != screen: last = other
		screen.global_transform = last.global_transform * Transform3D(Basis(), Vector3(last.mesh_size.x, 0, 0))
		if settings.snaps_around(): placement_grid.place_around(screen, screen.global_position)
		state_manager.save_host_state() # Much of what goes on then does.
		return screen

func _run() -> void:
	_test_reconnect()
	_test_restart()
	_test_closed()
	_test_other_primary()
	_test_other_grid()
	_test_never_behind()
	_forget_host()
	print("All screens come back tests passed")
	quit()

func _forget_host() -> void:
	var save := ConfigFile.new()
	if save.load("user://host_state.cfg") != OK: return
	for host in [HOST, HOST + "-2"]: if save.has_section(host): save.erase_section(host)
	save.save("user://host_state.cfg")

func _row(host := HOST) -> Row:
	var owner := Row.new()
	root.add_child(owner)
	for node in [owner.stream_viewport, owner.stream_target, owner.xr_camera]: owner.add_child(node)
	var address := LineEdit.new()
	address.name = "IPInput"
	address.text = host
	owner.add_child(address)
	address.owner = owner
	address.unique_name_in_owner = true
	owner.screen_sources = ScreenSources.new(owner, "Android")
	owner.screen_manager = ScreenManager.new(owner)
	owner.state_manager = StateManager.new(owner)
	owner.placement_grid = ScreenPlacementController.new(owner)
	owner.is_xr_active = false
	owner.workspace_stability = WorkspaceStability.new(owner)
	owner.workspace_stability.centre = Transform3D(Basis(), Vector3(0, 1.2, 0))
	owner.settings.grid_mode_enabled = true
	owner.settings.placement_grid_shape = ScreenPlacementGrid.Shape.AROUND
	var controller := Making.new(owner)
	controller.real = PlainPicture.new(owner)
	owner.settings_controller = controller
	owner.is_streaming = false
	_welcome(owner)
	var primary := owner.primary_screen
	primary.mesh_size = Vector2(15.5, 8.72)
	primary.curvature = 1
	primary.global_transform = Transform3D(Basis(), Vector3(0, 1.2, -9.45))
	return owner

static func _monitor(id: String, index: int, primary: bool) -> ScreenLayout.MonitorSpec:
	var monitor := ScreenLayout.MonitorSpec.new()
	monitor.id = StringName(id)
	monitor.label = id
	monitor.enabled = true
	monitor.is_primary = primary
	monitor.frame_rect = Rect2i(0, 1440 * index, 2560, 1440)
	monitor.desktop_rect = Rect2i(2560 * index, 0, 2560, 1440)
	if id.begins_with("v"): monitor.hint = {"virtual": true}
	return monitor

static func _manifest(ids: Array, primary := 0) -> ScreenLayout:
	var layout := ScreenLayout.new()
	layout.frame_size = Vector2i(2560, 1440 * ids.size())
	layout.desktop_bounds = Rect2i(0, 0, 2560 * ids.size(), 1440)
	layout.source = &"host_manifest"
	for i in ids.size(): layout.monitors.append(_monitor(ids[i], i, i == primary))
	return layout

func _welcome(owner: Row) -> void:
	owner.is_streaming = false
	owner.settings_controller.apply_screen_layout(ScreenLayout.single(Vector2i(1920, 1080)))
	owner.state_manager.save_host_state()

func _connect_host(owner: Row, ids := ["m0", "v1", "v2"], primary := 0) -> void:
	owner.state_manager.save_host_state()
	owner.settings_controller.apply_screen_layout(_manifest(ids, primary))
	owner.is_streaming = true
	owner.state_manager.save_host_state()

static func _named(owner: Row, id: String) -> VRScreen:
	for screen in owner.screens: if String(screen.monitor_id) == id: return screen
	return null

static func _place(owner: Row, id: String) -> Vector3:
	return ScreenSnap.place_of(_named(owner, id).global_position - owner.workspace_stability.centre.origin)

## Directly above the main screen, a little narrower, and turned.
func _overhead(owner: Row) -> Transform3D:
	var screen := _named(owner, "v1")
	screen.mesh_size = Vector2(12.0, 6.75)
	screen.global_transform = owner.placement_grid.slot_around(0, 1) * Transform3D(Basis(Vector3.BACK, 0.2), Vector3.ZERO)
	screen.own_turn = Quaternion(Vector3.BACK, 0.2)
	owner.state_manager.save_host_state()
	return screen.global_transform

func _same(screen: VRScreen, pose: Transform3D, what: String) -> void:
	assert(screen != null and screen.global_transform.is_equal_approx(pose), "%s: %s, was %s" % [what, screen.global_transform if screen else null, pose])

func _test_reconnect() -> void:
	_forget_host()
	var owner := _row()
	_connect_host(owner)
	var pose := _overhead(owner)
	var beside := _named(owner, "v2").global_transform
	for i in 3:
		_welcome(owner)
		assert(owner.screens.size() == 1)
		_connect_host(owner)
		_same(_named(owner, "v1"), pose, "Overhead again")
		_same(_named(owner, "v2"), beside, "Beside again")
		assert(_named(owner, "v1").mesh_size.is_equal_approx(Vector2(12.0, 6.75)) and is_equal_approx(_named(owner, "v1").own_turn.get_angle(), 0.2))
	# With another shape since, as wide.
	_welcome(owner)
	var wide := _manifest(["m0", "v1"])
	wide.monitors[1].frame_rect.size.y = 1080
	owner.settings_controller.apply_screen_layout(wide)
	assert(_named(owner, "v1").mesh_size.is_equal_approx(Vector2(12.0, 12.0 * 1080 / 2560)))
	owner.free()

func _test_restart() -> void:
	_forget_host()
	var owner := _row()
	_connect_host(owner)
	var pose := _overhead(owner)
	owner.layout = _manifest(["m0", "v1", "v2"])
	owner.state_manager.save_host_state()
	owner.free()
	for i in 2:
		# The second time something saved for this host before its places were loaded.
		owner = _row(HOST if i else HOST + "-2")
		owner.primary_screen.mesh_size = Vector2(3.2, 1.8)
		owner.get_node("%IPInput").text = HOST
		# Another PC was looked at first: its places aren't this one's.
		owner.state_manager.remembered_placements = {"v2": {"id": "v2", "pos": [0, 1, -3], "rot": [0, 0, 0], "grid_mode": false}}
		owner.state_manager.load_host_state(HOST)
		assert(owner.state_manager.remembered_placements.size() == 3)
		if i == 0: assert(is_equal_approx(owner.state_manager.remembered_placements["m0"].size[0], 15.5))
		_welcome(owner)
		_connect_host(owner)
		_same(_named(owner, "v1"), pose, "After a restart")
		assert(absf(absf(_place(owner, "v2").x) - PI * 0.5) < 0.1, "%s" % _place(owner, "v2"))
		owner.free()

## Closing one makes it start afresh, and the virtual ones after it keep theirs under
## their new numbers.
func _test_closed() -> void:
	_forget_host()
	var owner := _row()
	_connect_host(owner)
	_overhead(owner)
	var second := _named(owner, "v2").global_transform
	var state := owner.state_manager
	state.forget_placement("v1")
	assert(not state.remembered_placements.has("v2") and state.remembered_placements["v1"].id == "v1")
	# As ScreenSources.close_monitor_screen() does.
	var closed := _named(owner, "v1")
	closed.monitor_id = &"retiring:v1"
	owner.screen_sources._renumber_virtual_tabs(0)
	closed.content_tabs = ScreenContentTabs.new()
	assert(_named(owner, "v1") != null and _named(owner, "v2") == null)
	state.save_host_state()
	assert(not state.remembered_placements.has("retiring:v1"))
	_connect_host(owner, ["m0", "v1"])
	_same(_named(owner, "v1"), second, "The other one stays")
	_connect_host(owner)
	_same(_named(owner, "v1"), second, "and does when one is added")
	assert(_place(owner, "v2").y < 0.2, "Not where the closed one was: %s" % _place(owner, "v2"))
	state.forget_placement("v2")
	assert(state.remembered_placements.has("v1") and state.remembered_placements.has("m0"))
	# A physical one has no number to pass on.
	state.remembered_placements["m1"] = {"id": "m1"}
	state.forget_placement("m0")
	assert(state.remembered_placements.has("m1") and state.remembered_placements.has("v1"))
	owner.free()

## Where the main screen was isn't a place for it beside another.
func _test_other_primary() -> void:
	_forget_host()
	var owner := _row()
	_connect_host(owner)
	owner.set_primary_screen(_named(owner, "v1"))
	_named(owner, "v1").global_transform = _named(owner, "m0").global_transform
	_named(owner, "m0").global_transform = owner.placement_grid.slot_around(0, 1)
	owner.state_manager.save_host_state()
	_welcome(owner)
	_connect_host(owner)
	assert(owner.primary_screen.monitor_id == &"m0" and absf(_place(owner, "v1").x) > 1.0, "Not over the main screen: %s" % _place(owner, "v1"))
	owner.free()

## The grid was changed on the welcome page.
func _test_other_grid() -> void:
	_forget_host()
	var owner := _row()
	owner.settings.placement_grid_shape = ScreenPlacementGrid.Shape.SPHERE
	_connect_host(owner, ["m0", "v1"])
	owner.placement_grid.place_dropped(_named(owner, "v1"), Vector3(15.5, 0, 0))
	owner.state_manager.save_host_state()
	assert(_named(owner, "v1").on_surface())
	_welcome(owner)
	owner.settings.placement_grid_shape = ScreenPlacementGrid.Shape.AROUND
	owner.placement_grid.reshape()
	_connect_host(owner, ["m0", "v1"])
	assert(not _named(owner, "v1").on_surface())
	owner.free()

func _test_never_behind() -> void:
	_forget_host()
	var owner := _row()
	_connect_host(owner, ["m0", "v1", "v2", "v3"])
	var grid := owner.placement_grid
	assert(_place(owner, "v1").x < -1.4 and _place(owner, "v2").x > 1.4, "Right, then left: %s %s" % [_place(owner, "v1"), _place(owner, "v2")])
	assert(absf(_place(owner, "v3").x) < 0.01 and _place(owner, "v3").y > 0.8, "Then above: %s" % _place(owner, "v3"))
	# Also where the next place in the row is right behind.
	var last := _named(owner, "v3")
	grid.place_around(last, last.global_position * Vector3(1, 0, 0) + Vector3(0, 1.2, 9.45))
	assert(absf(_place(owner, "v3").x) < 0.01 and _place(owner, "v3").y > 0.8, "%s" % _place(owner, "v3"))
	# One left there on purpose stays through a reconnect, and the menu brings it round.
	var centre: Vector3 = owner.workspace_stability.centre.origin
	var back := Transform3D(Basis(Vector3.UP, 3.0), centre + ScreenSnap.direction(3.0, 0.0) * 9.0)
	_named(owner, "v1").global_transform = back
	owner.state_manager.save_host_state()
	_welcome(owner)
	_connect_host(owner, ["m0", "v1", "v2", "v3"])
	_same(_named(owner, "v1"), back, "Behind on purpose")
	var others := [_named(owner, "v2").global_transform, _named(owner, "v3").global_transform]
	assert(grid.bring_into_view() == 1 and grid.bring_into_view() == 0)
	assert(_place(owner, "v1").x < -1.4 and _named(owner, "v1").own_turn == Quaternion.IDENTITY, "Free on the right: %s" % _place(owner, "v1"))
	_same(_named(owner, "v2"), others[0], "Left alone")
	_same(_named(owner, "v3"), others[1], "Left alone")
	# With Grid Mode off, and on a surface (on a sphere within reach there is hardly a behind).
	owner.settings.grid_mode_enabled = false
	grid.reshape()
	_named(owner, "v1").global_transform = back
	_named(owner, "v2").global_transform = back
	assert(grid.bring_into_view() == 2 and not grid.is_behind(_named(owner, "v1").global_position) and not grid.is_behind(_named(owner, "v2").global_position))
	assert(_place(owner, "v1").distance_to(_place(owner, "v2")) > 1.0, "Not over one another")
	owner.settings.grid_mode_enabled = true
	owner.settings.placement_grid_shape = ScreenPlacementGrid.Shape.CYLINDER
	grid.reshape()
	var behind := _named(owner, "v1")
	grid.place_dropped(behind, Vector3(PI * grid.radius(), 0, 0))
	assert(grid.is_behind(behind.global_position))
	assert(grid.bring_into_view() >= 1 and not grid.is_behind(behind.global_position) and behind.on_surface())
	owner.free()
