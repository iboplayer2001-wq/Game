extends Control
## لعبة "ذوبان الجليد": انقر لإذابة الجبال، اجمع العملات، وطوّر أدواتك.

const IceField := preload("res://ice_field.gd")

const SAVE_PATH := "user://icemelt_save.json"
const MAX_OFFLINE := 8.0 * 3600.0
const CRIT_MULT := 5.0

const MOUNTAIN_NAMES := [
	"تلة الصقيع", "جبل الجليد", "القمة المتجمدة", "النهر الجليدي",
	"قلعة الثلج", "جبل الشتاء", "عملاق القطب",
]

const TOOLS := [
	{"id": "finger", "name": "الإصبع الدافئ", "desc": "+1 قوة لكل نقرة", "base": 10.0, "grow": 1.15, "cap": 0},
	{"id": "heater", "name": "المدفأة", "desc": "+2 ذوبان تلقائي في الثانية", "base": 60.0, "grow": 1.17, "cap": 0},
	{"id": "lamp", "name": "مصباح الشمس", "desc": "+12 ذوبان تلقائي في الثانية", "base": 800.0, "grow": 1.19, "cap": 0},
	{"id": "multi", "name": "مضاعف الحرارة", "desc": "+25% على كل الحرارة", "base": 300.0, "grow": 1.35, "cap": 0},
	{"id": "crit", "name": "الضربة الحارة", "desc": "+2% فرصة ضربة قوية x5", "base": 150.0, "grow": 1.30, "cap": 25},
	{"id": "lucky", "name": "جامع العملات", "desc": "+10% عملات من كل جبل", "base": 200.0, "grow": 1.32, "cap": 0},
]

var coins := 0.0
var total_coins := 0.0
var level := 1
var hp := 40.0
var crystals := 0
var upg := {}

var ice: IceField
var coins_label: Label
var info_label: Label
var mountain_label: Label
var hp_bar: ProgressBar
var shop_box: VBoxContainer
var buttons := {}
var prestige_btn: Button
var prestige_dialog: ConfirmationDialog
var toast_label: Label
var sfx := {}
var ui_timer := 0.0
var save_timer := 0.0


func _ready() -> void:
	randomize()
	for t in TOOLS:
		upg[t.id] = 0
	hp = mountain_hp()
	_setup_theme()
	_build_ui()
	_setup_audio()
	var away := load_game()
	hp = clampf(hp, 1.0, mountain_hp())
	ice.set_mountain(level * 7919)
	if away > 30.0:
		_apply_offline(away)
	_refresh()


# ---------------------------------------------------------------- الحسابات

func lvl(id: String) -> int:
	return int(upg.get(id, 0))


func prestige_mult() -> float:
	return 1.0 + crystals * 0.10


func heat_mult() -> float:
	return (1.0 + lvl("multi") * 0.25) * prestige_mult()


func tap_power() -> float:
	return (1.0 + lvl("finger")) * heat_mult()


func dps() -> float:
	return (lvl("heater") * 2.0 + lvl("lamp") * 12.0) * heat_mult()


func crit_chance() -> float:
	return minf(0.02 * lvl("crit"), 0.5)


func coin_mult() -> float:
	return 1.0 + lvl("lucky") * 0.10


func mountain_hp() -> float:
	return 40.0 * pow(1.45, level - 1)


func mountain_reward() -> float:
	return 25.0 * pow(1.42, level - 1) * coin_mult()


func prestige_gain() -> int:
	if level < 10:
		return 0
	return floori(level / 5.0)


func tool_cost(t: Dictionary) -> float:
	var base: float = t.base
	var grow: float = t.grow
	return floorf(base * pow(grow, lvl(t.id)))


func _tool(id: String) -> Dictionary:
	for t in TOOLS:
		if t.id == id:
			return t
	return {}


