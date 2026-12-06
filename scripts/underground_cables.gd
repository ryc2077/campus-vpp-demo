extends Node3D
## 地下电缆系统（旧 HTML/Three.js 版搬运，按 v6h 新模型重布线）：
## 5 条逻辑线路（光伏/储能/电网/配电出线/充电桩），每条由主线 + 支线组成；
## 电缆 y=-4 走敞口混凝土管沟；接头井（地下）+ 检修井盖/标识桩（地面）；
## 地下变电室（变压器下方，配电房东侧）；流光点按 SimEngine 实时功率运动，
## 零功率停；孤岛时线路 ③④ 中断。
## 拾取：电缆/井/变电室在碰撞层 2，井盖/标识桩在层 4（地面模式只点井盖）。
## （preload 引入，不用 class_name：新文件进不了本地陈旧的 .godot 类缓存，
## headless 会报未声明；见 ui_controller.gd 的 UITokens 注释。）

const DUCT_Y := -4.0
const CABLE_R := 1.3
const DOT_R := 1.5
const PICK_CABLE_LAYER := 2
const PICK_MANHOLE_LAYER := 4

var island := false

## 逻辑线路：走线按 v6h 布局重布（Godot x 向东、z 向南，y=0 为地面），
## 全程走管沟、不斜穿建筑与操场。标题/说明/功率逻辑照搬旧版，只改坐标；
## ② 号备注里的禁用词“平急两用”已改写为“应急备用与日常调度”。
const LINES := [
	{
		"key": "pv", "color": Color("#d97706"),
		"title": "地下电缆 ①：屋顶光伏 → 配电房 / 储能（橙色）",
		"desc": "各楼屋顶光伏经逆变器下线后，从楼体竖井进入地下管沟，沿北侧管沟汇入配电房母线：优先供当下负荷，富余部分给储能柜充电。全程走管沟、不斜穿建筑与操场。",
		"note": "中午出力最大；夜间为 0，流光点随之停止。",
		"paths": [
			[Vector3(-14, 0, -85.5), Vector3(-14, 0, -60), Vector3(31.5, 0, -60), Vector3(31.5, 0, 44), Vector3(120, 0, 44), Vector3(120, 0, 39)],
			[Vector3(-14, 0, -44), Vector3(-14, 0, -60)],
			[Vector3(80, 0, -23.5), Vector3(80, 0, -60), Vector3(31.5, 0, -60)],
		],
	},
	{
		"key": "batt", "color": Color("#059669"),
		"title": "地下电缆 ②：储能柜 ⇄ 配电房（绿色）",
		"desc": "储能柜紧邻配电房布置，储能双向变流器（PCS）经一小段地下管沟接入配电房母线：谷段 / 光伏富余时充电，峰段反向放电支援全校。放电深度被应急保留线锁死。",
		"note": "本研究的核心线路：应急备用与日常调度都走这条最短的地下电缆。",
		"paths": [
			[Vector3(110, 0, 41), Vector3(118, 0, 41)],
		],
	},
	{
		"key": "grid", "color": Color("#0284c7"),
		"title": "地下电缆 ③：外部电网 → 变压器（深蓝）",
		"desc": "10 kV 市电在校外铁塔处下地，经进线井沿北路与东路地下管沟敷设，进入变压器下方的地下变电室。这是校园与外界电网唯一的能量通道，断电情景下此线中断。",
		"note": "功率即全校购电功率，受变压器总容量实测 3000 kVA 约束。",
		"paths": [
			[Vector3(-160, 0, -140), Vector3(160, 0, -140), Vector3(160, 0, 38), Vector3(140, 0, 38)],
		],
	},
	{
		"key": "dist", "color": Color("#38bdf8"),
		"title": "地下电缆 ④：配电房 → 各教学楼（浅蓝）",
		"desc": "配电房低压出线沿南侧管沟向西、再沿中部管沟向北敷设，经竖井进入各教学楼配电间。接近变压器总容量（实测 3000 kVA）时调度中心优先放储能削峰，避免过载跳闸。",
		"note": "与线路 ③ 串联，功率相同；点击深蓝线路可对照高压侧。",
		"paths": [
			[Vector3(118, 0, 39), Vector3(35, 0, 39), Vector3(35, 0, -14), Vector3(-14, 0, -14)],
			[Vector3(-14, 0, -14), Vector3(-14, 0, -27)],
			[Vector3(-14, 0, -14), Vector3(-14, 0, -1)],
		],
	},
	{
		"key": "ev", "color": Color("#ea580c"),
		"title": "地下电缆 ⑤：配电房 → 停车场充电桩 / V2G（橙红）",
		"desc": "沿南侧管沟向西、再沿西侧管沟向南进入停车场，连接车位旁的充电桩：平时为车辆充电（可错峰到中午低碳时段），峰段参与 V2G 的车辆经此线反向放电支援校园。",
		"note": "方向随模式翻转：充电时流向车辆，放电时流向校园。",
		"paths": [
			[Vector3(118, 0, 47), Vector3(46, 0, 47), Vector3(46, 0, 76)],
		],
	},
]

