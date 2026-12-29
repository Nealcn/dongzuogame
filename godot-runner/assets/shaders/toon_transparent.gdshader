shader_type spatial;
render_mode specular_disabled, blend_mix, depth_draw_never, cull_disabled;

// toon.gdshader 的半透明版（水面/水洼用）
uniform vec4 albedo_color : source_color = vec4(1.0);
uniform vec4 shadow_tint : source_color = vec4(0.58, 0.64, 0.98, 1.0);
uniform vec4 rim_color : source_color = vec4(1.0, 0.92, 0.78, 1.0);
uniform float rim_strength = 0.25;
uniform vec4 emission_color : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float emission_energy = 0.0;

void fragment() {
	ALBEDO = albedo_color.rgb;
	ALPHA = albedo_color.a;
	ROUGHNESS = 1.0;
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	EMISSION = emission_color.rgb * emission_energy
		+ rim_color.rgb * rim * rim_strength * albedo_color.rgb;
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	float band = 0.12 + smoothstep(-0.25, 0.02, ndl) * 0.40
		+ smoothstep(0.32, 0.55, ndl) * 0.48;
	vec3 tint = mix(shadow_tint.rgb, vec3(1.0), band);
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * tint * 0.72;
}
