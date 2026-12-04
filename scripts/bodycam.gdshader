shader_type canvas_item;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;

uniform float distortion : hint_range(0.0, 0.5) = 0.12;         // сила широкоугольника
uniform float edge_blur : hint_range(0.0, 1.0) = 0.55;          // размытие к краям
uniform float blur_radius : hint_range(0.0, 4.0) = 1.6;         // радиус размытия
uniform float aberration : hint_range(0.0, 0.01) = 0.0018;      // цветная кайма по краям
uniform float vignette_strength : hint_range(0.0, 1.0) = 0.65;  // затемнение краёв
uniform float vignette_size : hint_range(0.2, 2.0) = 1.15;      // размер виньетки
uniform float contrast : hint_range(0.5, 1.5) = 1.03;
uniform float saturation : hint_range(0.0, 1.5) = 0.92;
uniform float exposure : hint_range(0.5, 1.5) = 1.0;
uniform float black_lift : hint_range(0.0, 0.2) = 0.015;        // чуть поднять тени
uniform float highlight_softness : hint_range(0.0, 1.0) = 0.18; // лёгкое свечение светлых зон
uniform float grain : hint_range(0.0, 0.1) = 0.01;              // очень слабый шум
uniform vec3 tint = vec3(1.0, 1.0, 1.0);

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123);
}

float luma(vec3 c) {
	return dot(c, vec3(0.299, 0.587, 0.114));
}

vec2 barrel_distort(vec2 uv, float amount) {
	vec2 p = uv * 2.0 - 1.0;
	float r2 = dot(p, p);
	p *= 1.0 + amount * r2;
	return p * 0.5 + 0.5;
}

vec3 sample_screen(vec2 uv) {
	return texture(screen_tex, uv).rgb;
}

vec3 sample_blur(vec2 uv, vec2 px, float radius) {
	vec3 col = vec3(0.0);
	col += texture(screen_tex, uv).rgb * 4.0;
	col += texture(screen_tex, uv + vec2( px.x, 0.0) * radius).rgb;
	col += texture(screen_tex, uv + vec2(-px.x, 0.0) * radius).rgb;
	col += texture(screen_tex, uv + vec2(0.0,  px.y) * radius).rgb;
	col += texture(screen_tex, uv + vec2(0.0, -px.y) * radius).rgb;
	col += texture(screen_tex, uv + vec2( px.x,  px.y) * radius).rgb;
	col += texture(screen_tex, uv + vec2(-px.x,  px.y) * radius).rgb;
	col += texture(screen_tex, uv + vec2( px.x, -px.y) * radius).rgb;
	col += texture(screen_tex, uv + vec2(-px.x, -px.y) * radius).rgb;
	return col / 12.0;
}

void fragment() {
	vec2 tex_size = vec2(textureSize(screen_tex, 0));
	vec2 px = 1.0 / tex_size;

	vec2 uv = SCREEN_UV;
	vec2 center_dist = uv * 2.0 - 1.0;
	float radial = length(center_dist);

	// Ширик / fisheye
	vec2 duv = barrel_distort(uv, distortion);

	// Не даём вылезать за экран
	duv = clamp(duv, px * 2.0, vec2(1.0) - px * 2.0);

	// Хроматическая аберрация к краям
	vec2 ab = center_dist * aberration * radial;
	vec3 base_col;
	base_col.r = texture(screen_tex, clamp(duv + ab, px, vec2(1.0) - px)).r;
	base_col.g = texture(screen_tex, duv).g;
	base_col.b = texture(screen_tex, clamp(duv - ab, px, vec2(1.0) - px)).b;

	// Размытие только ближе к краям
	float blur_mask = smoothstep(0.25, 1.0, radial) * edge_blur;
	vec3 blur_col = sample_blur(duv, px, blur_radius);
	vec3 col = mix(base_col, blur_col, blur_mask);

	// Мягкое свечение ярких мест
	float lum = luma(col);
	vec3 bloom = blur_col * smoothstep(0.65, 1.0, lum) * highlight_softness;
	col += bloom;

	// Тон изображения
	col *= exposure;
	col = max(col, vec3(0.0));
	col = col * (1.0 - black_lift) + black_lift;

	float gray = luma(col);
	col = mix(vec3(gray), col, saturation);
	col = (col - 0.5) * contrast + 0.5;
	col *= tint;

	// Очень слабый шум
	float n = hash(FRAGCOORD.xy + TIME * 60.0) - 0.5;
	col += n * grain;

	// Виньетка
	float vig = smoothstep(vignette_size, 0.35, radial);
	col *= mix(1.0 - vignette_strength, 1.0, vig);

	COLOR = vec4(clamp(col, 0.0, 1.0), 1.0);
}