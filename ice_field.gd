extends Control
## منطقة الجبل الجليدي: ترسم الجبل وهو يذوب، وتعرض القطرات والأرقام العائمة.

signal tapped(pos: Vector2)

var ratio := 1.0
var peaks: Array[Vector2] = []
var drops: Array = []
var floaters: Array = []
var flakes: Array = []
var shake := 0.0
var time := 0.0


func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	for i in 45:
		flakes.append({
			"p": Vector2(randf(), randf()),
			"s": randf_range(0.02, 0.07),
			"r": randf_range(1.5, 4.0),
		})


func set_mountain(seed_value: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var n := rng.randi_range(5, 8)
	var raw: Array[float] = []
	var biggest := 0.01
	for i in n:
		var x := float(i) / float(n - 1)
		var edge := 1.0 - absf(x - 0.5) * 1.5
		var hgt := clampf(edge * rng.randf_range(0.6, 1.0), 0.18, 1.0)
		if i == 0 or i == n - 1:
			hgt = 0.04
		raw.append(hgt)
		biggest = maxf(biggest, hgt)
	peaks.clear()
	for i in n:
		peaks.append(Vector2(float(i) / float(n - 1), raw[i] / biggest))
	queue_redraw()


func add_hit(pos: Vector2, text: String, crit: bool) -> void:
	shake = 10.0 if crit else 4.0
	var count := 10 if crit else 4
	for i in count:
		drops.append({
			"p": pos,
			"v": Vector2(randf_range(-160.0, 160.0), randf_range(-420.0, -120.0)),
			"life": randf_range(0.6, 1.1),
		})
	floaters.append({"p": pos + Vector2(0.0, -40.0), "text": text, "life": 0.9, "crit": crit})


func add_passive_drop() -> void:
	var pos := Vector2(randf_range(size.x * 0.25, size.x * 0.75), size.y * randf_range(0.55, 0.85))
	drops.append({
		"p": pos,
		"v": Vector2(randf_range(-30.0, 30.0), randf_range(-60.0, 0.0)),
		"life": randf_range(0.5, 0.9),
	})


func burst(text: String) -> void:
	shake = 14.0
	var c := Vector2(size.x * 0.5, size.y * 0.6)
	for i in 34:
		drops.append({
			"p": c + Vector2(randf_range(-200.0, 200.0), randf_range(-80.0, 80.0)),
			"v": Vector2(randf_range(-320.0, 320.0), randf_range(-700.0, -200.0)),
			"life": randf_range(0.8, 1.4),
		})
	floaters.append({"p": c, "text": text, "life": 1.4, "crit": true})


func _gui_input(event: InputEvent) -> void:
	# اللمس يتحول تلقائياً إلى أحداث ماوس، لذلك نكتفي بالماوس لتجنب العد المزدوج.
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		tapped.emit(event.position)


func _process(delta: float) -> void:
	time += delta
	shake = maxf(shake - delta * 40.0, 0.0)

	for f in flakes:
		var p: Vector2 = f.p
		p.y += float(f.s) * delta
		p.x += sin(time + float(f.r)) * 0.01 * delta
		if p.y > 1.0:
			p = Vector2(randf(), -0.02)
		f.p = p

	for i in range(drops.size() - 1, -1, -1):
		var d: Dictionary = drops[i]
		var v: Vector2 = d.v
		var p: Vector2 = d.p
		v.y += 900.0 * delta
		p += v * delta
		d.v = v
		d.p = p
		d.life = float(d.life) - delta
		if float(d.life) <= 0.0:
			drops.remove_at(i)

	for i in range(floaters.size() - 1, -1, -1):
		var fl: Dictionary = floaters[i]
		var fp: Vector2 = fl.p
		fp.y -= 110.0 * delta
		fl.p = fp
		fl.life = float(fl.life) - delta
		if float(fl.life) <= 0.0:
			floaters.remove_at(i)

	queue_redraw()


func _draw() -> void:
	var w := size.x
	var h := size.y

	# السماء
	var bands := 24
	var top_c := Color("0b1d3a")
	var bot_c := Color("2f78a8")
	var bh := h / bands
	for i in bands:
		draw_rect(Rect2(0.0, bh * i, w, bh + 1.0), top_c.lerp(bot_c, float(i) / (bands - 1)))

	# الثلج المتساقط
	for f in flakes:
		var fp: Vector2 = f.p
		draw_circle(Vector2(fp.x * w, fp.y * h), float(f.r), Color(1, 1, 1, 0.55))

	# الأرض
	var base_y := h * 0.9
	draw_rect(Rect2(0.0, base_y, w, h - base_y), Color("0f3354"))

	# بركة الماء: تكبر كلما ذاب الجبل
	var melt_amt := 1.0 - ratio
	var rx := w * lerpf(0.12, 0.46, melt_amt)
	var ry := h * 0.028 + sin(time * 2.0) * 2.0
	var cen := Vector2(w * 0.5, base_y + h * 0.03)
	var ell := PackedVector2Array()
	for i in 40:
		var a := TAU * float(i) / 40.0
		ell.append(cen + Vector2(cos(a) * rx, sin(a) * ry))
	draw_colored_polygon(ell, Color(0.35, 0.75, 1.0, 0.75))

	# الجبل
	draw_set_transform(Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * shake, 0.0, Vector2.ONE)
	if not peaks.is_empty():
		var full_w := w * 0.86
		var full_h := h * 0.78
		var sc := lerpf(0.14, 1.0, ratio)
		var mw := full_w * lerpf(0.4, 1.0, ratio)
		var left := (w - mw) * 0.5
		var pts := PackedVector2Array()
		pts.append(Vector2(left, base_y))
		for p in peaks:
			pts.append(Vector2(left + p.x * mw, base_y - p.y * full_h * sc))
		pts.append(Vector2(left + mw, base_y))

		var body := Color("a8e2ff").lerp(Color("7cc4ea"), melt_amt)
		draw_colored_polygon(pts, body)

		# وجوه مضيئة ومظلمة لإعطاء إحساس بالحجم
		for i in range(1, pts.size() - 1):
			var pk := pts[i]
			if base_y - pk.y < 6.0:
				continue
			var lx := maxf(pk.x - mw * 0.10, left)
			var rx2 := minf(pk.x + mw * 0.12, left + mw)
			draw_colored_polygon(
				PackedVector2Array([pk, Vector2(lx, base_y), Vector2(pk.x, base_y)]),
				Color(1, 1, 1, 0.35))
			draw_colored_polygon(
				PackedVector2Array([pk, Vector2(pk.x, base_y), Vector2(rx2, base_y)]),
				Color(0.1, 0.3, 0.55, 0.28))

		draw_polyline(pts, Color(1, 1, 1, 0.85), 3.0, true)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# القطرات
	for d in drops:
		var dp: Vector2 = d.p
		draw_circle(dp, 7.0, Color(0.65, 0.88, 1.0, clampf(float(d.life), 0.0, 1.0)))

	# الأرقام العائمة
	var font := get_theme_default_font()
	for fl in floaters:
		var pos: Vector2 = fl.p
		var crit: bool = fl.crit
		var alpha := clampf(float(fl.life) * 1.5, 0.0, 1.0)
		var col := Color(1.0, 0.85, 0.3, alpha) if crit else Color(1, 1, 1, alpha)
		var fs := 64 if crit else 44
		draw_string(font, pos - Vector2(130.0, 0.0), str(fl.text), HORIZONTAL_ALIGNMENT_CENTER, 260.0, fs, col)