func fmt(n: float) -> String:
	var suffixes := ["", "K", "M", "B", "T", "Qa", "Qi"]
	var i := 0
	while n >= 1000.0 and i < suffixes.size() - 1:
		n /= 1000.0
		i += 1
	if i == 0:
		return "%d" % int(n) if n >= 10.0 else "%.1f" % n
	return "%.2f%s" % [n, suffixes[i]]


func _mountain_name() -> String:
	return MOUNTAIN_NAMES[(level - 1) % MOUNTAIN_NAMES.size()]


# ---------------------------------------------------------------- اللعب

func _process(delta: float) -> void:
	var d := dps()
	if d > 0.0:
		melt(d * delta)
		if randf() < delta * 6.0:
			ice.add_passive_drop()
	ice.ratio = clampf(hp / mountain_hp(), 0.0, 1.0)
	hp_bar.value = ice.ratio

	ui_timer += delta
	if ui_timer >= 0.12:
		ui_timer = 0.0
		_refresh()

	save_timer += delta
	if save_timer >= 10.0:
		save_timer = 0.0
		save_game()


func melt(amount: float) -> void:
	hp -= amount
	var guard := 0
	while hp <= 0.0 and guard < 25:
		var carry := -hp
		_finish_mountain()
		hp = mountain_hp() - carry
		guard += 1
	if hp <= 0.0:
		hp = 1.0


func _finish_mountain() -> void:
	var reward := mountain_reward()
	coins += reward
	total_coins += reward
	level += 1
	ice.set_mountain(level * 7919)
	ice.burst("+" + fmt(reward))
	_play("coin", randf_range(0.95, 1.1))


func _on_ice_tapped(pos: Vector2) -> void:
	var dmg := tap_power()
	var crit := randf() < crit_chance()
	if crit:
		dmg *= CRIT_MULT
	melt(dmg)
	ice.add_hit(pos, fmt(dmg), crit)
	if crit:
		_play("crit", randf_range(0.95, 1.1))
	else:
		_play("tap", randf_range(0.9, 1.3))


func _buy(id: String) -> void:
	var t := _tool(id)
	if t.is_empty():
		return
	var mx: int = t.cap
	if mx > 0 and lvl(id) >= mx:
		return
	var cost := tool_cost(t)
	if coins < cost:
		_play("deny")
		return
	coins -= cost
	upg[id] = lvl(id) + 1
	_play("buy", randf_range(0.95, 1.15))
	_refresh()


func _ask_prestige() -> void:
	var g := prestige_gain()
	prestige_dialog.dialog_text = "ستبدأ من جديد وتخسر العملات والتطويرات، لكنك تحصل على %d بلورة تزيد كل الحرارة بنسبة %d%% بشكل دائم.\nهل تريد المتابعة؟" % [g, g * 10]
	prestige_dialog.popup_centered(Vector2i(900, 420))


func _do_prestige() -> void:
	crystals += prestige_gain()
	coins = 0.0
	level = 1
	for k in upg:
		upg[k] = 0
	hp = mountain_hp()
	ice.set_mountain(level * 7919)
	_play("buy")
	_toast("بلورات الجليد: %d  (حرارة x%.1f)" % [crystals, prestige_mult()])
	save_game()
	_refresh()


func _apply_offline(secs: float) -> void:
	var d := dps()
	if d <= 0.0:
		return
	var per_hp := mountain_reward() / mountain_hp()
	var gain := d * secs * per_hp * 0.5
	coins += gain
	total_coins += gain
	var hours := int(secs / 3600.0)
	var mins := int(fmod(secs, 3600.0) / 60.0)
	_toast("أثناء غيابك (%d ساعة و %d دقيقة) ذاب الجليد وجمعت %s عملة" % [hours, mins, fmt(gain)])


# ---------------------------------------------------------------- الحفظ

func save_game() -> void:
	var data := {
		"coins": coins,
		"total": total_coins,
		"level": level,
		"hp": hp,
		"crystals": crystals,
		"upg": upg,
		"time": Time.get_unix_time_from_system(),
	}
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(data))