## 接头井：转弯/交汇点各一口，label 只给少数几口（旧版同口径）。
const WELLS := [
	{"pos": Vector2(-14, -60), "line": 0, "label": "光伏汇线井"},
	{"pos": Vector2(31.5, -60), "line": 0, "label": ""},
	{"pos": Vector2(80, -60), "line": 0, "label": ""},
	{"pos": Vector2(114, 41), "line": 1, "label": "储能接线井"},
	{"pos": Vector2(-122, -140), "line": 2, "label": "进线井"},
	{"pos": Vector2(160, -140), "line": 2, "label": ""},
	{"pos": Vector2(160, 38), "line": 2, "label": ""},
	{"pos": Vector2(35, 39), "line": 3, "label": ""},
	{"pos": Vector2(35, -14), "line": 3, "label": ""},
	{"pos": Vector2(-14, -14), "line": 3, "label": ""},
	{"pos": Vector2(46, 47), "line": 4, "label": "充电线井"},
	{"pos": Vector2(46, 60), "line": 4, "label": ""},
]

## 地下变电室：配电房东侧、变压器正下方（20×16）。
const BASEMENT_POS := Vector3(143, 0, 38)
const BASEMENT_SIZE := Vector2(20, 16)

## 走向小图用的短名（与面板标题里的 ①–⑤ 对应）。
const LINE_SHORT := ["光伏", "储能", "电网", "配电房", "充电桩"]

var under_group: Node3D
var manhole_group: Node3D
var _paths: Array = [] # {line, samples, dots, u, pow}
var _soil_deep_mat: StandardMaterial3D
var _soil_mat: StandardMaterial3D
var _trench_mat: StandardMaterial3D
var _conc_mat: StandardMaterial3D
var _well_dark_mat: StandardMaterial3D
var _u_conc_mat: StandardMaterial3D
var _u_dark_mat: StandardMaterial3D
var _dot_mat: StandardMaterial3D
var _tank_mat: StandardMaterial3D
var _cab_mat: StandardMaterial3D
var _green_dot_mat: StandardMaterial3D

func build() -> void:
	name = "UndergroundCables"
	under_group = Node3D.new()
	under_group.name = "Underground"
	under_group.visible = false
	add_child(under_group)
	manhole_group = Node3D.new()
	manhole_group.name = "Manholes"
	manhole_group.visible = true
	add_child(manhole_group)
	_mats()
	_build_soil()
	for li in range(LINES.size()):
		var line: Dictionary = LINES[li]
		var tube_mat := _tube_mat(Color(line["color"]))
		for pi in range((line["paths"] as Array).size()):
			var pts: Array = (line["paths"] as Array)[pi]
			_build_trench(pts)
			var samples := _curve_samples(pts)
			var mesh := _build_tube(samples, CABLE_R, tube_mat)
			under_group.add_child(mesh)
			var dots: Array = []
			for di in range(3):
				var d := _sphere(under_group, Vector3.ZERO, DOT_R, _dot_mat, 12)
				d.visible = false
				dots.append(d)
			_paths.append({"line": li, "samples": samples, "dots": dots, "u": 0.0, "pow": 0.0, "main": pi == 0})
			_build_cable_pick(pts, li)
	for w in WELLS:
		_build_well(w)
	_build_basement()
	_build_lights()

