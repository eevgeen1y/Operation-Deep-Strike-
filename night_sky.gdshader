shader_type sky;

uniform vec3 top_color : source_color = vec3(0.008, 0.012, 0.03);
uniform vec3 horizon_color : source_color = vec3(0.06, 0.08, 0.11);
uniform float stars_amount : hint_range(0.0, 0.01) = 0.0025;

float hash3(vec3 p) {
	return fract(sin(dot(p, vec3(12.9898, 78.233, 37.719))) * 43758.5453);
}

void sky() {
	float h = clamp(EYEDIR.y, 0.0, 1.0);
	vec3 col = mix(horizon_color, top_color, pow(h, 0.45));
	vec3 cell = floor(EYEDIR * 260.0);
	float star = step(1.0 - stars_amount, hash3(cell));
	float twinkle = 0.55 + 0.45 * sin(TIME * (1.0 + hash3(cell + 3.0) * 3.0) + hash3(cell) * 6.28);
	col += star * smoothstep(0.08, 0.35, EYEDIR.y) * twinkle * vec3(0.85, 0.9, 1.0);
	COLOR = col;
}