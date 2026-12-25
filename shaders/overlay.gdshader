shader_type canvas_item;

uniform int overlay_mode = 1;

uniform float sea_level = -0.10;
uniform float contour_step = 0.05;
uniform float line_width_px = 1.0;

uniform float ocean_step = 0.10;
uniform int ocean_layers = 3;
uniform vec4 ocean_line_color : source_color = vec4(0.05, 0.12, 0.25, 0.40);

uniform vec4 shadow_color : source_color = vec4(0.0, 0.0, 0.0, 0.45);
uniform vec4 highlight_color : source_color = vec4(1.0, 1.0, 1.0, 0.35);

uniform float mud_wetness = 0.80;

int get_band(float h) {
	if (h <= sea_level) {
		float depth = sea_level - h;
		int d_band = int(floor(depth / ocean_step));
		return -(clamp(d_band, 0, ocean_layers - 1) + 1);
	}
	return int(floor((h - sea_level) / contour_step));
}

// Matches SoilType.Kind enum order
vec3 get_soil_color(int id) {
	switch (id) {
		case 0:  return vec3(0.24, 0.20, 0.16);
		case 1:  return vec3(0.32, 0.28, 0.20);
		case 2:  return vec3(0.34, 0.44, 0.26);
		case 3:  return vec3(0.22, 0.17, 0.13);
		case 4:  return vec3(0.36, 0.38, 0.28);
		case 5:  return vec3(0.45, 0.34, 0.24);
		case 6:  return vec3(0.76, 0.69, 0.48);
		case 7:  return vec3(0.52, 0.46, 0.30);
		case 8:  return vec3(0.55, 0.54, 0.50);
		case 9:  return vec3(0.42, 0.42, 0.44);
		case 10: return vec3(0.20, 0.20, 0.22);
		default: return vec3(0.34, 0.44, 0.26);
	}
}

void fragment() {
	vec2 tex_size = vec2(textureSize(TEXTURE, 0));
	vec2 tile_pos = (UV * tex_size) - vec2(1.0);
	vec2 tile_idx = floor(tile_pos);
	vec2 in_tile = fract(tile_pos);
	vec2 center_uv = (tile_idx + vec2(1.5)) / tex_size;
	vec2 px = 1.0 / tex_size;

	vec4 data = texture(TEXTURE, center_uv);
	float h = data.r;
	float wet = data.g;
	float slope = data.b;
	int soil_id = int(round(data.a * 255.0));

	if (overlay_mode == 0) {
		if (h <= sea_level || wet < 0.50) {
			discard;
		}
		float swamp_t = smoothstep(0.50, 0.85, wet);
		vec3 damp_col = vec3(0.18, 0.16, 0.10);
		vec3 swamp_col = vec3(0.08, 0.14, 0.12);
		vec3 col = mix(damp_col, swamp_col, swamp_t);
		float alpha = mix(0.22, 0.62, swamp_t);
		COLOR = vec4(col, alpha);

	} if (overlay_mode == 1) {
		int band = get_band(h);
		int band_l = get_band(texture(TEXTURE, center_uv + vec2(-px.x, 0.0)).r);
		int band_r = get_band(texture(TEXTURE, center_uv + vec2( px.x, 0.0)).r);
		int band_u = get_band(texture(TEXTURE, center_uv + vec2(0.0, -px.y)).r);
		int band_d = get_band(texture(TEXTURE, center_uv + vec2(0.0,  px.y)).r);

		float border_x = clamp(fwidth(tile_pos.x) * line_width_px, 0.01, 0.45);
		float border_y = clamp(fwidth(tile_pos.y) * line_width_px, 0.01, 0.45);

		bool on_top    = (band > band_u) && (in_tile.y < border_y);
		bool on_left   = (band > band_l) && (in_tile.x < border_x);
		bool on_bottom = (band > band_d) && (in_tile.y > 1.0 - border_y);
		bool on_right  = (band > band_r) && (in_tile.x > 1.0 - border_x);

		if (on_bottom || on_right) {
			COLOR = (h <= sea_level) ? ocean_line_color : shadow_color;
		} else if (on_top || on_left) {
			COLOR = (h <= sea_level) ? ocean_line_color : highlight_color;
		} else {
			discard;
		}

	} else if (overlay_mode == 2) {
		if (h <= sea_level) {
			discard;
		}
		vec3 col = get_soil_color(soil_id);
		col = mix(col, col * 0.55 + vec3(0.04, 0.08, 0.14), clamp(wet, 0.0, 1.0));
		float alpha = 0.55;

		if (wet >= mud_wetness) {
			float hatch = step(0.5, fract((in_tile.x + in_tile.y) * 2.0));
			if (hatch > 0.5) {
				col = mix(col, vec3(0.42, 0.22, 0.08), 0.6);
				alpha = 0.72;
			}
		}
		COLOR = vec4(col, alpha);
	} else {
		discard;
	}
}