func load_game() -> float:
	if not FileAccess.file_exists(SAVE_PATH):
		return 0.0
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		return 0.0
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		return 0.0
	var d: Dictionary = parsed
	coins = float(d.get("coins", 0.0))
	total_coins = float(d.get("total", 0.0))
	level = maxi(1, int(d.get("level", 1)))
	crystals = int(d.get("crystals", 0))
	var u: Dictionary = d.get("upg", {})
	for k in u:
		if upg.has(k):
			upg[k] = int(u[k])
	hp = float(d.get("hp", mountain_hp()))
	var saved := float(d.get("time", 0.0))
	if saved <= 0.0:
		return 0.0
	return clampf(Time.get_unix_time_from_system() - saved, 0.0, MAX_OFFLINE)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_CLOSE_REQUEST:
		save_game()


# ---------------------------------------------------------------- الواجهة

func _flat(color: Color, radius: int = 24, margin: int = 20) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(radius)
	sb.set_content_margin_all(margin)
	return sb


func _label(text: String, font_size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


func _style_button(b: Button, color: Color) -> void:
	b.add_theme_stylebox_override("normal", _flat(color, 26, 16))
	b.add_theme_stylebox_override("hover", _flat(color.lightened(0.1), 26, 16))
	b.add_theme_stylebox_override("pressed", _flat(color.darkened(0.15), 26, 16))
	b.add_theme_stylebox_override("disabled", _flat(Color("23405f"), 26, 16))
	b.add_theme_color_override("font_color", Color.WHITE)
	b.add_theme_color_override("font_disabled_color", Color("8aa4c0"))
	b.add_theme_font_size_override("font_size", 30)


func _setup_theme() -> void:
	# خط النظام يضمن ظهور الحروف العربية على أجهزة أندرويد.
	var sys := SystemFont.new()
	sys.font_names = PackedStringArray(["Noto Sans Arabic", "Noto Naskh Arabic", "Roboto", "sans-serif"])
	var th := Theme.new()
	th.default_font = sys
	th.default_font_size = 34
	theme = th


func _build_ui() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)

	var bg := ColorRect.new()
	bg.color = Color("0b1d3a")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_top", 56)
	margin.add_theme_constant_override("margin_bottom", 24)
	add_child(margin)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 14)
	margin.add_child(root)

	# اللوحة العلوية
	var top := PanelContainer.new()
	top.add_theme_stylebox_override("panel", _flat(Color("12305a"), 28, 20))
	root.add_child(top)
	var tv := VBoxContainer.new()
	tv.add_theme_constant_override("separation", 8)
	top.add_child(tv)

	coins_label = _label("", 62, Color("ffd34d"))
	tv.add_child(coins_label)
	mountain_label = _label("", 36, Color.WHITE)
	tv.add_child(mountain_label)

	hp_bar = ProgressBar.new()
	hp_bar.min_value = 0.0
	hp_bar.max_value = 1.0
	hp_bar.step = 0.0001
	hp_bar.value = 1.0
	hp_bar.show_percentage = false
	hp_bar.custom_minimum_size = Vector2(0, 30)
	hp_bar.add_theme_stylebox_override("background", _flat(Color("0b1d3a"), 15, 0))
	hp_bar.add_theme_stylebox_override("fill", _flat(Color("6fd0ff"), 15, 0))
	tv.add_child(hp_bar)

	info_label = _label("", 26, Color("9fd3ff"))
	tv.add_child(info_label)

	# منطقة الجبل
	ice = IceField.new()
	ice.size_flags_vertical = Control.SIZE_EXPAND_FILL
	ice.custom_minimum_size = Vector2(0, 560)
	ice.tapped.connect(_on_ice_tapped)
	root.add_child(ice)

	# زر الذوبان الكبير (يظهر عند المستوى 10)
	prestige_btn = Button.new()
	prestige_btn.custom_minimum_size = Vector2(0, 96)
	prestige_btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_style_button(prestige_btn, Color("7b4bd6"))
	prestige_btn.pressed.connect(_ask_prestige)
	prestige_btn.visible = false
	root.add_child(prestige_btn)

	# المتجر
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 520)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(scroll)
	shop_box = VBoxContainer.new()
	shop_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	shop_box.add_theme_constant_override("separation", 12)
	scroll.add_child(shop_box)
	for t in TOOLS:
		var b := Button.new()
		b.custom_minimum_size = Vector2(0, 150)
		_style_button(b, Color("1c6bb0"))
		b.pressed.connect(_buy.bind(t.id))
		shop_box.add_child(b)
		buttons[t.id] = b

	# نافذة التأكيد
	prestige_dialog = ConfirmationDialog.new()
	prestige_dialog.title = "الذوبان الكبير"
	prestige_dialog.dialog_autowrap = true
	prestige_dialog.get_ok_button().text = "تأكيد"
	prestige_dialog.get_cancel_button().text = "إلغاء"
	prestige_dialog.confirmed.connect(_do_prestige)
	add_child(prestige_dialog)

	# رسالة عائمة
	toast_label = _label("", 30, Color.WHITE)
	toast_label.add_theme_stylebox_override("normal", _flat(Color(0, 0, 0, 0.78), 22, 18))
	toast_label.custom_minimum_size = Vector2(900, 0)
	toast_label.position = Vector2(90, 280)
	toast_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast_label.modulate.a = 0.0
	add_child(toast_label)


