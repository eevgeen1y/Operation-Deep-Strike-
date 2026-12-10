shader_type canvas_item;

uniform float strength : hint_range(0.0, 1.0) = 1.0;
uniform float noise_speed = 25.0;
uniform float grain_size = 1.5;
uniform float scanline_strength = 0.3;
uniform float interference_strength = 0.65;

float hash(vec2 p) {
	return fract(
		sin(dot(p, vec2(127.1, 311.7))) * 43758.5453
	);
}

void fragment() {

	vec2 uv = UV;

	float frame = floor(TIME * noise_speed);

	// Горизонтальные разрывы сигнала
	float row = floor(uv.y * 90.0);

	float glitch = step(
		0.85,
		hash(vec2(row, frame))
	);

	float shift = (
		hash(vec2(row, frame + 12.0)) - 0.5
	);

	uv.x += shift * glitch * 0.08 * strength;

	// Телевизионный шум
	vec2 pixel = floor(
		uv / SCREEN_PIXEL_SIZE / grain_size
	);

	float grain = hash(
		pixel + vec2(frame * 13.0, frame * 7.0)
	);

	// Горизонтальные линии
	float scanline = sin(
		UV.y * 900.0 + TIME * 12.0
	) * 0.5 + 0.5;

	// Движущиеся полосы помех
	float band_position = fract(TIME * 0.65);

	float band = 1.0 - smoothstep(
		0.0,
		0.045,
		abs(UV.y - band_position)
	);

	// Случайные горизонтальные полосы
	float interference = step(
		0.96,
		hash(vec2(floor(UV.y * 180.0), frame))
	);

	// Нерегулярное мерцание
	float flicker = mix(
		0.45,
		1.0,
		hash(vec2(frame, 5.0))
	);

	float noise = grain * 0.65;

	noise += scanline * scanline_strength;
	noise += band * interference_strength;
	noise += interference * 0.3;

	noise = clamp(noise, 0.0, 1.0);

	float alpha = noise * strength * flicker;

	COLOR = vec4(
		vec3(noise),
		alpha
	);
}