extends SceneTree

# /usr/bin/python3 tools/verify.py fidelity
var viewport := SubViewport.new()
var material := ShaderMaterial.new()
var failures := 0
var metrics := {}

func _init():
	call_deferred("run")

func render(size: Vector2i, params: Dictionary) -> Image:
	viewport.size = size
	for key in params:
		material.set_shader_parameter(key, params[key])
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	return viewport.get_texture().get_image()

func check(label: String, error: int):
	metrics[label] = error
	print(label, ": max error (8-bit) = ", error)
	if error > 1:
		failures += 1

func run():
	if DisplayServer.get_name() == "headless":
		push_error("Run with a display or xvfb-run, not the dummy renderer")
		quit(1)
		return
	for name in ["stereo_screen", "stereo_screen_picture", "stereo_screen_key", "stereo_screen_picture_key",
			"yuv_display_picture", "yuv_display_hdr", "depth_downscale", "depth_upsample"]:
		var shader: Shader = load("res://src/shaders/%s.gdshader" % name)
		if not shader or shader.get_shader_uniform_list().is_empty():
			push_error("Could not compile " + name)
			failures += 1
	root.add_child(viewport)
	var rect := ColorRect.new()
	rect.material = material
	viewport.add_child(rect)
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	material.shader = load("res://src/shaders/yuv_display.gdshader")
	var args := OS.get_cmdline_user_args()
	for size in [Vector2i(1920, 1080), Vector2i(3840, 2160)]:
		var image := Image.create(size.x, size.y, false, Image.FORMAT_RGBA8)
		image.fill(Color.BLACK)
		for i in 12:
			var ink := Color8(255 - i * 20, 0, 0)
			for x in [i, size.x - 1 - i]: image.fill_rect(Rect2i(x, 0, 1, size.y), ink)
			for y in [i, size.y - 1 - i]: image.fill_rect(Rect2i(0, y, size.x, 1), ink)
		var result := await render(size, {"main_texture": ImageTexture.create_from_image(image)})
		var error := 0
		for i in 12:
			for p in [Vector2i(i, 40), Vector2i(size.x - 1 - i, 40), Vector2i(40, i), Vector2i(40, size.y - 1 - i)]:
				error = maxi(error, absi(image.get_pixelv(p).r8 - result.get_pixelv(p).r8))
		check("border_max_%d" % size.x, error)
		if not args.is_empty():
			if result.save_png(args[0].path_join("border_%d.png" % size.x)) != OK: failures += 1
	var pair := Image.create(64, 16, false, Image.FORMAT_RGBA8)
	pair.fill(Color.RED)
	pair.fill_rect(Rect2i(32, 0, 32, 16), Color.GREEN)
	var texture := ImageTexture.create_from_image(pair)
	for stereo in [0, 1, 2]:
		for side in 2:
			var region := Vector4(side * 0.5, 0, 0.5, 1) if stereo == 0 else Vector4(0, 0, 1, 1)
			var result := await render(Vector2i(128, 16), {"main_texture": texture, "uv_region": region,
				"stereo_mode": stereo, "eye_index": 1 - side, "filter_mode": 2})
			var edge := result.get_pixel(127 if side == 0 else 0, 8)
			check("seam_%d_%d" % [stereo, side], maxi(absi(edge.r8 - 255 * (1 - side)), absi(edge.g8 - 255 * side)))
	for mode in [1, 2, 3]:
		var plane := Image.create(16, 16, false, Image.FORMAT_R8)
		plane.fill(Color8(128, 0, 0))
		var chroma := Image.create(16 if mode == 1 else 8, 8, false, Image.FORMAT_RG8 if mode == 2 else Image.FORMAT_R8)
		chroma.fill(Color8(128, 128, 0))
		var uv := ImageTexture.create_from_image(chroma)
		for full in [0, 1]:
			var result := await render(Vector2i(16, 16), {"filter_mode": 0, "stereo_mode": 0, "yuv_mode": mode,
				"uv_region": Vector4(0, 0, 1, 1), "color_range": full, "tex_y": ImageTexture.create_from_image(plane), "tex_u": uv, "tex_v": uv})
			var grey := result.get_pixel(8, 8)
			var expected := 128 if full else 130
			metrics["grey_%d_%d" % [mode, full]] = grey.to_html(false)
			if grey.r8 != expected or grey.g8 != expected or grey.b8 != expected: failures += 1
		# A luma half-texel alone still lets the neighbouring chroma through.
		var half := chroma.get_width() / 2
		chroma.fill_rect(Rect2i(half, 0, half, 8), Color.WHITE)
		uv.update(chroma)
		var packed := await render(Vector2i(32, 16), {"uv_region": Vector4(0, 0, 0.5, 1)})
		var last := packed.get_pixel(31, 8)
		check("packed_chroma_%d" % mode, maxi(absi(last.r8 - 128), absi(last.b8 - 128)))
	print("FIDELITY ", JSON.stringify(metrics))
	quit(1 if failures else 0)
