shader_type canvas_item;
render_mode unshaded;

uniform sampler2D screen_tex :
	hint_screen_texture,
	filter_linear_mipmap,
	repeat_disable;


// ---------- BASE IMAGE ----------

group_uniforms Image;

uniform float distortion : hint_range(0.0, 0.5) = 0.14;
uniform float edge_blur : hint_range(0.0, 1.0) = 0.35;
uniform float blur_radius : hint_range(0.0, 4.0) = 1.2;
uniform float aberration : hint_range(0.0, 0.01) = 0.0015;

uniform float contrast : hint_range(0.5, 1.5) = 1.04;
uniform float saturation : hint_range(0.0, 1.5) = 0.85;
uniform float exposure : hint_range(0.5, 1.5) = 1.0;

uniform float auto_exposure_strength :
	hint_range(0.0, 1.0) = 0.55;

uniform float black_lift : hint_range(0.0, 0.2) = 0.025;

uniform float highlight_softness :
	hint_range(0.0, 1.0) = 0.40;

uniform float grain : hint_range(0.0, 0.1) = 0.005;

uniform vec3 tint = vec3(1.0, 1.0, 1.0);


// ---------- DIGITAL VIDEO ----------

group_uniforms DigitalVideo;

uniform float pixel_size : hint_range(1.0, 6.0, 1.0) = 2.0;
uniform float shadow_noise : hint_range(0.0, 0.1) = 0.025;
uniform float compression_strength : hint_range(0.0, 0.1) = 0.018;
uniform float compression_block_size : hint_range(4.0, 32.0, 1.0) = 8.0;


// ---------- LENS FRAME ----------

group_uniforms Lens;

uniform float lens_frame_strength :
	hint_range(0.0, 1.0) = 0.98;

uniform float lens_frame_size :
	hint_range(0.6, 1.5) = 1.12;

uniform float lens_frame_softness :
	hint_range(0.01, 0.4) = 0.12;

uniform vec2 lens_offset = vec2(0.0);

uniform float lens_drift :
	hint_range(0.0, 0.05) = 0.018;


// ---------- LENS DUST ----------

group_uniforms Dust;

uniform float dirt_amount :
	hint_range(0.0, 1.0) = 0.8;

uniform float dirt_visibility :
	hint_range(0.0, 1.0) = 0.85;

uniform float dust_scale :
	hint_range(10.0, 200.0) = 22.0;

uniform float dust_glow :
	hint_range(0.0, 2.0) = 0.85;

uniform float dust_darkness :
	hint_range(0.0, 1.0) = 0.25;

uniform float dust_min_light :
	hint_range(0.0, 1.0) = 0.08;

uniform bool debug_dust = false;


// ---------- LIGHT SCATTERING ----------

group_uniforms Light;

uniform float light_scatter :
	hint_range(0.0, 0.5) = 0.12;

uniform float scatter_radius :
	hint_range(0.0, 7.0) = 5.0;


// ---------- CAMERA MOVEMENT ----------

group_uniforms Movement;

uniform float rolling_shutter :
	hint_range(0.0, 1.0) = 0.0;

uniform float rolling_frequency :
	hint_range(10.0, 200.0) = 85.0;

uniform vec2 motion_vec = vec2(0.0);

uniform float motion_blur :
	hint_range(0.0, 1.0) = 0.0;


// ---------- CAMERA DAMAGE ----------

group_uniforms Damage;

uniform int stage : hint_range(0, 4) = 0;

uniform float damage_noise :
	hint_range(0.0, 0.1) = 0.025;

uniform float damage_glitch :
	hint_range(0.0, 0.05) = 0.008;

group_uniforms;


// ---------- HELPERS ----------

float hash12(vec2 p) {

	vec3 p3 = fract(
		vec3(p.xyx) * 0.1031
	);

	p3 += dot(
		p3,
		p3.yzx + 33.33
	);

	return fract(
		(p3.x + p3.y) * p3.z
	);
}


