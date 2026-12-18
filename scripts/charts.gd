class_name Charts
extends Control
## 自定义曲线图（Control._draw）：24 小时运行曲线 + 教室温度曲线。
## 窄屏修复：宽度 < 560 时横轴只标 0/6/12/18/24 时，避免时间字拥挤；
## 图例改放图内左上角横排，不与刻度重叠。
##
## UI/UX Pro Max §10（图表不只靠颜色区分）：
##  - 每条系列有线型：负荷/光伏/购电实线、储能虚线、SOC 面积+实线；
##    温度图：拉闸虚线、恒温点线、当前策略实线+关键点圆点。
##  - 图例 = 色块 + 深色文字 + 当前值（不再用彩色文字当唯一标识）；
##    轴字 #64748b 在白底上约 4.8:1（旧 #7d97ad 只有约 3.3:1，不达标）。
##  - 图例两行（带当前值放不下一行时），pad_t 相应加到 36。

var mode := "day" # "day" | "temp"
var plan: Dictionary = {}
var cls_results: Dictionary = {}
var cls_strategy := "opt"
var hour := 12.0
var reserve_pct := 0.5561
# 仿真是否开始过（2026-12-09 教室修复线）：一点“开始仿真”就全天数据全
# 显示是用户投诉的点。started 一旦被置真就闩住（暂停/拖时间轴也不回空），
# 只有从未开始时图表是空的；开始后只画到当前模拟时刻。
var started := false
# 数据级缩放（2026-12-18 用户要求每个图表都支持）：横轴时间范围
# 滚轮以光标处为中心缩放、拖动平移、双击重置。day/temp 各记一份
# 范围，切场景/切图种不互相污染；只画到播放头规则不变。
var _day_view := Vector2(0.0, 24.0)
var _temp_view := Vector2(6.0, 19.0)
var _dragging := false

const AXIS_COL := Color("#64748b") # 轴字/刻度：白底约 4.8:1
const TEXT_COL := Color("#1e293b") # 图例/标注文字
const LABEL_SIZE := 13 # 图例/轴字 13px（改版放大一档；原 12px 在 360px 宽图上偏小）

func _ready() -> void:
	mouse_filter = MOUSE_FILTER_STOP # 图表吃掉滚轮/拖动，不传给相机与滚动容器
	clip_contents = true # 缩放后曲线超出绘图区直接裁掉，不溢出面板
	mouse_default_cursor_shape = CURSOR_DRAG

func _full_range() -> Vector2:
	return Vector2(6.0, 19.0) if mode == "temp" else Vector2(0.0, 24.0)

func view_range() -> Vector2:
	return _temp_view if mode == "temp" else _day_view

func _set_view(v: Vector2) -> void:
	var full := _full_range()
	var span := clampf(v.y - v.x, 1.0, full.y - full.x)
	var lo := clampf(v.x, full.x, full.y - span)
	var nv := Vector2(lo, lo + span)
	if mode == "temp":
		_temp_view = nv
	else:
		_day_view = nv
	queue_redraw()

## 以 center_hour 为中心缩放：factor<1 放大（范围变窄），>1 缩小。
func zoom_at(center_hour: float, factor: float) -> void:
	var v := view_range()
	var span := (v.y - v.x) * factor
	var ratio := clampf((center_hour - v.x) / maxf(v.y - v.x, 0.001), 0.0, 1.0)
	_set_view(Vector2(center_hour - span * ratio, center_hour + span * (1.0 - ratio)))

func pan_by_hours(dh: float) -> void:
	var v := view_range()
	_set_view(Vector2(v.x + dh, v.y + dh))

func reset_view() -> void:
	_set_view(_full_range())

func _hour_at_x(px: float) -> float:
	var pad_l := 34.0 if mode == "temp" else 40.0
	var iw := maxf(size.x - pad_l - 8.0, 1.0)
	var v := view_range()
	return v.x + clampf((px - pad_l) / iw, 0.0, 1.0) * (v.y - v.x)

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			zoom_at(_hour_at_x(mb.position.x), 0.8)
			accept_event() # 鼠标在图表上时滚轮归图表，不缩放场景相机
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			zoom_at(_hour_at_x(mb.position.x), 1.25)
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.double_click:
				reset_view()
				_dragging = false
			else:
				_dragging = mb.pressed
			accept_event()
	elif event is InputEventMouseMotion and _dragging:
		var mm := event as InputEventMouseMotion
		var pad_l := 34.0 if mode == "temp" else 40.0
		var iw := maxf(size.x - pad_l - 8.0, 1.0)
		var v := view_range()
		pan_by_hours(-mm.relative.x / iw * (v.y - v.x))
		accept_event()

