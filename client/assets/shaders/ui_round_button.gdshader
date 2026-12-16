shader_type canvas_item;
render_mode unshaded;

uniform vec2 rect_size = vec2(48.0);
uniform float padding = 6.0;
uniform float outline_width = 2.0;
uniform vec4 fill : source_color = vec4(1.0);
uniform vec4 outline : source_color = vec4(1.0, 1.0, 1.0, 0.14);
uniform vec4 focus_color : source_color = vec4(0.0);

float coverage(float d, float half_pixel) {
	return 1.0 - smoothstep(-half_pixel, half_pixel, d);
}

void fragment() {
	vec2 at = (UV - vec2(0.5)) * rect_size;
	float d = length(at) - (min(rect_size.x, rect_size.y) * 0.5 - padding);
	float half_pixel = max(0.0001, fwidth(d) * 0.5);
	float outer = coverage(d, half_pixel);
	float inner = coverage(d + outline_width, half_pixel);
	float ring = coverage(d - 4.5, half_pixel) - coverage(d - 2.5, half_pixel);
	vec4 interior = vec4(fill.rgb * fill.a, fill.a);
	vec4 edge = vec4(outline.rgb * outline.a, outline.a) + interior * (1.0 - outline.a);
	vec4 focus = vec4(focus_color.rgb * focus_color.a, focus_color.a);
	vec4 shape = interior * inner + edge * (outer - inner) + focus * ring;
	COLOR *= vec4(shape.rgb / max(shape.a, 0.0001), shape.a);
}
