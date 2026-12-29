extends SceneTree
# Turning Grid Mode on or off updates Grid Curve right away, with the menu open.

class Placement:
	func reshape() -> void: pass

class State:
	func save_state() -> void: pass

class Owner extends Node3D:
	var settings := AppSettings.new()
	var placement_grid := Placement.new()
	var state_manager := State.new()
	var ui_controller: UIController
	var _staged_preset_id := &""
	var _ui_apply_preset_btn := Button.new()
	var _ui_save_preset_btn := Button.new()
	var _ui_remove_preset_btn := Button.new()
	var _ui_grid_mode_btn: Button
	var _btn_style := StyleBoxFlat.new()
	var _btn_hover := StyleBoxFlat.new()

class Menu extends UIController:
	func _refresh_preset_row() -> void: pass

func _init():
	var owner := Owner.new()
	var menu := Menu.new(owner)
	owner.ui_controller = menu
	menu._preset_row = HBoxContainer.new()
	owner._ui_grid_mode_btn = menu.make_option_btn("Grid Mode", "")
	menu._grid_curve_btn = menu.make_option_btn("Grid Curve", "0%")
	var controller := SettingsController.new(owner)
	for shape in ScreenPlacementGrid.LABELS.size():
		owner.settings.placement_grid_shape = shape
		owner.settings.grid_mode_enabled = false
		menu.update_monitor_tab()
		for on in [true, false, true]:
			controller.toggle_grid_mode()
			assert(owner.settings.grid_mode_enabled == on)
			assert(menu._grid_curve_btn.disabled == not (on and ScreenPlacementGrid.single_surface(shape)))
	print("Grid Mode menu tests passed")
	quit()