func _refresh() -> void:
	coins_label.text = "العملات: %s" % fmt(coins)
	mountain_label.text = "%s  •  المستوى %d" % [_mountain_name(), level]
	info_label.text = "النقرة: %s  |  ذوبان/ث: %s  |  مكافأة الجبل: %s" % [fmt(tap_power()), fmt(dps()), fmt(mountain_reward())]
	for t in TOOLS:
		var b: Button = buttons[t.id]
		var l := lvl(t.id)
		var mx: int = t.cap
		var maxed := mx > 0 and l >= mx
		var cost := tool_cost(t)
		var cost_txt := "الحد الأقصى" if maxed else "السعر: %s" % fmt(cost)
		b.text = "%s   (المستوى %d)\n%s\n%s" % [t.name, l, t.desc, cost_txt]
		b.disabled = maxed or coins < cost
	var g := prestige_gain()
	prestige_btn.visible = g > 0
	if g > 0:
		prestige_btn.text = "الذوبان الكبير: احصل على %d بلورة (+%d%% حرارة دائمة)" % [g, g * 10]


func _toast(msg: String) -> void:
	toast_label.text = msg
	toast_label.modulate.a = 1.0
	var tw := create_tween()
	tw.tween_interval(3.0)
	tw.tween_property(toast_label, "modulate:a", 0.0, 0.6)


# ---------------------------------------------------------------- الصوت

func _make_tone(freq: float, dur: float, vol: float, decay: float) -> AudioStreamWAV:
	var rate := 22050
	var n := int(rate * dur)
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		var t := float(i) / rate
		var env := exp(-decay * t / dur)
		var s := sin(TAU * freq * t) * env * vol
		data.encode_s16(i * 2, int(clampf(s, -1.0, 1.0) * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.stereo = false
	w.data = data
	return w


func _setup_audio() -> void:
	var defs := {
		"tap": [620.0, 0.08, 0.35, 5.0],
		"coin": [880.0, 0.25, 0.40, 4.0],
		"buy": [520.0, 0.18, 0.40, 4.0],
		"deny": [180.0, 0.15, 0.35, 5.0],
		"crit": [1100.0, 0.15, 0.40, 5.0],
	}
	for k in defs:
		var d: Array = defs[k]
		var p := AudioStreamPlayer.new()
		p.stream = _make_tone(d[0], d[1], d[2], d[3])
		add_child(p)
		sfx[k] = p


func _play(key: String, pitch: float = 1.0) -> void:
	var p: AudioStreamPlayer = sfx.get(key)
	if p:
		p.pitch_scale = pitch
		p.play()
