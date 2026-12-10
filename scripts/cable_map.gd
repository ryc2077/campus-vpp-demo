extends Control
## 地下电缆走向小图（俯视示意图，地下模式可见，与 3D 实时同步）：
## 5 条线按真实走线画在右下角面板里，井画成圆点，主线中段标实时功率。
## （preload 引入，不用 class_name：见 underground_cables.gd 注释。）

var _cables: Array = [] # {line, color, pts: Array[Vector2], main}
var _wells: Array = [] # {pos: Vector2, color}
var _info_fn: Callable
var _st: Dictionary = {}
var _bg: StyleBoxFlat

## 世界坐标 → 图内坐标：x∈[-170,170]、z∈[-150,90] 映射到 280×150 的图区（左上 12,30）。
func _to_map(p: Vector2) -> Vector2:
	return Vector2(152.0 + p.x * 0.625, 105.0 + (p.y + 30.0) * 0.625)

func setup(cables: Array, wells: Array, info_fn: Callable) -> void:
	name = "CableMap"
	_cables = cables
	_wells = wells
	_info_fn = info_fn
	anchor_left = 1.0
	anchor_right = 1.0
	anchor_top = 1.0
	anchor_bottom = 1.0
	offset_left = -316.0
	offset_top = -300.0
	offset_right = -12.0
	offset_bottom = -92.0
	mouse_filter = MOUSE_FILTER_IGNORE
	_bg = StyleBoxFlat.new()
	_bg.bg_color = Color(0.06, 0.09, 0.16, 0.92)
	_bg.corner_radius_top_left = 12
	_bg.corner_radius_top_right = 12
	_bg.corner_radius_bottom_left = 12
	_bg.corner_radius_bottom_right = 12

func refresh(st: Dictionary) -> void:
	_st = st
	queue_redraw()

func _draw() -> void:
	if _bg == null:
		return
	draw_style_box(_bg, Rect2(Vector2.ZERO, size))
	var font := ThemeDB.fallback_font
	if font == null:
		return
	draw_string(font, Vector2(12, 22), "地下电缆走向", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color("#f8fafc"))
	# 电缆：每条物理路径一条折线（支线也画，与 3D 一致）。
	for c in _cables:
		var pts: PackedVector2Array = PackedVector2Array()
		for p in (c["pts"] as Array):
			pts.append(_to_map(p))
		if pts.size() >= 2:
			draw_polyline(pts, c["color"], 3.0, true)
	# 井：彩色圆点 + 白环。
	for w in _wells:
		var mp := _to_map(w["pos"])
		draw_circle(mp, 4.0, w["color"])
		draw_arc(mp, 5.5, 0, TAU, 16, Color.WHITE, 1.5, true)
	# 主线中段：色点 + 数字序号 + 实时功率（与 3D 同一 get_line_info 口径）。
	# 序号用阿拉伯数字：①–⑤ 在 NotoSansSC 里无字形，会画成 tofu 方框。
	# 各线中段位置不同，用每线偏移错开（②④⑤ 都汇到配电房一带，不错开会叠字）。
	var _label_off: Array[Vector2] = [Vector2(0, 0), Vector2(-8, -20), Vector2(0, 0), Vector2(-48, -4), Vector2(14, 12)]
	for c in _cables:
		if not bool(c["main"]):
			continue
		var pts: Array = c["pts"]
		var mid: Vector2 = pts[pts.size() * 2 / 5]
		var mp: Vector2 = _to_map(mid) + _label_off[int(c["line"])]
		var info: Dictionary = _info_fn.call(int(c["line"]), _st) if _info_fn.is_valid() else {}
		var kw := String(info.get("kw_short", ""))
		# P3（2026-12-10）：序号与功率之间只隔一个空格，12px 下「1 269 kW」
		# 会被读成 1.269 kW；加「号」分隔，写成「1号 269 kW」。
		var label: String = str(int(c["line"]) + 1) + "号 " + kw
		draw_circle(mp + Vector2(-8, -4), 5.0, c["color"])
		draw_string(font, mp + Vector2(0, 0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color.WHITE)
	# 端点短名：只标分散的三处（光伏/电网/充电桩）。储能与配电房两端点在图上
	# 只差 6px，标了也叠字；②④⑤ 的数字标签已落在汇合处，不再重复标。
	var ends := [
		[Vector2(-14, -85.5), "光伏", Vector2(6, -6)],
		[Vector2(-160, -140), "电网", Vector2(6, 16)],
		[Vector2(46, 76), "充电桩", Vector2(-44, 4)],
	]
	for e in ends:
		var mp: Vector2 = _to_map(e[0]) + e[2]
		draw_string(font, mp, String(e[1]), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#cbd5e1"))