## 横轴刻度随缩放范围走：步长取 0.25/0.5/1/2/3/6h 中能让刻度数 ≤9 的最小档。
func _view_ticks() -> Array:
	var v := view_range()
	var span := v.y - v.x
	var step := 6.0
	for s in [0.25, 0.5, 1.0, 2.0, 3.0, 6.0]:
		if span / s <= 8.0:
			step = s
			break
	var ticks: Array = []
	var t := ceilf(v.x / step) * step
	while t <= v.y + 0.001:
		ticks.append(t)
		t += step
	return ticks

func _tick_label(t: float) -> String:
	var hh := int(floor(t))
	var mm := int(round((t - float(hh)) * 60.0))
	if mm == 60:
		hh += 1
		mm = 0
	return "%02d:%02d" % [hh, mm]

func _draw_hint(font: Font, w: float, pad_t: float) -> void:
	var hint := "滚轮缩放·双击重置"
	var tw := font.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
	draw_string(font, Vector2(w - 8.0 - tw, pad_t - 6.0), hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, AXIS_COL)

func set_day(p: Dictionary, h: float, res_pct: float, running: bool = false) -> void:
	mode = "day"
	plan = p
	hour = h
	reserve_pct = res_pct
	started = started or running
	queue_redraw()

func set_temp(results: Dictionary, strategy: String, h: float, running: bool = false) -> void:
	mode = "temp"
	cls_results = results
	cls_strategy = strategy
	hour = h
	started = started or running
	queue_redraw()

func _draw() -> void:
	if mode == "temp":
		_draw_temp()
	else:
		_draw_day()

func _x_ticks(w: float) -> Array:
	# 窄屏只标 6 小时间隔
	if w < 560.0:
		return [0, 6, 12, 18, 24]
	return [0, 3, 6, 9, 12, 15, 18, 21, 24]

## 图例项：色块（10×10）+ 深色文字（含当前值）。返回画完后的 x。
func _legend_item(font: Font, x: float, y: float, text: String, col: Color) -> float:
	draw_rect(Rect2(x, y - 9, 10, 10), col)
	draw_string(font, Vector2(x + 14, y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_SIZE, TEXT_COL)
	# B4：实测字宽——中文全宽字约 13px/字，旧的 length()*7.5 是拉丁文估算；
	# 「拉闸（虚线）」6 字估 45px、实约 78px，下一项色块早 33px 落下压住「线）」。
	var tw := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_SIZE).x
	return x + 14.0 + tw + 14.0

func _draw_dashed_series(arr: Array, x_of: Callable, y_of: Callable, col: Color, width: float, dash_len: float = 6.0, gap_len: float = 4.0) -> void:
	# 沿折线走虚线：dash 实、gap 空，按线段长度切分
	var prev := Vector2.ZERO
	var have_prev := false
	var remain_dash := dash_len
	var drawing := true
	for i in range(arr.size()):
		var p := Vector2(x_of.call(i), y_of.call(float(arr[i])))
		if have_prev:
			var seg: Vector2 = p - prev
			var seg_len := seg.length()
			var dir: Vector2 = seg / maxf(seg_len, 0.001)
			var pos := prev
			var left := seg_len
			while left > 0.001:
				var step := minf(remain_dash, left)
				var nxt: Vector2 = pos + dir * step
				if drawing:
					draw_line(pos, nxt, col, width, true)
				pos = nxt
				left -= step
				remain_dash -= step
				if remain_dash <= 0.001:
					drawing = not drawing
					remain_dash = dash_len if drawing else gap_len
		prev = p
		have_prev = true

