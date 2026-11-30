extends Control

@onready var rec_label: Label = $RecLabel
@onready var time_label: Label = $TimeLabel
@onready var date_label: Label = $DateLabel
@onready var objective_label: Label = $ObjectiveLabel
@onready var plant_bar: ProgressBar = $PlantBar
@onready var end_label: Label = $EndLabel
@onready var chip_small: TextureRect = get_node("../../Lens/ChipSmall")
@onready var chip_big: TextureRect = get_node("../../Lens/ChipBig")
@onready var blood_1: TextureRect = get_node("../../Lens/Blood1")
@onready var blood_2: TextureRect = get_node("../../Lens/Blood2")

var elapsed := 0.0
var ended := false

@onready var fx: ColorRect = get_node("../../Effect/ColorRect")

@onready var weapon_icon: TextureRect = $AmmoBox/WeaponIcon
@onready var ammo_label: Label = $AmmoBox/AmmoLabel

var glow_t := 0.0
var is_reloading := false


func set_weapon(id: String, wname: String, mag: int, mags: int, melee: bool, reloading: bool) -> void:
	var path := "res://ui/icons/%s.png" % id
	weapon_icon.texture = load(path) if ResourceLoader.exists(path) else null
	is_reloading = reloading
	ammo_label.modulate = Color.WHITE
	if melee:
		ammo_label.text = wname
	elif reloading:
		ammo_label.text = "ПЕРЕЗАРЯДКА"
	else:
		ammo_label.text = "%d  |  %d" % [mag, mags]
		if mag <= 3:
			ammo_label.modulate = Color(1, 0.35, 0.3)
			
func set_damage_stage(stage: int) -> void:
	(fx.material as ShaderMaterial).set_shader_parameter("stage", stage)
	chip_small.visible = stage >= 2
	chip_big.visible = stage >= 4
	blood_1.visible = stage == 3
	blood_2.visible = stage >= 4
	
func _ready() -> void:
	add_to_group("hud")
	fx.material = fx.material.duplicate()
	set_damage_stage(0)
	var dt := Time.get_datetime_dict_from_system()
	date_label.text = "%04d-%02d-%02d  CAM-01" % [dt.year, dt.month, dt.day]
	plant_bar.visible = false
	end_label.visible = false


func _process(delta: float) -> void:
	elapsed += delta
	var h := int(elapsed / 3600.0)
	var m := int(elapsed / 60.0) % 60
	var s := int(elapsed) % 60
	time_label.text = "%02d:%02d:%02d" % [h, m, s]
	rec_label.visible = int(elapsed * 2.0) % 2 == 0
	glow_t += delta
	var pulse := 0.85 + 0.15 * sin(glow_t * 3.0)
	weapon_icon.modulate = Color(0.6, 1.0, 0.7, 0.45 if is_reloading else pulse)


func set_objective(text: String) -> void:
	objective_label.text = text


func set_progress(value: float) -> void:
	plant_bar.visible = value > 0.0 and value < 1.0
	plant_bar.value = value * 100.0


func show_end(text: String) -> void:
	ended = true
	end_label.text = text
	end_label.visible = true

func show_banner(text: String, seconds := 3.0) -> void:
	end_label.text = text
	end_label.visible = true
	await get_tree().create_timer(seconds).timeout
	if not ended:
		end_label.visible = false
