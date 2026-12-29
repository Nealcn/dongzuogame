shader_type spatial;
render_mode cull_front, unshaded, depth_draw_opaque;

// 反转外壳描边：沿法线外扩 + 只画背面，深棕色与 MToon 描边接近。
uniform float outline_width = 0.02;
uniform vec4 outline_color : source_color = vec4(0.32, 0.26, 0.34, 1.0);

void vertex() {
	VERTEX += NORMAL * outline_width;
}

void fragment() {
	ALBEDO = outline_color.rgb;
}