func _draw_day() -> void:
	var W := size.x
	var H := size.y
	if W < 40.0 or H < 40.0 or plan.is_empty():
		return
	draw_rect(Rect2(0, 0, W, H), Color.WHITE)
	var pad_l := 40.0
	var pad_r := 8.0
	var pad_t := 36.0
	var pad_b := 20.0
	var iw := W - pad_l - pad_r
	var ih := H - pad_t - pad_b
	var max_p := 300.0
	for k in ["load", "pv", "grid", "batt"]:
		var arr: Array = plan[k]
		for v in arr:
			max_p = maxf(max_p, float(v))
	max_p *= 1.08
	var view := view_range()
	var x_of := func(i: int) -> float: return pad_l + iw * (float(i) * 0.25 - view.x) / (view.y - view.x)
	var x_hour := func(h: float) -> float: return pad_l + iw * (h - view.x) / (view.y - view.x)
	var y_of := func(v: float) -> float: return pad_t + ih * (1.0 - v / max_p)
	var y_soc := func(s: float) -> float: return pad_t + ih * (1.0 - s)
	# 峰谷底色带（按 15 分钟点，钳制在绘图区内）
	for i in range(96):
		var h := i * 0.25
		var col := Color(0, 0, 0, 0)
		if h >= 21.0 or h < 8.0:
			col = Color(0.02, 0.59, 0.42, 0.07)   # 谷段
		else:
			col = Color(0.86, 0.15, 0.15, 0.05)   # 峰段（13 小时，alpha 压低避免整片红）
		var bx0: float = clampf(x_of.call(i), pad_l, pad_l + iw)
		var bx1: float = clampf(x_of.call(i + 1), pad_l, pad_l + iw)
		if bx1 > bx0:
			draw_rect(Rect2(bx0, pad_t, bx1 - bx0 + 1.0, ih), col)
	# 网格 + 纵轴
	var font := ThemeDB.fallback_font
	for gi in range(5):
		var v: float = max_p * float(gi) / 4.0
		var y: float = y_of.call(v)
		draw_line(Vector2(pad_l, y), Vector2(pad_l + iw, y), Color("#dde9f2"), 1.0)
		draw_string(font, Vector2(4, y + 4), str(int(v)), HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_SIZE, AXIS_COL)
	# 横轴刻度随缩放范围更新；末刻度钳制进图内。
	for hx in _view_ticks():
		var x: float = x_hour.call(float(hx))
		draw_line(Vector2(x, pad_t), Vector2(x, pad_t + ih), Color("#eef4f9"), 1.0)
		var tx: float = clampf(x - 13.0, 2.0, W - 34.0)
		draw_string(font, Vector2(tx, H - 5), _tick_label(float(hx)), HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_SIZE, AXIS_COL)
	_draw_hint(font, W, pad_t)
	# 保留线
	var res_y: float = y_soc.call(reserve_pct)
	draw_dashed_line(Vector2(pad_l, res_y), Vector2(pad_l + iw, res_y), Color(0.86, 0.15, 0.15, 0.7), 1.5, 5.0)
	draw_string(font, Vector2(pad_l + 4, res_y - 4), "保留线 %.2f%%" % (reserve_pct * 100.0), HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_SIZE, Color("#dc2626"))
	# 图例（两行，色块 + 深色文字 + 当前值；不只靠颜色）
	# 仿真未开始：只画图例名（无数值）+ 提示，不画任何数据线/面积/播放头。
	if not started:
		var lx0 := pad_l + 4.0
		lx0 = _legend_item(font, lx0, pad_t - 20, "负荷", Color("#db2777"))
		lx0 = _legend_item(font, lx0, pad_t - 20, "光伏", Color("#ca8a04"))
		lx0 = _legend_item(font, lx0, pad_t - 20, "购电", Color("#0284c7"))
		lx0 = pad_l + 4.0
		lx0 = _legend_item(font, lx0, pad_t - 6, "储能（虚线）", Color("#ea580c"))
		lx0 = _legend_item(font, lx0, pad_t - 6, "SOC", Color("#059669"))
		var hint := "点击「开始仿真」后随模拟时刻画出"
		var hw := font.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_SIZE + 2).x
		# 提示放图内偏下处（0.85）：居中会撞上保留线标签（保留线在 0.444 高度，
		# 与居中 0.5 只差约 10px，实测两行字叠在一起）。
		draw_string(font, Vector2(pad_l + (iw - hw) * 0.5, pad_t + ih * 0.85), hint, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_SIZE + 2, Color("#64748b"))
		return
	var idx := clampi(int(round(clampf(hour, 0.0, 24.0) * 4.0)), 0, 95)
	var lx := pad_l + 4.0
	lx = _legend_item(font, lx, pad_t - 20, "负荷 %d" % int(round(float((plan["load"] as Array)[idx]))), Color("#db2777"))
	lx = _legend_item(font, lx, pad_t - 20, "光伏 %d" % int(round(float((plan["pv"] as Array)[idx]))), Color("#ca8a04"))
	lx = _legend_item(font, lx, pad_t - 20, "购电 %d" % int(round(float((plan["grid"] as Array)[idx]))), Color("#0284c7"))
	lx = pad_l + 4.0
	lx = _legend_item(font, lx, pad_t - 6, "储能 %d（虚线）" % int(round(float((plan["batt"] as Array)[idx]))), Color("#ea580c"))
	lx = _legend_item(font, lx, pad_t - 6, "SOC %d%%" % int(round(float((plan["soc"] as Array)[idx]) * 100.0)), Color("#059669"))
	# 只画到当前模拟时刻（15 分钟点，h <= hour）
	var n := clampi(int(hour * 4.0) + 1, 0, 96)
	# SOC 面积（只到当前时刻）
	var soc_pts := PackedVector2Array()
	var soc_arr: Array = plan["soc"]
	for i in range(n):
		soc_pts.append(Vector2(x_of.call(i), y_soc.call(float(soc_arr[i]))))
	if n > 0:
		soc_pts.append(Vector2(x_of.call(n - 1), pad_t + ih))
		soc_pts.append(Vector2(x_of.call(0), pad_t + ih))
		draw_colored_polygon(soc_pts, Color(0.02, 0.59, 0.42, 0.10))
	_draw_series((plan["load"] as Array).slice(0, n), x_of, y_of, Color("#db2777"), 1.8)
	_draw_series((plan["pv"] as Array).slice(0, n), x_of, y_of, Color("#ca8a04"), 1.8)
	_draw_series((plan["grid"] as Array).slice(0, n), x_of, y_of, Color("#0284c7"), 1.8)
	_draw_dashed_series((plan["batt"] as Array).slice(0, n), x_of, y_of, Color("#ea580c"), 1.8)
	_draw_series((plan["soc"] as Array).slice(0, n), x_of, y_soc, Color("#059669"), 1.6)
	# 播放头（缩放后不在可见范围内就不画）
	if hour >= view.x and hour <= view.y:
		var xi: float = x_hour.call(clampf(hour, 0.0, 24.0))
		draw_line(Vector2(xi, pad_t), Vector2(xi, pad_t + ih), Color(0.01, 0.52, 0.78, 0.55), 1.2)

