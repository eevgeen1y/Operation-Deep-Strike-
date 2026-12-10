shader_type spatial;

render_mode unshaded, blend_add, cull_front,
	depth_draw_never, depth_test_disabled,
	fog_disabled, shadows_disabled;

uniform sampler2D depth_texture :
	hint_depth_texture, filter_nearest, repeat_disable;

uniform vec3 light_color : source_color =
	vec3(1.0, 0.97, 0.90);

uniform float intensity : hint_range(0.0, 0.5) = 0.01;
uniform float beam_width : hint_range(0.05, 0.15) = 0.125;

varying vec3 local_pos;
varying vec3 local_camera;

void vertex() {
	local_pos = VERTEX;

	local_camera = (
		inverse(MODEL_MATRIX) *
		vec4(CAMERA_POSITION_WORLD, 1.0)
	).xyz;
}

void fragment() {
	vec3 rd = normalize(local_pos - local_camera);

	vec3 direction_sign = mix(
		vec3(-1.0),
		vec3(1.0),
		step(vec3(0.0), rd)
	);

	vec3 inv_rd = direction_sign /
		max(abs(rd), vec3(0.00001));

	vec3 a = (vec3(-4.5, -4.5, -15.0)
		- local_camera) * inv_rd;

	vec3 b = (vec3(4.5, 4.5, 15.0)
		- local_camera) * inv_rd;

	vec3 near_t = min(a, b);
	vec3 far_t = max(a, b);

	float start = max(
		max(near_t.x, near_t.y),
		max(near_t.z, 0.0)
	);

	float end = min(
		min(far_t.x, far_t.y),
		far_t.z
	);

	// Учитываем препятствия
	float depth = texture(depth_texture, SCREEN_UV).r;

	if (depth > 0.000001) {
		vec4 scene_pos = INV_PROJECTION_MATRIX *
			vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);

		scene_pos.xyz /= scene_pos.w;

		float ray_scale = length(
			(MODEL_MATRIX * vec4(rd, 0.0)).xyz
		);

		end = min(
			end,
			length(scene_pos.xyz) / max(ray_scale, 0.001)
		);
	}

	float total = 0.0;
	float step_size = max(end - start, 0.0) / 16.0;

	// Рассеивание света в воздухе
	for (int i = 0; i < 16; i++) {
		float t = start + (float(i) + 0.5) * step_size;

		vec3 p = local_camera + rd * t;

		float distance = 15.0 - p.z;
		float radius = max(distance * beam_width, 0.01);

		float radial = length(p.xy) / radius;

		float edge = 1.0 - smoothstep(0.45, 1.0, radial);

		float fade =
			smoothstep(0.0, 0.3, distance) *
			(1.0 - smoothstep(10.0, 30.0, distance));

		total += edge * fade * step_size;
	}

	ALBEDO = light_color;
	ALPHA = clamp(total * intensity, 0.0, 0.5);
}