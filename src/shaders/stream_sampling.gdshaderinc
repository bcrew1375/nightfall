// uv_region is one monitor in a packed frame. Keep every filter tap inside
// that monitor and, for side-by-side content, inside the selected eye.
vec2 clamp_stream_plane(vec2 uv, vec2 plane_size) {
	vec4 region = uv_region;
#ifndef NIGHTFALL_DEPTH_INPUT
	if (stereo_mode == 1 || stereo_mode == 2) {
		region.z *= 0.5;
		if (!stream_left_eye()) region.x += region.z;
		if (stereo_mode == 2) {
			region.y += region.w * 0.25;
			region.w *= 0.5;
		}
	}
#endif
	vec2 guard = min(0.5 / plane_size, region.zw * 0.5);
	return clamp(uv, region.xy + guard, region.xy + region.zw - guard);
}

vec2 clamp_to_region(vec2 uv) {
	vec2 size = (yuv_mode > 0) ? vec2(textureSize(tex_y, 0)) : vec2(textureSize(main_texture, 0));
	return clamp_stream_plane(uv, size);
}

vec2 to_frame_uv(vec2 tile_uv) {
	vec2 uv = uv_region.xy + tile_uv * uv_region.zw;
#ifdef NIGHTFALL_DEPTH_INPUT
	return clamp_to_region(uv);
#else
	// Display filters clamp each tap, including the centre, at sampling time.
	return uv;
#endif
}

// TextureUploader supplies unsigned 8-bit planes, including interleaved R8 NV12.
vec2 stream_chroma(vec2 uv) {
	ivec2 size = textureSize(tex_u, 0);
	if (yuv_mode == 1) {
		size.x /= 2;
		ivec2 p = ivec2(clamp_stream_plane(uv, vec2(size)) * vec2(size));
		p.x *= 2;
		return vec2(texelFetch(tex_u, p, 0).r, texelFetch(tex_u, p + ivec2(1, 0), 0).r);
	}
	vec2 coord = clamp_stream_plane(uv, vec2(size));
	if (yuv_mode == 2) return texture(tex_u, coord).rg;
	return vec2(texture(tex_u, coord).r, texture(tex_v, coord).r);
}

vec3 stream_yuv(vec2 uv) {
	float y = texture(tex_y, uv).r;
	vec2 chroma = stream_chroma(uv) - vec2(128.0 / 255.0);
	if (color_range == 0) {
		y = (y - 16.0 / 255.0) * (255.0 / 219.0);
		chroma *= 255.0 / 224.0;
	}
	return vec3(y, chroma);
}