func _mats() -> void:
	_soil_deep_mat = _std(Color("#14100c"), 1.0)
	_soil_mat = _std(Color("#33291f"), 1.0)
	_trench_mat = _std(Color("#c3ced6"), 0.85)
	_trench_mat.emission_enabled = true
	_trench_mat.emission = Color("#2a343c")
	_trench_mat.emission_energy_multiplier = 0.35
	_conc_mat = _std(Color("#9aa7b1"), 0.95)
	_well_dark_mat = _std(Color("#4a565f"), 0.9)
	_u_conc_mat = _std(Color("#aeb9c2"), 0.9)
	_u_conc_mat.emission_enabled = true
	_u_conc_mat.emission = Color("#232a30")
	_u_conc_mat.emission_energy_multiplier = 0.4
	_u_dark_mat = _std(Color("#3d4852"), 0.85)
	_u_dark_mat.emission_enabled = true
	_u_dark_mat.emission = Color("#141a20")
	_u_dark_mat.emission_energy_multiplier = 0.5
	_dot_mat = StandardMaterial3D.new()
	_dot_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_dot_mat.albedo_color = Color.WHITE
	_dot_mat.no_depth_test = true
	_dot_mat.render_priority = 21
	_tank_mat = _std(Color("#7d8fa0"), 0.45, 0.55)
	_tank_mat.emission_enabled = true
	_tank_mat.emission = Color("#1c2833")
	_tank_mat.emission_energy_multiplier = 0.5
	_cab_mat = _std(Color("#5b7186"), 0.45, 0.4)
	_cab_mat.emission_enabled = true
	_cab_mat.emission = Color("#16222c")
	_cab_mat.emission_energy_multiplier = 0.5
	_green_dot_mat = StandardMaterial3D.new()
	_green_dot_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_green_dot_mat.albedo_color = Color("#38f27a")

