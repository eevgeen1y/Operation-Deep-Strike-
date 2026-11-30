shader_type canvas_item;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear;

uniform float distortion : hint_range(0.0, 1.0) = 0.18;   // широкий угол без чёрных углов
uniform float aberration : hint_range(0.0, 0.01) = 0.0012; // цветная кайма только к краям
uniform float soften : hint_range(0.0, 1.0) = 0.25;        // мягкость дешёвого сенсора
uniform float sharpen : hint_range(0.0, 1.5) = 0.45;       // програмная резкость (ореолы у контуров)
uniform float bloom_strength : hint_range(0.0, 1.0) = 0.35;
uniform float noise_amount : hint_range(0.0, 0.2) = 0.05;  // шум, сильнее в тенях
uniform float chroma_noise : hint_range(0.0, 0.1) = 0.02;
uniform float compression : hint_range(0.0, 1.0) = 0.35;   // блоки сжатия
uniform float banding : hint_range(0.0, 1.0) = 0.6;        // ступеньки на градиентах
uniform float shadow_lift : hint_range(0.0, 0.2) = 0.05;   // подняты чёрные
uniform float saturation : hint_range(0.0, 1.0) = 0.82;
uniform float contrast : hint_range(0.5, 1.5) = 1.0;
uniform float flicker : hint_range(0.0, 0.1) = 0.025;      // «дыхание» экспозиции
uniform float wobble : hint_range(0.0, 0.003) = 0.0006;    // лёгкое покачивание строк
uniform float glitch_strength : hint_range(0.0, 0.02) = 0.003;
uniform vec3 tint = vec3(0.96, 1.0, 0.97);
uniform float black_vignette : hint_range(0.0, 1.0) = 0.9;  // насколько чёрные края
uniform float vignette_start : hint_range(0.3, 1.2) = 0.72; // где начинает темнеть
uniform float vignette_end : hint_range(0.8, 1.6) = 1.3;    // где становится полностью чёрным

uniform int stage = 0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

float luma(vec3 c) {
	return dot(c, vec3(0.299, 0.587, 0.114));
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r2 = dot(p, p);
	float k = float(stage);
	float noise_extra = stage > 0 ? 0.015 + 0.004 * k : 0.0;

	// широкоугольник: центр увеличен, края сжаты, углы остаются в кадре
	vec2 d = p * (1.0 + distortion * r2) / (1.0 + 2.0 * distortion);
	vec2 st = d * 0.5 + 0.5;

	// лёгкое «плавание» строк (rolling shutter)
	st.x += sin(st.y * 35.0 + TIME * 1.7) * wobble;

	// редкие сбои строк
	float t12 = floor(TIME * 8.0);
	float line = floor(st.y * 90.0);
	float g = step(0.992 - 0.012 * k, hash(vec2(line, t12)));
	st.x += g * (hash(vec2(t12, line)) - 0.5) * glitch_strength * 4.0;

	vec2 px = SCREEN_PIXEL_SIZE;

	// центр и размытая копия для резкости и свечения
	vec3 c0 = texture(screen_tex, st).rgb;
	vec3 b = texture(screen_tex, st + vec2(px.x, 0.0) * 1.5).rgb;
	b += texture(screen_tex, st - vec2(px.x, 0.0) * 1.5).rgb;
	b += texture(screen_tex, st + vec2(0.0, px.y) * 1.5).rgb;
	b += texture(screen_tex, st - vec2(0.0, px.y) * 1.5).rgb;
	b *= 0.25;

	// мягкий сенсор + программная резкость (даёт характерные ореолы у контуров)
	vec3 col = mix(c0, b, soften) + (c0 - b) * sharpen;

	// хроматическая аберрация только к краям кадра
	vec2 off = p * aberration * (0.3 + r2);
	col.r = mix(col.r, texture(screen_tex, st + off).r, 0.7);
	col.b = mix(col.b, texture(screen_tex, st - off).b, 0.7);

	// блоки сжатия видео: в тёмных, плоских местах картинка собирается квадратами
	vec2 block_uv = (floor(FRAGCOORD.xy / 6.0) * 6.0 + 3.0) * px;
	vec3 blk = texture(screen_tex, block_uv + (st - UV)).rgb;
	float flat_dark = (1.0 - smoothstep(0.0, 0.5, luma(col))) * compression;
	col = mix(col, blk, flat_dark * 0.5);

	// пересвет: светлые места растекаются
	float lb = luma(b);
	col += b * smoothstep(0.5, 1.0, lb) * bloom_strength;

	// кривая дешёвой камеры: приподнятые тени, чуть тусклые цвета
	col = pow(max(col, vec3(0.0)), vec3(0.93));
	col = col * (1.0 - shadow_lift) + shadow_lift;
	float gr = luma(col);
	col = mix(vec3(gr), col, saturation);
	col = (col - 0.5) * contrast + 0.5;
	col *= tint;

	// автоэкспозиция «дышит»
	col *= 1.0 + sin(TIME * 0.9) * flicker + (hash(vec2(floor(TIME * 10.0), 1.0)) - 0.5) * flicker * 0.6;

	// шум: сильнее в тёмных местах, плюс цветной шум
	float tn = floor(TIME * 15.0) * 17.0;
	float n = hash(FRAGCOORD.xy + tn) - 0.5;
	float dark = 1.0 - clamp(luma(col) * 1.6, 0.0, 1.0);
	col += n * (noise_amount + noise_extra) * (0.35 + dark * 1.4);
	col += vec3(hash(FRAGCOORD.xy + tn + 3.1), hash(FRAGCOORD.xy + tn + 7.7),
			hash(FRAGCOORD.xy + tn + 11.3)) * chroma_noise - chroma_noise * 0.5;

	// ступеньки на градиентах (мало бит на канал)
	float levels = mix(255.0, 40.0, banding);
	col = floor(col * levels + 0.5) / levels;

	// чёрная виньетка: форма между кругом и прямоугольником, как у линзы камеры
	float rd = pow(pow(abs(p.x), 2.6) + pow(abs(p.y), 2.6), 1.0 / 2.6);
	float vig = smoothstep(vignette_start, vignette_end, rd);
	col *= 1.0 - vig * black_vignette;

	COLOR = vec4(clamp(col, 0.0, 1.0), 1.0);
}