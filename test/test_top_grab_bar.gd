extends SceneTree
## The second grab bar, between the controls above a screen and its picture:
## where it is, when it is there, and that it does what the lower one does.

const Routing = preload("res://test/test_grip_bar_routing.gd")
const Strip = preload("res://test/test_screen_tab_strip.gd")

class Sources extends Routing.Sources:
	var menus := {}
	var dragged_tab_source = null
	var dragged_tab_id := &""
	func menu_for_screen(screen): return menus.get(screen)
	func focused_browser(): return null
	func can_open_browser(): return true
	func can_add_browser_screen(): return true
	func can_offer_stream_screen(): return false
	func can_add_stream_screen(): return false
	func can_switch_content_tab(_screen): return true
	func can_make_primary(_screen): return false
	func physical_choices(_screen = null): return []
	func host_monitor_size(): return Vector2i(2560, 1440)

class Owner extends Routing.Owner:
	var browser_prototype := Strip.FakeBrowser.new()
	var layout := ScreenLayout.new()

const STEP := 1.0 / 72.0
var owner: Owner
var hands: XRInteraction

func _init(): _run.call_deferred()

## A point on a screen's surface, in the pop-up's units: widths across from the
## middle and down from the picture's top edge.
func _at(screen: VRScreen, x: float, y: float) -> Vector3:
	return screen.to_global(Vector3(x * screen.mesh_size.x, screen.mesh_size.y * 0.5 - y * screen.mesh_size.x, 0))

func _aim(at: Vector3) -> void:
	owner.hand_raycast.global_transform = Transform3D(Basis.looking_at(at), Vector3.ZERO)

## One frame, as main._process() does it: what is pointed at, then the drawing.
func _frame(trigger := false, grip := false) -> Dictionary:
	hands.trigger = trigger
	hands.grip = grip
	owner.right_click_cooldown = 0.0
	owner.screen_shortcuts.begin_pointer_frame(STEP)
	for menu in owner.screen_sources.menus.values(): menu.begin_pointer_frame()
	hands._prioritize_tab_overlay()
	hands._reveal_contextual_screen_controls()
	var hit := PointerTarget.resolve(owner.hand_raycast.get_collider())
	# There is no stream here to move the mouse of when only pointing at a picture.
	if (hit.role != &"screen" or owner.grabbed_node) and hands._pointer_input_ready(true, trigger or grip): hands.handle_pointer_interaction()
	if owner.grabbed_node: hands.handle_grab()
	for screen: VRScreen in owner.screens:
		screen.sync_controls_lock()
		var margin: float = screen.mesh_size.x * ScreenTabStrip.TOP_MARGIN_RATIO
		var menu: ScreenTabStrip = owner.screen_sources.menus[screen]
		menu.update(screen, screen.mesh_size + Vector2(screen.mesh_size.x * 0.054, margin * 2.0), margin,
			screen == owner.screen_shortcuts.browser_screen)
		var side_bars: SideGrabBars = owner.screen_shortcuts.side_bars
		if side_bars.side != 0 and side_bars.screen == screen:
			side_bars.draw(menu._viewport, screen.mesh_size + Vector2(screen.mesh_size.x * 0.054, margin * 2.0), margin)
	return hit

func _settle(at: Vector3, frames := 20) -> Dictionary:
	_aim(at)
	for i in frames: _frame()
	for i in 2: await physics_frame
	return _frame()

func _let_go() -> void:
	for i in 60: _frame()
	assert(owner.grabbed_node == null)
	owner.stream_backend.clicks.clear()

func _place() -> void:
	for i in 2:
		owner.screens[i].global_transform = Transform3D(Basis(Vector3.UP, -0.9 * i), Basis(Vector3.UP, -0.9 * i) * Vector3(0, 0, -7))
		owner.screens[i].own_turn = Quaternion.IDENTITY
	for i in 2: await physics_frame

func _run() -> void:
	await _set_up()
	for screen in owner.screens: await _test_place(screen)
	await _test_hidden()
	await _test_covered()
	await _test_drag()
	_test_moved_to_another_layer()
	owner.free()
	print("All top grab bar tests passed")
	quit()

func _make_owner() -> Owner: return Owner.new()