func _std(color: Color, rough: float = 0.85, metal: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metal
	return m

func _tube_mat(color: Color) -> StandardMaterial3D:
	# 粗管 + 强自发光 + 关闭深度测试 + 高渲染顺序：地下模式下任何残余地表都盖不住电缆（旧版同口径）。
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = color
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = 0.9
	m.no_depth_test = true
	m.render_priority = 20
	return m

## 土层底板：只在电缆网下方铺一层深色土层，四周与上方完全敞开（旧版同口径）。
func _build_soil() -> void:
	_box(under_group, Vector3(6, -10.6, 9), Vector3(520, 0.5, 460), _soil_deep_mat)
	_box(under_group, Vector3(6, -9.8, 9), Vector3(252, 0.5, 212), _soil_mat)

## 敞口混凝土管沟：底板 + 两侧壁（无盖板），电缆从上方直接可见。
func _build_trench(pts: Array) -> void:
	for i in range(pts.size() - 1):
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[i + 1]
		var dx := b.x - a.x
		var dz := b.z - a.z
		var len := sqrt(dx * dx + dz * dz)
		if len < 0.5:
			continue
		var seg := Node3D.new()
		seg.position = Vector3((a.x + b.x) / 2.0, 0, (a.z + b.z) / 2.0)
		seg.rotation.y = atan2(dx, dz)
		under_group.add_child(seg)
		_box(seg, Vector3(0, DUCT_Y - 1.55, 0), Vector3(4.6, 0.5, len + 1.4), _trench_mat)
		_box(seg, Vector3(-2.05, DUCT_Y - 0.75, 0), Vector3(0.55, 1.7, len + 1.4), _trench_mat)
		_box(seg, Vector3(2.05, DUCT_Y - 0.75, 0), Vector3(0.55, 1.7, len + 1.4), _trench_mat)

## Catmull-Rom 采样（Curve3D 默认即 Catmull-Rom，与旧版 curve 同口径），1 米一步。
func _curve_samples(pts: Array) -> PackedVector3Array:
	var curve := Curve3D.new()
	curve.bake_interval = 1.0
	for p in pts:
		var v: Vector3 = p
		curve.add_point(Vector3(v.x, DUCT_Y, v.z))
	return curve.get_baked_points()

## 沿采样点扫掠出圆管（水平路径，帧用固定 up 向量）。
func _build_tube(samples: PackedVector3Array, radius: float, mat: Material) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ring := 8
	var up := Vector3.UP
	for i in range(samples.size() - 1):
		var a: Vector3 = samples[i]
		var b: Vector3 = samples[i + 1]
		var dir := (b - a).normalized()
		if dir.length() < 0.5:
			continue
		var side := dir.cross(up).normalized()
		var up2 := side.cross(dir).normalized()
		for k in range(ring):
			var a0 := TAU * float(k) / float(ring)
			var a1 := TAU * float(k + 1) / float(ring)
			var v00: Vector3 = a + (side * cos(a0) + up2 * sin(a0)) * radius
			var v01: Vector3 = a + (side * cos(a1) + up2 * sin(a1)) * radius
			var v10: Vector3 = b + (side * cos(a0) + up2 * sin(a0)) * radius
			var v11: Vector3 = b + (side * cos(a1) + up2 * sin(a1)) * radius
			st.add_vertex(v00)
			st.add_vertex(v10)
			st.add_vertex(v11)
			st.add_vertex(v00)
			st.add_vertex(v11)
			st.add_vertex(v01)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	return mi

## 电缆拾取体：每段一个盒子（层 2），meta line = 线路号。
func _build_cable_pick(pts: Array, line_idx: int) -> void:
	for i in range(pts.size() - 1):
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[i + 1]
		var dx := b.x - a.x
		var dz := b.z - a.z
		var len := sqrt(dx * dx + dz * dz)
		if len < 0.5:
			continue
		var body := StaticBody3D.new()
		body.collision_layer = PICK_CABLE_LAYER
		body.collision_mask = 0
		body.set_meta("line", line_idx)
		body.position = Vector3((a.x + b.x) / 2.0, DUCT_Y, (a.z + b.z) / 2.0)
		body.rotation.y = atan2(dx, dz)
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(6.0, 3.0, len + 1.0)
		shape.shape = box
		body.add_child(shape)
		under_group.add_child(body)

## 接头井（地下）+ 检修井盖与标识桩（地面），旧版尺寸原样搬运。
func _build_well(w: Dictionary) -> void:
	var pos: Vector2 = w["pos"]
	var line_idx: int = w["line"]
	var color: Color = (LINES[line_idx] as Dictionary)["color"]
	var g := Node3D.new()
	g.position = Vector3(pos.x, 0, pos.y)
	under_group.add_child(g)
	_box(g, Vector3(0, -6.1, 0), Vector3(7.4, 4.8, 7.4), _u_conc_mat)
	_cyl(g, Vector3(0, -2.3, 0), 2.0, 2.0, 4.2, _u_conc_mat, 18)
	_cyl(g, Vector3(0, -8.6, 0), 3.3, 3.3, 0.35, _u_dark_mat, 18)
	_torus(g, Vector3(0, -3.9, 0), 2.18, 3.02, _ring_mat(color))
	var wbody := StaticBody3D.new()
	wbody.collision_layer = PICK_CABLE_LAYER
	wbody.collision_mask = 0
	wbody.set_meta("line", line_idx)
	wbody.position = Vector3(pos.x, -4.5, pos.y)
	var wshape := CollisionShape3D.new()
	var wbox := BoxShape3D.new()
	wbox.size = Vector3(8.0, 9.0, 8.0)
	wshape.shape = wbox
	wbody.add_child(wshape)
	under_group.add_child(wbody)
	# 地面：检修井盖（铸铁圆盖 + 线路同色环）+ 电缆标识桩（层 4，地面模式可点）。
	var mg := Node3D.new()
	mg.position = Vector3(pos.x, 0, pos.y)
	manhole_group.add_child(mg)
	_cyl(mg, Vector3(0, 0.1, 0), 1.25, 1.25, 0.16, _well_dark_mat, 20)
	_torus(mg, Vector3(0, 0.19, 0), 1.16, 1.34, _ring_mat(color))
	_box(mg, Vector3(2.1, 0.52, 1.4), Vector3(0.34, 1.05, 0.34), _conc_mat)
	_box(mg, Vector3(2.1, 1.18, 1.4), Vector3(0.4, 0.3, 0.4), _ring_mat(color))
	var mbody := StaticBody3D.new()
	mbody.collision_layer = PICK_MANHOLE_LAYER
	mbody.collision_mask = 0
	mbody.set_meta("line", line_idx)
	mbody.position = Vector3(pos.x, 0.1, pos.y)
	var mshape := CollisionShape3D.new()
	var mcyl := CylinderShape3D.new()
	mcyl.radius = 1.6
	mcyl.height = 0.8
	mshape.shape = mcyl
	mbody.add_child(mshape)
	manhole_group.add_child(mbody)

func _ring_mat(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = color
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = 0.6
	return m

## 地下变电室（变压器下方）：底板 + 四壁 + 油箱 + 3 台开关柜 + 绿灯。
func _build_basement() -> void:
	var g := Node3D.new()
	g.position = BASEMENT_POS
	under_group.add_child(g)
	var w := BASEMENT_SIZE.x
	var d := BASEMENT_SIZE.y
	_box(g, Vector3(0, -8.7, 0), Vector3(w, 0.5, d), _u_conc_mat)
	_box(g, Vector3(0, -5.05, -d / 2.0 + 0.25), Vector3(w, 7.4, 0.5), _u_conc_mat)
	_box(g, Vector3(0, -5.05, d / 2.0 - 0.25), Vector3(w, 7.4, 0.5), _u_conc_mat)
	_box(g, Vector3(-w / 2.0 + 0.25, -5.05, 0), Vector3(0.5, 7.4, d), _u_conc_mat)
	_box(g, Vector3(w / 2.0 - 0.25, -5.05, 0), Vector3(0.5, 7.4, d), _u_conc_mat)
	_box(g, Vector3(-5, -6.0, 0), Vector3(9.5, 5.0, 6.0), _tank_mat)
	for i in range(3):
		_box(g, Vector3(3.0 + i * 3.4, -5.75, -6.5), Vector3(2.9, 5.4, 1.9), _cab_mat)
		_sphere(g, Vector3(3.0 + i * 3.4, -4.1, -5.5), 0.32, _green_dot_mat, 10)
	var body := StaticBody3D.new()
	body.collision_layer = PICK_CABLE_LAYER
	body.collision_mask = 0
	body.set_meta("line", -1)
	body.position = Vector3(BASEMENT_POS.x, -5.0, BASEMENT_POS.z)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(w, 8.0, d)
	shape.shape = box
	body.add_child(shape)
	under_group.add_child(body)

## 地下组独立补光（只在地下组内，随地下组显隐；太阳阴影在地下模式下由 main 关掉）。
func _build_lights() -> void:
	for lp in [Vector3(-55, -1, -20), Vector3(35, -1, -24), Vector3(75, -1, -30), Vector3(-10, -1, 30)]:
		var omni := OmniLight3D.new()
		omni.position = lp
		omni.light_color = Color("#fff1cf")
		omni.light_energy = 1.3
		omni.omni_range = 130.0
		omni.omni_attenuation = 1.2
		omni.shadow_enabled = false
		under_group.add_child(omni)

func set_visible_under(on: bool) -> void:
	under_group.visible = on
	manhole_group.visible = not on

func under_visible() -> bool:
	return under_group.visible

## 每帧：流光点按实时功率运动（charge_detail.gd 同口径的速度标度），零功率停（藏点）。
func update_frame(st: Dictionary, _t: float, delta: float) -> void:
	for p in _paths:
		var pw: Dictionary = _power_for(int(p["line"]), st)
		var mag: float = float(pw["pow"])
		p["pow"] = mag
		var vis := mag > 2.0
		var dots: Array = p["dots"]
		for d in dots:
			(d as MeshInstance3D).visible = vis
		if not vis:
			continue
		var speed := 0.06 + mag / 2200.0
		p["u"] = fposmod(float(p["u"]) + delta * speed * float(pw["dir"]), 1.0)
		var samples: PackedVector3Array = p["samples"]
		for i in range(dots.size()):
			var u := fposmod(float(p["u"]) + float(i) / float(dots.size()), 1.0)
			(dots[i] as MeshInstance3D).position = _sample_at(samples, u)

func _sample_at(samples: PackedVector3Array, u: float) -> Vector3:
	var n := samples.size()
	if n == 0:
		return Vector3.ZERO
	if n == 1:
		return samples[0]
	var f := clampf(u, 0.0, 1.0) * float(n - 1)
	var i0 := int(f)
	var i1 := mini(i0 + 1, n - 1)
	return samples[i0].lerp(samples[i1], f - float(i0))

## 各线路实时功率与方向（旧版 get() 原样搬运，只改 st 取值口径）。
## 返回 {pow: 幅值 kW, dir: +1 顺路径 / -1 逆路径, text: 方向文案, interrupted: 是否中断}。
func _power_for(line_idx: int, st: Dictionary) -> Dictionary:
	match line_idx:
		0:
			var pv: float = st.get("pv", 0.0)
			if pv > 2.0:
				return {"pow": pv, "dir": 1, "text": "光伏阵列 → 校园母线 / 储能柜", "interrupted": false}
			return {"pow": 0.0, "dir": 1, "text": "无出力（夜间 / 阴影）", "interrupted": false}
		1:
			var b: float = st.get("batt", 0.0)
			if b > 1.0:
				return {"pow": b, "dir": 1, "text": "储能柜 → 配电房母线（放电削峰）", "interrupted": false}
			if b < -1.0:
				return {"pow": -b, "dir": -1, "text": "母线 / 光伏 → 储能柜（充电）", "interrupted": false}
			return {"pow": 0.0, "dir": 1, "text": "待机，无功率流动", "interrupted": false}
		2:
			if island:
				return {"pow": 0.0, "dir": 1, "text": "⚠ 已中断（孤岛运行）", "interrupted": true}
			return {"pow": float(st.get("grid", 0.0)), "dir": 1, "text": "外部电网 → 变压器", "interrupted": false}
		3:
			if island:
				return {"pow": 0.0, "dir": 1, "text": "⚠ 变压器失电，仅核心回路供电", "interrupted": true}
			return {"pow": float(st.get("grid", 0.0)), "dir": 1, "text": "配电房 → 教学楼群", "interrupted": false}
		4:
			var e: float = st.get("ev", 0.0)
			if e > 1.0:
				return {"pow": e, "dir": -1, "text": "车辆 → 校园母线（V2G 放电）", "interrupted": false}
			return {"pow": 0.0, "dir": 1, "text": "车辆充电中（错峰安排，见负荷曲线）", "interrupted": false}
	return {"pow": 0.0, "dir": 1, "text": "", "interrupted": false}

## 信息卡与走向小图共用的线路信息。idx = -1 为地下变电室。
func get_line_info(idx: int, st: Dictionary) -> Dictionary:
	if idx == -1:
		var live := "⚠ 市电中断，变电室仅维持核心回路" if island else "当前购电 %d kW · 变压器总容量实测 3000 kVA" % int(round(float(st.get("grid", 0.0))))
		return {"title": "地下变电室", "desc": "变压器与高压开关柜设在配电房东侧的地下变电室内，地面只留通风口与检修井。10 kV 进线电缆在此降压后，经配电房母线分配到全校。", "note": "变压器总容量实测 3000 kVA，双路进线。", "pow_text": live, "dir_text": "外部电网 → 配电房母线", "kw_short": "中断" if island else "%d kW" % int(round(float(st.get("grid", 0.0))))}
	var line: Dictionary = LINES[idx]
	var pw: Dictionary = _power_for(idx, st)
	var mag: float = float(pw["pow"])
	var pow_text := "中断" if bool(pw["interrupted"]) else ("%d kW" % int(round(mag)) if mag > 2.0 else "0 kW（无功率流动）")
	var kw_short := "中断" if bool(pw["interrupted"]) else ("%d kW" % int(round(mag)) if mag > 2.0 else "0 kW")
	return {"title": String(line["title"]), "desc": String(line["desc"]), "note": String(line["note"]), "pow_text": pow_text, "dir_text": String(pw["text"]), "kw_short": kw_short}

## 走向小图数据：每条物理路径一条记录（主线标 main，供小图只标主线功率）。
func map_cables() -> Array:
	var out: Array = []
	for p in _paths:
		var line: Dictionary = LINES[int(p["line"])]
		var pts2: Array = []
		for s in (p["samples"] as PackedVector3Array):
			pts2.append(Vector2(s.x, s.z))
		out.append({"line": int(p["line"]), "color": line["color"], "pts": pts2, "main": bool(p["main"])})
	return out

func map_wells() -> Array:
	var out: Array = []
	for w in WELLS:
		var line: Dictionary = LINES[int(w["line"])]
		out.append({"pos": w["pos"], "color": line["color"]})
	return out

func line_short(idx: int) -> String:
	return String(LINE_SHORT[idx])

## verify 用：某线路主线第 i 个流光点的位置 / 可见性。
func _first_path_of_line(line_idx: int) -> Dictionary:
	for p in _paths:
		if int(p["line"]) == line_idx and bool(p["main"]):
			return p
	return {}

func line_dot_position(line_idx: int, dot_idx: int) -> Vector3:
	var p := _first_path_of_line(line_idx)
	if p.is_empty():
		return Vector3.ZERO
	return ((p["dots"] as Array)[dot_idx] as MeshInstance3D).position

func line_dot_visible(line_idx: int, dot_idx: int) -> bool:
	var p := _first_path_of_line(line_idx)
	if p.is_empty():
		return false
	return ((p["dots"] as Array)[dot_idx] as MeshInstance3D).visible

func _box(parent: Node3D, pos: Vector3, size: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.material_override = mat
	parent.add_child(mi)
	return mi

func _cyl(parent: Node3D, pos: Vector3, r_top: float, r_bot: float, h: float, mat: Material, sides: int = 20) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r_top
	cm.bottom_radius = r_bot
	cm.height = h
	cm.radial_segments = sides
	mi.mesh = cm
	mi.position = pos
	mi.material_override = mat
	parent.add_child(mi)
	return mi

func _torus(parent: Node3D, pos: Vector3, inner_r: float, outer_r: float, mat: Material) -> MeshInstance3D:
	# Godot 的 TorusMesh 环面在 XZ 平面（轴为 Y），不用像 Three.js 那样转 90°。
	var mi := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = inner_r
	tm.outer_radius = outer_r
	mi.mesh = tm
	mi.position = pos
	mi.material_override = mat
	parent.add_child(mi)
	return mi

func _sphere(parent: Node3D, pos: Vector3, r: float, mat: Material, segments: int = 12) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = r
	sm.height = r * 2.0
	sm.radial_segments = segments
	sm.rings = segments / 2
	mi.mesh = sm
	mi.position = pos
	mi.material_override = mat
	parent.add_child(mi)
	return mi