float luma(vec3 c) {

	return dot(
		c,
		vec3(0.2126, 0.7152, 0.0722)
	);
}


vec2 safe_uv(vec2 uv, vec2 px) {

	return clamp(
		uv,
		px,
		vec2(1.0) - px
	);
}


// ---------- LENS DISTORTION ----------

vec2 barrel_distort(vec2 uv, float amount) {

	vec2 p = uv * 2.0 - 1.0;

	float r2 = dot(p, p);

	p *= 1.0 + amount * r2;

	p /= 1.0 + amount * 2.0;

	return p * 0.5 + 0.5;
}


// ---------- DUST GENERATION ----------

vec2 dust_blob(
	vec2 uv,
	float scale,
	float threshold
) {

	vec2 grid = uv * scale;

	vec2 id = floor(grid);

	vec2 local = fract(grid) - 0.5;

	float random_value = hash12(id);

	vec2 offset = vec2(
		hash12(id + vec2(13.1, 7.2)),
		hash12(id + vec2(8.7, 3.4))
	) - 0.5;

	offset *= 0.35;

	float size = mix(
		0.045,
		0.16,
		hash12(id + vec2(5.3, 12.6))
	);

	vec2 shape = local - offset;

	// Слегка вытянутые загрязнения
	shape.x *= mix(
		0.85,
		1.4,
		hash12(id + vec2(7.1, 2.8))
	);

	float d = length(shape);

	// Частица пыли
	float core = 1.0 - smoothstep(
		size * 0.25,
		size,
		d
	);

	// Расфокусированный ореол
	float halo = 1.0 - smoothstep(
		size * 0.45,
		size * 1.8,
		d
	);

	float enabled = step(
		threshold,
		random_value
	);

	return vec2(core, halo) * enabled;
}


vec2 dirt_mask(vec2 uv) {

	// Мелкие пылинки
	vec2 small = dust_blob(
		uv,
		dust_scale,
		0.92
	);

	// Крупная пыль
	vec2 large = dust_blob(
		uv + vec2(0.137, 0.273),
		dust_scale * 0.45,
		0.94
	);

	// Редкие пятна на объективе
	vec2 spots = dust_blob(
		uv + vec2(0.371, 0.184),
		dust_scale * 0.25,
		0.96
	);

	return clamp(
		small * 0.65 +
		large * 0.8 +
		spots * 0.45,
		vec2(0.0),
		vec2(1.0)
	);
}


// ---------- CHROMATIC ABERRATION ----------

vec3 sample_aberrated(
	vec2 uv,
	vec2 px,
	float radial,
	float lod
) {

	// Fast path when color separation is disabled.
	if (aberration <= 0.0) {
		return textureLod(screen_tex, safe_uv(uv, px), lod).rgb;
	}

	vec2 ab =
		(uv * 2.0 - 1.0) *
		aberration *
		radial;

	vec3 col;

	col.r = textureLod(
		screen_tex,
		safe_uv(uv + ab, px),
		lod
	).r;

	col.g = textureLod(
		screen_tex,
		safe_uv(uv, px),
		lod
	).g;

	col.b = textureLod(
		screen_tex,
		safe_uv(uv - ab, px),
		lod
	).b;

	return col;
}


// ---------- MOTION BLUR ----------

vec3 sample_motion(
	vec2 uv,
	vec2 px,
	vec2 dir
) {

	vec3 col = vec3(0.0);

	col += textureLod(
		screen_tex,
		safe_uv(uv - dir * 2.0, px),
		0.0
	).rgb * 0.12;

	col += textureLod(
		screen_tex,
		safe_uv(uv - dir, px),
		0.0
	).rgb * 0.22;

	col += textureLod(
		screen_tex,
		safe_uv(uv, px),
		0.0
	).rgb * 0.32;

	col += textureLod(
		screen_tex,
		safe_uv(uv + dir, px),
		0.0
	).rgb * 0.22;

	col += textureLod(
		screen_tex,
		safe_uv(uv + dir * 2.0, px),
		0.0
	).rgb * 0.12;

	return col;
}