func _set_up() -> void:
	owner = _make_owner()
	owner.screen_sources = Sources.new()
	root.add_child(owner)
	for node in [owner.hand_raycast, owner.xr_camera]: owner.add_child(node)
	var laser := Node3D.new()
	laser.name = "Laser"
	owner.add_child(laser)
	laser.owner = owner
	laser.unique_name_in_owner = true
	owner.comp.in_use = true
	owner.settings.grid_mode_enabled = false
	owner.settings.mouse_follows_pointer = false
	owner.settings.double_click_mode = 0
	owner.screen_shortcuts = ScreenShortcutBar.new(owner)
	var ray := owner.hand_raycast
	ray.target_position = Vector3(0, 0, -40)
	ray.collision_mask = 2
	ray.collide_with_areas = true
	ray.collide_with_bodies = false
	for i in 2:
		var screen: VRScreen = preload("res://src/vr_screen.tscn").instantiate()
		screen.main = owner
		screen.curvature = 0
		owner.add_child(screen)
		screen.mesh_size = Vector2(8, 4.5)
		screen.mesh.size = screen.mesh_size
		screen.set_collision_flat()
		screen.create_corner_handles()
		screen.update_corner_positions()
		screen._comp_cyl_radius = 1000.0
		owner.screens.append(screen)
		var browser := Strip.FakeBrowser.new()
		browser.active = i == 0
		var viewport := SubViewport.new()
		root.add_child(viewport)
		var menu := ScreenTabStrip.new(owner, screen, browser)
		menu.attach(screen, viewport)
		owner.screen_sources.menus[screen] = menu
	owner.primary_screen = owner.screens[0]
	owner.placement_grid = ScreenPlacementController.new(owner)
	hands = Routing.Interaction.new(owner)
	await _place()
	for i in 2: _frame()
	for i in 2: await physics_frame

func _test_place(screen: VRScreen) -> void:
	var menu: ScreenTabStrip = owner.screen_sources.menus[screen]
	var bar: Rect2 = ScreenTabStrip.BAR_RECT
	assert(bar.end.y < 0.0 and bar.size == Vector2(ScreenShortcutBar.BAR_WIDTH_RATIO, ScreenShortcutBar.BAR_HEIGHT_RATIO))
	# The controls above the screen still open where they did, down to the picture.
	var first := await _settle(_at(screen, 0.3, -0.01), 0)
	assert(first.role == &"screen_tab" and first.action == &"hover" and first.screen == screen)
	assert(not menu._bar.visible and menu._bar_area.collision_layer == 0, "Not there until they open")
	var middle := bar.get_center().y
	var hit := await _settle(_at(screen, 0, middle))
	assert(hit.role == &"grab_bar" and hit.action == ScreenTabStrip.BAR_ACTION and hit.screen == screen)
	assert(menu._bar.visible)
	var style: StyleBoxFlat = menu._bar.get_theme_stylebox("panel")
	assert(is_equal_approx(style.bg_color.a, 0.15), "Lit while pointed at")
	assert(style.bg_color.is_equal_approx(Color(hands._bar_base_color(screen), 0.15)))
	for i in 100:
		_frame()
		assert(menu._bar.visible, "Pointing at the bar keeps the controls open")
	# Drawn below the panel of tabs, above the picture.
	assert(menu._bar.position.y > menu._background.position.y + menu._background.size.y)
	assert(menu._bar.position.y + menu._bar.size.y < ScreenTabStrip.TOP_MARGIN_RATIO * 1536.0 / 1.054)
	# Every other thing to press is clear of it.
	var grip := menu.bar_hit_rect()
	for item in menu._items:
		if item.action != &"hover": assert(not grip.intersects(item.rect), str(item.action))
	assert(grip.size.y * 8.0 > 0.3, "Easy to hit")
	for at in [[0.0, grip.position.y + 0.002], [0.06, middle], [-0.06, middle], [0.0, -ScreenTabStrip.BAR_CLEARANCE - 0.001]]:
		assert((await _settle(_at(screen, at[0], at[1]), 1)).role == &"grab_bar", str(at))
	# Right above the picture, beside the bar and on the picture it is not taken.
	for at in [[0.0, -0.004], [0.08, middle], [0.0, 0.01]]:
		var other := await _settle(_at(screen, at[0], at[1]), 1)
		assert(other.role != &"grab_bar" and other.screen == screen, str(at))
	if menu.browser.active:
		assert((await _settle(_at(screen, 0, -0.06), 1)).action == &"nav:address")
	assert(is_equal_approx(style.bg_color.a, 0.05), "Faint again")
	await _let_go_of_controls()

func _let_go_of_controls() -> void:
	_aim(Vector3(0, 30, 1))
	for i in 60: _frame()
	for i in 2: await physics_frame
	for menu in owner.screen_sources.menus.values():
		assert(not menu._bar.visible and menu._bar_area.collision_layer == 0)

