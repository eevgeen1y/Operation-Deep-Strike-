shader_type spatial;
render_mode cull_back;

uniform sampler2D dirt_tex : source_color, filter_nearest, repeat_enable;
uniform sampler2D grass_tex : source_color, filter_nearest, repeat_enable;
uniform sampler2D gravel_tex : source_color, filter_nearest, repeat_enable;
uniform sampler2D mask_noise : repeat_enable;
uniform float tile = 0.35;
uniform vec3 tint : source_color = vec3(0.72, 0.70, 0.66);

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 uv = wpos.xz * tile;
	float n = texture(mask_noise, wpos.xz * 0.01).r;
	float n2 = texture(mask_noise, wpos.xz * 0.035 + 3.7).r;

	vec3 dirt = texture(dirt_tex, uv).rgb;
	vec3 sand = texture(grass_tex, uv * 1.3).rgb;
	vec3 gravel = texture(gravel_tex, uv * 1.1).rgb;

	// приводим все слои к одной палитре
	vec3 base = vec3(0.50, 0.47, 0.42);
	dirt = mix(vec3(dot(dirt, vec3(0.333))), dirt, 0.4) * base * 2.0;
	sand = mix(vec3(dot(sand, vec3(0.333))), sand, 0.3) * base * 2.0;
	gravel = mix(vec3(dot(gravel, vec3(0.333))), gravel, 0.1) * base * 1.7;

	float g = smoothstep(0.50, 0.85, n);
	float r = smoothstep(0.62, 0.95, n2) * (1.0 - g) * 0.6;
	vec3 col = mix(dirt, sand, g);
	col = mix(col, gravel, r);

	ALBEDO = col * tint;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}