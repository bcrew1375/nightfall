package com.godot.game;

import android.content.Context;
import android.hardware.input.InputManager;
import android.util.SparseArray;

import org.godotengine.godot.Godot;
import org.godotengine.godot.GodotRenderView;

// Android reports "changed" when any detail of an input device is updated.
// Godot (GodotInputHandler.onInputDeviceChanged) handles that as the device
// being removed and added again, which lets go of every held button and looks
// like a disconnect. This stands between the two and drops the notice when
// nothing Godot reads from the gamepad is different.
final class GamepadChangeFilter implements InputManager.InputDeviceListener {
	private static InputManager.InputDeviceListener installedFor;

	private final InputManager.InputDeviceListener target;
	// Android ID -> GamepadInfo.describeOne(id) as the target last saw it.
	private final SparseArray<String> known = new SparseArray<>();

	private GamepadChangeFilter(InputManager.InputDeviceListener target, int[] deviceIds) {
		this.target = target;
		for (int id : deviceIds) known.put(id, GamepadInfo.describeOne(id));
	}

	// Call on the UI thread, where Godot registered its own listener.
	static void install(Context context, Godot godot) {
		GodotRenderView view = godot == null ? null : godot.getRenderView();
		InputManager manager = (InputManager) context.getSystemService(Context.INPUT_SERVICE);
		if (view == null || manager == null) return;
		InputManager.InputDeviceListener handler = view.getInputHandler();
		if (handler == null || handler == installedFor) return;
		manager.registerInputDeviceListener(new GamepadChangeFilter(handler, manager.getInputDeviceIds()), null);
		manager.unregisterInputDeviceListener(handler);
		installedFor = handler;
		DiagnosticLog.info("GODOT", "Gamepad change filter installed");
	}

	@Override
	public void onInputDeviceAdded(int id) {
		known.put(id, GamepadInfo.describeOne(id));
		target.onInputDeviceAdded(id);
	}

	@Override
	public void onInputDeviceRemoved(int id) {
		known.remove(id);
		target.onInputDeviceRemoved(id);
	}

	@Override
	public void onInputDeviceChanged(int id) {
		String before = known.get(id);
		String now = GamepadInfo.describeOne(id);
		if (now != null && now.equals(before)) {
			DiagnosticLog.info("GODOT", "Gamepad " + id + " changed, nothing Godot uses is different");
			return;
		}
		known.put(id, now);
		// A keyboard or mouse (null) always goes through.
		if (now != null) DiagnosticLog.info("GODOT", "Gamepad " + id + " changed from " + before + " to " + now);
		target.onInputDeviceChanged(id);
	}
}