// ---------- EXPOSURE ----------

float scene_key() {

	float k = 0.0;

	k += luma(textureLod(
		screen_tex,
		vec2(0.50, 0.50),
		5.0
	).rgb) * 0.40;

	k += luma(textureLod(
		screen_tex,
		vec2(0.28, 0.38),
		5.0
	).rgb) * 0.15;

	k += luma(textureLod(
		screen_tex,
		vec2(0.72, 0.38),
		5.0
	).rgb) * 0.15;

	k += luma(textureLod(
		screen_tex,
		vec2(0.35, 0.70),
		5.0
	).rgb) * 0.15;

	k += luma(textureLod(
		screen_tex,
		vec2(0.65, 0.70),
		5.0
	).rgb) * 0.15;

	return k;
}


// =================================================
// MAIN
// =================================================

void fragment() {

	vec2 px = SCREEN_PIXEL_SIZE;

	float aspect = px.y / px.x;

	vec2 uv = SCREEN_UV;

	float damage = clamp(
		float(stage) / 4.0,
		0.0,
		1.0
	);


	// ---------- FLOATING LENS ----------

	vec2 frame_shift =
		lens_offset +
		vec2(
			sin(TIME * 0.47),
			cos(TIME * 0.39)
		) * lens_drift;

	vec2 p =
		uv * 2.0 -
		1.0 -
		frame_shift * 2.0;

	p /= vec2(1.18, 1.15);

	float radius = length(p);

	float aperture = 1.0 - smoothstep(
		lens_frame_size,
		lens_frame_size + lens_frame_softness,
		radius
	);

	float lens_ring = smoothstep(
		lens_frame_size - 0.10,
		lens_frame_size - 0.02,
		radius
	) - smoothstep(
		lens_frame_size - 0.02,
		lens_frame_size + 0.03,
		radius
	);


	// ---------- OPTICS ----------

	vec2 duv = barrel_distort(
		uv,
		distortion
	);


	// ---------- ROLLING SHUTTER ----------

	duv.x += sin(
		duv.y * rolling_frequency +
		TIME * 35.0
	) * rolling_shutter * 0.0014;

	duv += motion_vec *
		(duv.y - 0.5) *
		rolling_shutter *
		0.06;


	// ---------- DAMAGE GLITCH ----------

	float frame = floor(TIME * 24.0);

	if (damage > 0.0 && damage_glitch > 0.0) {
		float row = floor(uv.y * 120.0);

		float glitch_event = step(
			0.88,
			hash12(vec2(frame, 17.0))
		);

		float glitch_line = step(
			0.94,
			hash12(vec2(row, frame))
		);

		float glitch_shift =
			hash12(vec2(row, frame + 2.0)) -
			0.5;

		duv.x +=
			glitch_shift *
			glitch_line *
			glitch_event *
			damage_glitch *
			damage;
	}

	duv = safe_uv(duv, px);

	float radial = length(
		duv * 2.0 - 1.0
	);


	// ---------- EDGE BLUR ----------

	float blur_mask = smoothstep(
		0.28,
		1.02,
		radius
	);

	float lod =
		blur_mask *
		edge_blur *
		blur_radius;

	// Pixel grid in screen-texture coordinates; keep mipmaps for optics.
	vec2 pixel_step = px * max(pixel_size, 1.0);
	vec2 pixel_uv = safe_uv(
		(floor(duv / pixel_step) + 0.5) * pixel_step,
		px
	);
	vec3 col = sample_aberrated(
		pixel_uv,
		px,
		radial,
		lod
	);


	// ---------- MOTION BLUR ----------

	if (motion_blur > 0.005) {

		vec2 motion_dir =
			motion_vec *
			(0.002 + 0.014 * motion_blur);

		vec3 motion_col = sample_motion(
			pixel_uv,
			px,
			motion_dir
		);

		col = mix(
			col,
			motion_col,
			motion_blur
		);
	}


	// ---------- LIGHT SCATTERING ----------

	vec3 scattered_light = vec3(0.0);
	float light_intensity = 0.0;
	bool dust_enabled = dirt_amount > 0.0 &&
		(dust_darkness > 0.0 || (dirt_visibility > 0.0 && dust_glow > 0.0));
	if (light_scatter > 0.0 || highlight_softness > 0.0 || dust_enabled) {
		scattered_light = textureLod(screen_tex, duv, scatter_radius).rgb;
		light_intensity = luma(scattered_light);
		float bright_mask = smoothstep(0.25, 0.85, light_intensity);
		col += scattered_light * bright_mask * light_scatter;
		float lum = luma(col);
		col += scattered_light * smoothstep(0.62, 1.0, lum) * highlight_softness * 0.35;
	}


	// ---------- AUTO EXPOSURE ----------

	float auto_exp = 1.0;
	if (auto_exposure_strength > 0.0) {
		float key = scene_key();
		auto_exp = mix(1.0, mix(1.22, 0.84,
			smoothstep(0.08, 1.0, key)), auto_exposure_strength);
	}


	// ---------- COLOR GRADING ----------

	col *= exposure * auto_exp;

	col = max(col, vec3(0.0));

	col =
		col * (1.0 - black_lift) +
		black_lift;

	float gray = luma(col);

	col = mix(
		vec3(gray),
		col,
		saturation
	);

	col =
		(col - 0.5) *
		contrast +
		0.5;

	col *= tint;

	col = clamp(
		col,
		0.0,
		1.0
	);


	// ---------- DIGITAL VIDEO ----------
	// Subtle simulated compression blocks (not a real video codec).
	float shadow_mask = 1.0 - smoothstep(0.03, 0.45, luma(col));
	if (compression_strength > 0.0) {
		vec2 block_id = floor(FRAGCOORD.xy / max(compression_block_size, 1.0));
		float block_noise = hash12(block_id + vec2(floor(TIME * 8.0), 17.0)) - 0.5;
		col += vec3(block_noise * compression_strength * shadow_mask);
	}


	// ---------- LENS DUST ----------

	float dust_core = 0.0;
	float dust_halo = 0.0;
	// Keep the debug mode working even when dirt is disabled.
	float light_response = smoothstep(dust_min_light, 0.45, light_intensity);
	if (debug_dust || (dust_enabled && light_response > 0.0)) {
		vec2 dust_uv = uv - frame_shift;
		dust_uv.x *= aspect;
		vec2 dirt = dirt_mask(dust_uv);
		dust_core = dirt.x;
		dust_halo = dirt.y;
		col *= 1.0 - dust_core * dirt_amount * dust_darkness * light_response;
		vec3 dust_color = mix(vec3(0.8, 0.85, 0.9), scattered_light, 0.45);
		col += dust_color * dust_halo * dirt_amount * dirt_visibility * dust_glow * light_response * 0.45;
	}


	// ---------- SENSOR NOISE ----------

	float noise_strength = grain + shadow_noise * shadow_mask + damage * damage_noise;
	if (noise_strength > 0.0) {
		float n = hash12(FRAGCOORD.xy + vec2(frame * 13.0, frame * 7.0)) - 0.5;
		col += n * noise_strength;
	}


	// ---------- LENS FRAME ----------

	col *= mix(
		1.0 - lens_frame_strength,
		1.0,
		aperture
	);

	col += vec3(
		0.035,
		0.04,
		0.045
	) * lens_ring * 0.55;


	// ---------- DUST DEBUG ----------

	if (debug_dust) {

		col = vec3(
			dust_core * 0.5 +
			dust_halo
		);
	}


	// ---------- FINAL ----------

	COLOR = vec4(
		clamp(col, 0.0, 1.0),
		1.0
	);
}