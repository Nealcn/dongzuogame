shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, fog_disabled;

// 科幻能量墙：半透明蓝 + 沿赛道滚动的能量流纹 + 顶部/底部亮边 + 菲涅尔边缘。
// UV.x 沿墙长方向（赛道纵深），UV.y 竖直。Compatibility / Web 可用。
uniform vec4 wall_color : source_color = vec4(0.15, 0.55, 1.0, 1.0);
uniform float base_alpha = 0.16;
uniform float scroll_speed = 1.6;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	float flow = sin((UV.x * 26.0 - TIME * scroll_speed * 3.0)
		+ sin(UV.y * 9.0 + TIME * 1.3) * 1.6) * 0.5 + 0.5;
	flow = pow(flow, 3.0);
	float sparkle = step(0.985, hash(floor(vec2(UV.x * 220.0 - TIME * 6.0, UV.y * 26.0))));
	float edge = smoothstep(0.0, 0.06, UV.y) * smoothstep(1.0, 0.94, UV.y);
	float rim = pow(1.0 - abs(dot(NORMAL, VIEW)), 2.0);
	float a = base_alpha + flow * 0.30 + sparkle * 0.35 + rim * 0.22;
	ALBEDO = wall_color.rgb * (0.75 + flow * 0.9 + sparkle * 0.8);
	ALPHA = a * edge;
	EMISSION = wall_color.rgb * (0.55 + flow * 0.85);
}