func _test_hidden() -> void:
	var screen: VRScreen = owner.screens[1]
	var menu: ScreenTabStrip = owner.screen_sources.menus[screen]
	var at := _at(screen, 0, ScreenTabStrip.BAR_RECT.get_center().y)
	assert((await _settle(at)).role == &"grab_bar")
	menu.invoke(&"browser")
	assert(menu.popup == "sources")
	assert((await _settle(at, 2)).action == &"hover" and not menu._bar.visible, "An open menu takes its place")
	for item in menu._items:
		if item.action == &"screen:new":
			assert(menu._dropdown_background.position.y < item.panel.position.y)
			var row := _at(screen, item.rect.get_center().x, item.rect.get_center().y)
			assert((await _settle(row, 2)).action == &"screen:new", "Its rows are where they are drawn")
	menu.invoke(&"browser")
	assert((await _settle(at, 2)).role == &"grab_bar")
	owner.screen_sources.dragged_tab_source = owner.screens[0]
	assert((await _settle(at, 2)).action == &"hover", "A tab can be dropped there")
	owner.screen_sources.dragged_tab_source = null
	owner.settings.secondary_screens_locked = true
	assert((await _settle(at, 2)).action == &"hover" and not menu._bar.visible, "Lock Screens")
	owner.settings.secondary_screens_locked = false
	# Put away it can't be taken either, whatever puts it away.
	for how in ["hidden", "welcome"]:
		assert((await _settle(at)).role == &"grab_bar")
		assert(menu._bar.size.is_equal_approx(ScreenTabStrip.BAR_RECT.size * 1536.0 / 1.054))
		if how == "hidden": menu.hide_controls()
		else:
			owner.is_streaming = false
			menu.update(screen, screen.mesh_size, 0.5, true)
			owner.is_streaming = true
		assert(not menu._bar.visible and menu._bar_area.collision_layer == 0, how)
	await _let_go_of_controls()

## A screen above and well behind another, which covers its lower bar.
func _test_covered() -> void:
	var back: VRScreen = owner.screens[1]
	back.global_transform = Transform3D(Basis(), Vector3(0, 6, -10.5))
	for i in 2: await physics_frame
	var lower := await _settle(back.grab_bar.global_position)
	assert(lower.screen == owner.screens[0], "Its lower bar is covered")
	await _let_go_of_controls()
	var upper := await _settle(_at(back, 0, ScreenTabStrip.BAR_RECT.get_center().y))
	assert(upper.role == &"grab_bar" and upper.screen == back)
	await _let_go_of_controls()

## Drawn elsewhere, the screen has one bar there and none left behind.
func _test_moved_to_another_layer() -> void:
	var screen: VRScreen = owner.screens[0]
	var menu: ScreenTabStrip = owner.screen_sources.menus[screen]
	var area: Area3D = menu._bar_area
	var bar: Panel = menu._bar
	area.collision_layer = 2
	var viewport := SubViewport.new()
	root.add_child(viewport)
	menu.attach(screen, viewport)
	assert(area.collision_layer == 0 and area.is_queued_for_deletion() and bar.is_queued_for_deletion())
	assert(menu._bar != bar and menu._bar.get_parent() == viewport and menu._bar_area != area)

func _test_drag() -> void:
	for screen: VRScreen in owner.screens:
		var menu: ScreenTabStrip = owner.screen_sources.menus[screen]
		var other: VRScreen = owner.screens[1 - owner.screens.find(screen)]
		for grip in [false, true]:
			var results := []
			for top in [true, false]:
				await _place()
				var bar := _at(screen, 0, ScreenTabStrip.BAR_RECT.get_center().y) if top else screen.grab_bar.global_position
				var hit := await _settle(bar)
				assert(hit.role == &"grab_bar" and (hit.action == ScreenTabStrip.BAR_ACTION) == top)
				var before := screen.global_transform
				_frame(not grip, grip)
				_frame(not grip, grip)
				assert(owner.grabbed_node == screen and owner.grabbed_bar == screen.grab_bar and hands._screen_grab.free == grip)
				assert(owner.grab_group_start_transforms.has(other) == (screen == owner.primary_screen and not grip))
				assert(screen.global_transform.is_equal_approx(before), "A press alone moves nothing")
				var hand := owner.hand_raycast.global_transform
				var label := hands.tab_drag_point()
				assert(label.distance_to(bar) < 0.3, "The distance shows by the bar in hand")
				var start_other := other.global_transform
				for step in 80:
					owner.hand_raycast.global_transform = Transform3D(Basis(Vector3.UP, step * 0.004), Vector3.ZERO) * hand
					_frame(not grip, grip)
				if top: assert(menu._bar.visible and is_equal_approx(menu._bar.get_theme_stylebox("panel").bg_color.a, 0.4), "It stays in hand")
				var moved := before.affine_inverse() * screen.global_transform
				assert(screen.global_position.distance_to(before.origin) > 1.0)
				assert(other.global_transform.is_equal_approx(start_other) != (screen == owner.primary_screen and not grip))
				results.append(moved.origin)
				assert(owner.stream_backend.clicks.is_empty(), "No click of either sort")
				_let_go()
				await _let_go_of_controls()
			assert(results[0].distance_to(results[1]) < 0.35, "Both bars move it alike: %s" % [results])
