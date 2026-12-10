extends VBoxContainer

@export_group("Position")
@export var screen_offset := Vector2(-120.0, -35.0)
@export var compensate_lens_distortion: bool = true
@export var fallback_distortion: float = 0.14

@export_group("Appearance")
@export var weapon_icon: Texture2D
@export var text_color := Color("#DCE2DF")
@export var rounds_font_size: int = 32
@export var mags_font_size: int = 16
@export var fade_in_speed: float = 9.0
@export var fade_out_speed: float = 14.0
@export var appearance_delay: float = 0.57
@export var disappear_before_end: float = 0.27

var player: CharacterBody3D
var anchor: Marker3D
var weapon_animation: Node
var ammo: Node
var effect_rect: ColorRect
var opacity: float = 0.0
var rounds_label: Label
var mags_label: Label
var icon_rect: TextureRect

func _ready() -> void:
	process_priority = 300
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	setup_interface()
	effect_rect = get_node_or_null("../../../Effect/ColorRect") as ColorRect
	modulate.a = 0.0
	hide()

func setup_interface() -> void:
	add_theme_constant_override("separation", 2)
	icon_rect = get_node_or_null("WeaponIcon") as TextureRect
	if icon_rect == null:
		icon_rect = TextureRect.new()
		icon_rect.name = "WeaponIcon"
		add_child(icon_rect)
		move_child(icon_rect, 0)
	icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon_rect.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	icon_rect.custom_minimum_size = Vector2(150, 47)
	icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	if weapon_icon != null:
		icon_rect.texture = weapon_icon
	elif icon_rect.texture == null:
		icon_rect.texture = make_default_icon()
	rounds_label = get_node_or_null("RoundsLabel") as Label
	if rounds_label == null:
		rounds_label = Label.new()
		rounds_label.name = "RoundsLabel"
		add_child(rounds_label)
	mags_label = get_node_or_null("MagsLabel") as Label
	if mags_label == null:
		mags_label = Label.new()
		mags_label.name = "MagsLabel"
		add_child(mags_label)
	var rec_label := get_parent().get_node_or_null("RecLabel") as Label
	for label in [rounds_label, mags_label]:
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.add_theme_color_override("font_color", text_color)
		label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.65))
		label.add_theme_constant_override("shadow_offset_x", 1)
		label.add_theme_constant_override("shadow_offset_y", 1)
		if rec_label != null:
			label.add_theme_font_override("font", rec_label.get_theme_font("font"))
	rounds_label.add_theme_font_size_override("font_size", rounds_font_size)
	mags_label.add_theme_font_size_override("font_size", mags_font_size)
	rounds_label.text = "00 / 30"
	mags_label.text = "MAGS: 00"

func make_default_icon() -> Texture2D:
	# Original, stylized inventory silhouette; replace with your own Texture2D if desired.
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="220" height="60" viewBox="0 0 220 60"><path fill="#DCE2DF" d="M4 18 L35 18 46 12 93 12 97 8 112 8 116 14 167 14 167 10 173 10 173 15 215 15 215 20 173 20 170 25 119 25 112 29 107 31 Q109 44 98 55 L85 50 Q94 40 92 30 L77 30 70 43 59 42 62 28 47 28 36 37 4 35 Z"/></svg>'
	var img := Image.new()
	if img.load_svg_from_string(svg) != OK:
		return null
	return ImageTexture.create_from_image(img)

func find_references() -> void:
	if not is_instance_valid(player):
		player = get_tree().get_first_node_in_group("player") as CharacterBody3D
	if player == null:
		return
	var shooting := player.get_node_or_null("WeaponShooting")
	if shooting == null:
		return
	if not is_instance_valid(ammo):
		ammo = shooting.get_node_or_null("MagazineSystem")
	if not is_instance_valid(weapon_animation):
		weapon_animation = shooting.get("weapon_animation") as Node
	if not is_instance_valid(anchor):
		var shot_origin := shooting.get("shot_origin") as Node3D
		if shot_origin != null:
			anchor = shot_origin.get_node_or_null("../AmmoHUDAnchor") as Marker3D

func _process(delta: float) -> void:
	find_references()
	if player == null or anchor == null or ammo == null or weapon_animation == null:
		hide_display()
		return
	if bool(player.get("dead")) or not player.is_physics_processing():
		hide_display()
		return
	var playback := weapon_animation.get("playback") as AnimationNodeStateMachinePlayback
	var inspecting: bool = (
		weapon_animation.get("active_action") == &"check_ammo"
	)
	if not inspecting or playback == null:
		hide_display()
		return
	var show_now := false
	if playback.get_current_node() == &"check_ammo":
		var clip_time := playback.get_current_play_position()
		var clip_length := playback.get_current_length()
		show_now = clip_time >= appearance_delay and clip_time < clip_length - disappear_before_end
	var target := 1.0 if show_now else 0.0
	var speed := fade_in_speed if show_now else fade_out_speed
	opacity = lerpf(opacity, target, 1.0 - exp(-speed * delta))
	if opacity < 0.01:
		hide()
		return
	var camera := get_viewport().get_camera_3d()
	if camera == null or camera.is_position_behind(anchor.global_position):
		hide()
		return
	var screen_position := camera.unproject_position(anchor.global_position)
	if compensate_lens_distortion:
		screen_position = undistort_hud_position(screen_position)
	# CanvasLayer may have its own transform; convert from viewport coordinates.
	global_position = get_canvas_transform().affine_inverse() * screen_position + screen_offset
	var rounds := int(ammo.get("magazine_rounds"))
	var capacity := maxi(int(ammo.get("magazine_capacity")), 1)
	var magazines: Array = ammo.get("spare_magazines")
	rounds_label.text = "%02d / %02d" % [rounds, capacity]
	mags_label.text = "MAGS: %02d" % magazines.size()
	modulate.a = opacity
	show()

func hide_display() -> void:
	opacity = 0.0
	modulate.a = 0.0
	hide()

func undistort_hud_position(screen_position: Vector2) -> Vector2:
	# Invert the radial mapping of the current bodycam.gdshader:
	# source = output * (1 + k * dot(output, output)) / (1 + 2*k).
	var k := fallback_distortion
	if is_instance_valid(effect_rect):
		@warning_ignore("shadowed_variable_base_class")
		var material := effect_rect.material as ShaderMaterial
		if material != null:
			var value = material.get_shader_parameter("distortion")
			if value is float or value is int:
				k = float(value)
	if k <= 0.0001:
		return screen_position
	var viewport_size := get_viewport().get_visible_rect().size
	if viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return screen_position
	var p := screen_position / viewport_size * 2.0 - Vector2.ONE
	var radius_squared := p.length_squared()
	var scale_factor := 1.0
	for i in range(6):
		var f := scale_factor + k * radius_squared * pow(scale_factor, 3.0) - (1.0 + 2.0 * k)
		var derivative := 1.0 + 3.0 * k * radius_squared * scale_factor * scale_factor
		scale_factor -= f / maxf(derivative, 0.001)
	return (p * scale_factor * 0.5 + Vector2(0.5, 0.5)) * viewport_size
