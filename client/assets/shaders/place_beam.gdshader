shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

uniform bool face_camera = true;
uniform sampler2D beam_texture : source_color, hint_default_white, repeat_enable, filter_linear_mipmap;
uniform float texture_phase = 0.0;

void vertex() {
	vec3 side = TANGENT;
	if (face_camera) {
		vec3 camera = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
		vec3 facing = cross(NORMAL, camera - VERTEX);
		if (dot(facing, facing) > 0.000001) {
			side = normalize(facing);
		}
	}
	VERTEX += side * UV2.x;
}

void fragment() {
	vec4 tint = COLOR * texture(beam_texture, vec2(UV.x + texture_phase, UV.y));
	ALBEDO = tint.rgb;
	ALPHA = tint.a;
}
