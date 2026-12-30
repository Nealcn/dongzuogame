shader_type spatial;
render_mode cull_disabled;

// 卡通色阶着色：3 档光照 + 蓝紫色阴影 + 暖色边缘光，与 VRM MToon 人物统一风格。
// Compatibility / Web 可用，单光源下开销与普通 Lambert 相当。
uniform vec4 albedo_color : source_color = vec4(1.0);
uniform sampler2D albedo_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float use_texture = 0.0;
uniform vec4 shadow_tint : source_color = vec4(0.58, 0.64, 0.98, 1.0);
uniform vec4 rim_color : source_color = vec4(1.0, 0.92, 0.78, 1.0);
uniform float rim_strength = 0.18;
uniform vec4 emission_color : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float emission_energy = 0.0;
// 画面六技 v28：程序化表面（噪点 albedo / 法线 / 粗糙度），use_surface>0 时启用
uniform sampler2D normal_texture : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D roughness_texture : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float use_surface = 0.0;
uniform vec2 uv_scale = vec2(1.0);
uniform float normal_strength = 0.7;
uniform float roughness_value = 0.92;
uniform float specular_strength = 0.35;
uniform float alpha_cutoff = 0.0;

void fragment() {
	vec4 col = albedo_color;
	if (use_texture > 0.5) {
		col *= texture(albedo_texture, UV * uv_scale);
	}
	if (alpha_cutoff > 0.01) {
		// Compatibility 下 ALPHA_SCISSOR_THRESHOLD 不可靠，改用 discard 做叶卡镂空
		if (col.a < alpha_cutoff) {
			discard;
		}
	}
	ALBEDO = col.rgb;
	ROUGHNESS = roughness_value;
	SPECULAR = specular_strength;
	if (use_surface > 0.5) {
		NORMAL_MAP = texture(normal_texture, UV * uv_scale).rgb;
		NORMAL_MAP_DEPTH = normal_strength;
		ROUGHNESS = texture(roughness_texture, UV * uv_scale).r;
	}
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	EMISSION = emission_color.rgb * emission_energy
		+ rim_color.rgb * rim * rim_strength * col.rgb;
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	// 3 档色阶：阴影档 / 中间档 / 亮档，边缘用 smoothstep 柔化避免锯齿
	// 阴影档抬到 0.12（原为 0）：背光面保留一点颜色而不是死黑
	float band = 0.12 + smoothstep(-0.25, 0.02, ndl) * 0.40
		+ smoothstep(0.32, 0.55, ndl) * 0.48;
	vec3 tint = mix(shadow_tint.rgb, vec3(1.0), band);
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * tint * 0.72;
	// 粗糙度驱动的高光：泥坑湿润/板岩半光滑才有，草地土路近哑光
	if (use_surface > 0.5 && specular_strength > 0.01) {
		vec3 hv = normalize(LIGHT + VIEW);
		float shininess = mix(90.0, 6.0, ROUGHNESS);
		float spec = pow(clamp(dot(NORMAL, hv), 0.0, 1.0), shininess);
		SPECULAR_LIGHT += LIGHT_COLOR * ATTENUATION * spec
			* specular_strength * (1.0 - ROUGHNESS) * step(0.0, ndl);
	}
}