func _draw_series(arr: Array, x_of: Callable, y_of: Callable, col: Color, width: float) -> void:
	var pts := PackedVector2Array()
	for i in range(arr.size()):
		pts.append(Vector2(x_of.call(i), y_of.call(float(arr[i]))))
	if pts.size() > 1:
		draw_polyline(pts, col, width, true)

func _temp_at(temps: Array, h: float) -> float:
	var i := clampi(int(round((h - 6.0) * 12.0)), 0, temps.size() - 1)
	return float(temps[i])

func _draw_temp() -> void:
	var W := size.x
	var H := size.y
	if W < 40.0 or H < 40.0 or cls_results.is_empty():
		return
	draw_rect(Rect2(0, 0, W, H), Color.WHITE)
	var pad_l := 34.0
	var pad_r := 8.0
	var pad_t := 36.0
	var pad_b := 20.0
	var iw := W - pad_l - pad_r
	var ih := H - pad_t - pad_b
	var t_min := 20.0
	var t_max := 37.0
	var view := view_range()
	var x_of := func(h: float) -> float: return pad_l + iw * (h - view.x) / (view.y - view.x)
	var y_of := func(t: float) -> float: return pad_t + ih * (1.0 - (t - t_min) / (t_max - t_min))
	# 舒适带 24–28
	draw_rect(Rect2(pad_l, y_of.call(28.0), iw, y_of.call(24.0) - y_of.call(28.0)), Color(0.02, 0.59, 0.42, 0.10))
	var font := ThemeDB.fallback_font
	for tv in range(22, 37, 4):
		draw_line(Vector2(pad_l, y_of.call(float(tv))), Vector2(pad_l + iw, y_of.call(float(tv))), Color("#dde9f2"), 1.0)
		draw_string(font, Vector2(4, y_of.call(float(tv)) + 4), str(tv) + "°", HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_SIZE, AXIS_COL)
	for hx in _view_ticks():
		var tx: float = x_of.call(float(hx))
		draw_line(Vector2(tx, pad_t), Vector2(tx, pad_t + ih), Color("#eef4f9"), 1.0)
		draw_string(font, Vector2(clampf(tx - 13.0, 2.0, W - 34.0), H - 5), _tick_label(float(hx)), HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_SIZE, AXIS_COL)
	_draw_hint(font, W, pad_t)
	draw_string(font, Vector2(pad_l + 4, y_of.call(28.0) - 5), "24–28℃ 舒适带", HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_SIZE, Color("#047857"))
	# 图例（色块 + 深色文字 + 当前时刻温度；线型各不相同）
	# 仿真未开始：只画图例名（无数值）+ 提示，不画任何数据线/圆点/播放头。
	if not started:
		var lx0 := pad_l + 4.0
		lx0 = _legend_item(font, lx0, pad_t - 20, "拉闸（虚线）", Color("#dc2626"))
		lx0 = _legend_item(font, lx0, pad_t - 20, "恒温26℃（点线）", Color("#d97706"))
		lx0 = pad_l + 4.0
		lx0 = _legend_item(font, lx0, pad_t - 6, "预冷+间歇（实线）", Color("#059669"))
		var hint := "点击「开始仿真」后随模拟时刻画出"
		var hw := font.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_SIZE + 2).x
		# 提示放图内偏下处（0.85）：居中会撞上“24–28℃ 舒适带”标签（28℃ 线在
		# 0.529 高度，与居中 0.5 只差约 5px，实测两行字叠在一起）。
		draw_string(font, Vector2(pad_l + (iw - hw) * 0.5, pad_t + ih * 0.85), hint, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_SIZE + 2, Color("#64748b"))
		return
	var gate_t := _temp_at(cls_results["gate"]["temps"], hour)
	var const_t := _temp_at(cls_results["const"]["temps"], hour)
	var cur_t := _temp_at(cls_results[cls_strategy]["temps"], hour)
	var lx := pad_l + 4.0
	lx = _legend_item(font, lx, pad_t - 20, "拉闸 %.1f℃（虚线）" % gate_t, Color("#dc2626"))
	lx = _legend_item(font, lx, pad_t - 20, "恒温26℃ %.1f℃（点线）" % const_t, Color("#d97706"))
	lx = pad_l + 4.0
	lx = _legend_item(font, lx, pad_t - 6, "预冷+间歇 %.1f℃（实线）" % cur_t, Color("#059669"))
	# 只画到当前模拟时刻（5 分钟点，h <= hour）
	var n := clampi(int((hour - 6.0) * 12.0) + 1, 0, (cls_results[cls_strategy]["temps"] as Array).size())
	var draw_temps := func(temps: Array, col: Color, width: float) -> void:
		var pts := PackedVector2Array()
		for i in range(temps.size()):
			var h := 6.0 + float(i) / 12.0
			pts.append(Vector2(x_of.call(h), y_of.call(clampf(float(temps[i]), t_min, t_max))))
		if pts.size() > 1:
			draw_polyline(pts, col, width, true)
	# 拉闸虚线（淡）、恒温点线（淡）、当前策略实线（粗）+ 关键点圆点
	_draw_dashed_series((cls_results["gate"]["temps"] as Array).slice(0, n), func(i: int) -> float: return x_of.call(6.0 + float(i) / 12.0), func(v: float) -> float: return y_of.call(clampf(v, t_min, t_max)), Color(0.86, 0.15, 0.15, 0.45), 1.8, 6.0, 4.0)
	_draw_dashed_series((cls_results["const"]["temps"] as Array).slice(0, n), func(i: int) -> float: return x_of.call(6.0 + float(i) / 12.0), func(v: float) -> float: return y_of.call(clampf(v, t_min, t_max)), Color(0.85, 0.47, 0.02, 0.55), 1.8, 2.0, 3.0)
	draw_temps.call((cls_results[cls_strategy]["temps"] as Array).slice(0, n), Color("#059669"), 2.4)
	for mh in [8.0, 12.0, 14.0, 17.5]:
		if mh > hour:
			continue
		var mt := _temp_at(cls_results[cls_strategy]["temps"], mh)
		draw_circle(Vector2(x_of.call(mh), y_of.call(clampf(mt, t_min, t_max))), 3.0, Color("#059669"))
	if hour >= view.x and hour <= view.y:
		var px: float = x_of.call(clampf(hour, 6.0, 19.0))
		draw_line(Vector2(px, pad_t), Vector2(px, pad_t + ih), Color(0.01, 0.52, 0.78, 0.6), 1.6)
