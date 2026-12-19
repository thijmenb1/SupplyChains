shader_type canvas_item;

uniform float contour_step = 0.05;
uniform float line_width_px = 1.0;
uniform float sea_level = -0.10;

// Ocean bathymetry settings (3 layers below sea_level)
uniform float ocean_step = 0.10;
uniform int ocean_layers = 3;
uniform vec4 ocean_line_color : source_color = vec4(0.05, 0.12, 0.25, 0.40);

// Land directional bevel (sun from top-left)
uniform vec4 shadow_color : source_color = vec4(0.0, 0.0, 0.0, 0.45);
uniform vec4 highlight_color : source_color = vec4(1.0, 1.0, 1.0, 0.35);

int get_band(float h) {
	if (h <= sea_level) {
		// Depth below sea level, clamped to 3 bands (-1, -2, -3)
		float depth = sea_level - h;
		int d_band = int(floor(depth / ocean_step));
		return -(clamp(d_band, 0, ocean_layers - 1) + 1);
	}
	return int(floor((h - sea_level) / contour_step));
}

void fragment() {
	vec2 tex_size = vec2(textureSize(TEXTURE, 0));
	vec2 tile_pos = (UV * tex_size) - vec2(1.0);
	vec2 tile_idx = floor(tile_pos);
	vec2 in_tile = fract(tile_pos);
	
	vec2 center_uv = (tile_idx + vec2(1.5)) / tex_size;
	vec2 px = 1.0 / tex_size;
	
	float h = texture(TEXTURE, center_uv).r;
	int band = get_band(h);
	int band_l = get_band(texture(TEXTURE, center_uv + vec2(-px.x, 0.0)).r);
	int band_r = get_band(texture(TEXTURE, center_uv + vec2( px.x, 0.0)).r);
	int band_u = get_band(texture(TEXTURE, center_uv + vec2(0.0, -px.y)).r);
	int band_d = get_band(texture(TEXTURE, center_uv + vec2(0.0,  px.y)).r);
	
	float border_x = clamp(fwidth(tile_pos.x) * line_width_px, 0.01, 0.45);
	float border_y = clamp(fwidth(tile_pos.y) * line_width_px, 0.01, 0.45);
	
	// Draw on the higher side of each step so lines stay 1px crisp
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
}
