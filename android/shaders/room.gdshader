// Материал отсканированной квартиры.
// Освещение уже «запечено» в фототекстуры скана, поэтому:
//  * днём (свет включён) цвет = фото × (тень от солнца персонажа: 1 → 1-shadow_strength);
//  * ночью (свет выключен) комнату освещает только фонарик (spot/omni) и слабый лунный фон.
shader_type spatial;
render_mode ambient_light_disabled, specular_disabled, cull_back, depth_draw_opaque;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float exposure = 1.0;
uniform float shadow_strength = 0.42;
uniform float night_ambient = 0.0;
uniform vec3 night_tint = vec3(0.55, 0.65, 1.0);
uniform float flash_gain = 1.6;

void fragment() {
	vec3 a = texture(albedo_tex, UV).rgb;
	ALBEDO = a;
	ROUGHNESS = 1.0;
	METALLIC = 0.0;
	SPECULAR = 0.0;
	EMISSION = a * night_ambient * night_tint;
}

void light() {
	if (LIGHT_IS_DIRECTIONAL) {
		DIFFUSE_LIGHT += LIGHT_COLOR / PI * exposure * mix(1.0 - shadow_strength, 1.0, ATTENUATION);
	} else {
		float ndl = max(dot(NORMAL, LIGHT), 0.0);
		DIFFUSE_LIGHT += LIGHT_COLOR / PI * ATTENUATION * mix(0.3, 1.0, ndl) * flash_gain;
	}
}
