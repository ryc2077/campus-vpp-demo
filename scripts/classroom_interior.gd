class_name ClassroomInterior
extends Node3D
## 教室內景（模型一 · 一号教学楼）：实测 7.26m × 9.68m，约 70.3㎡，层高 3.5m。
## 南墙留 3m 剖切口（相机经此飞入）；黑板在北墙；2 台 5 匹空调挂北墙两侧；
## 课桌椅 6 排；墙面温度计；冷气/热浪用半透明气流板表示。
## （GlbLoader 用 preload：见 campus_builder.gd 注释。）
const GlbLoader = preload("res://scripts/glb_loader.gd")

var ac_louvers: Array[MeshInstance3D] = []
var ac_leds: Array[MeshInstance3D] = []
var thermo_fill: MeshInstance3D
var cool_fx: MeshInstance3D
var warm_fx: MeshInstance3D

const W := 9.68
const D := 7.26
const H := 3.5

func _ready() -> void:
	_build()

func _mat(c: Color, rough: float = 0.9) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	return m

func _box(pos: Vector3, size: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.material_override = mat
	add_child(mi)
	return mi

func _build() -> void:
	# 教室 GLB（局部坐标，房间中心原点）优先；加载失败回退程序化并警告
	var inst := GlbLoader.load_glb(GlbLoader.SCENES["classroom"])
	if inst != null:
		inst.name = "ClassroomGLB"
		add_child(inst)
		_fix_chair_layout(inst)
		_add_fill_light()
		return
	_build_procedural()
	_add_fill_light()

# 椅子布局修正（2026-12-05，断言 fix2-5；2026-12-05 晚纠正朝向）：
# 黑板在西墙（GLB 里 x=-4.78），学生须面朝西（-X）。椅子网格本身就朝西：
# 靠背顶点重心 x=+0.16、椅面 x=-0.02，坐向为 -X，不用转。
# 上一版错在桌椅同转 -90°：把学生转成了面朝北侧墙（-Z），背对黑板。
# 椅子仍放桌后（东侧，dx=+0.55）：桌深（x）0.42、椅深（x）0.39，
# 桌东缘 +0.25、椅西缘 +0.34，留缝 9cm；下排桌西缘 +0.83、椅东缘 +0.72，
# 留缝 11cm；最东一列椅背约 x=4.54，东墙内面 4.67，不挡。
# 断言：dx 0.4–0.9、|dz|≤0.35、rotation.y=0。绝对量赋值，可重复调用（重建也不怕）。
# 回退分支（程序化）本就椅在桌后 z+0.55，不走这里。
func _fix_chair_layout(inst: Node) -> void:
	var desks := {}
	var chairs: Array = []
	var stack: Array = [inst]
	while not stack.is_empty():
		var nd: Node = stack.pop_back()
		for ch in nd.get_children():
			stack.append(ch)
		var mi := nd as MeshInstance3D
		if mi == null:
			continue
		var nm := String(mi.name)
		if nm.begins_with("desk_"):
			desks[nm.substr(5)] = mi
		elif nm.begins_with("chair_"):
			chairs.append(mi)
	var _desk_mat_done := false
	for d in desks.values():
		(d as Node3D).rotation.y = 0.0
		# 桌面提亮（2026-12-05）：03 图里桌面与浅色地面几乎同色、看不见（fix2 同病，
		# 只有烘焙轮的噪点让桌面显形）。desk_wood（mat 6）只被 48 张学生桌共用
		# （mesh 73 prim 0），提亮 albedo（×纹理）让桌面暖亮、与地面区分。
		# albedo_color >1 是 HDR 乘数，渲染时钳制，不发光。若桌面根本不渲染，
		# 这招无效，CI 图会直接证明（再查渲染原因）。
		if not _desk_mat_done:
			_desk_mat_done = true
			var dm := (d as MeshInstance3D).mesh as ArrayMesh
			if dm != null and dm.get_surface_count() > 0:
				var sm := dm.surface_get_material(0) as StandardMaterial3D
				if sm != null:
					sm.albedo_color = Color(1.4, 1.25, 1.05)
	for ch in chairs:
		var key := String(ch.name).substr(6)
		if not desks.has(key):
			continue
		var d := desks[key] as MeshInstance3D
		ch.rotation.y = 0.0
		ch.position = d.position + Vector3(0.55, 0, 0)

# R2-T30 室内补光：两盏暖色聚光灯，水平对打南/北墙（BLENDER_MODELS.md §30）。
# 只照室内：SpotLight3D 默认 spot_range=5m，灯在房间中心、锥角 120°，
# 锥体基本不出南/北墙；且灯挂在 ClassroomInterior 下，内景在总览等场景
# visible=false 时灯不渲染，室外灯光/草地不受影响（T7 五档 SPEC 不动）。
# 参数是探针实测定案（Omni 会把已达标的西墙一起抬亮，不可用；见 §30）：
# 位置 (0, 1.8, ±0.4)、朝向水平向外（沿 ±z）、色 #ffe0b3、能量 1.5、
# 锥角 120°、衰减 1.0、无阴影。朝向用 rotation 定（Spot 默认沿 -z 出光，
# 向南一盏转 180°），不用 look_at（内景在主场景里有全局位移，look_at
# 的全局目标点在局部坐标下会指错方向）。
const FILL_COLOR := Color("#ffe0b3")
const FILL_ENERGY := 1.5
const FILL_ANGLE := 120.0
const FILL_HEIGHT := 1.8
const FILL_ZOFF := 0.4

# R2-T46 第三盏（§47）：只罩南墙西端窄条的窄锥补光。§45 原定锥角 50°，
# 探针实测在 Godot 4.4 里无效——50° 的有效半角约 50°（30–38° 离轴点仍吃
# +14–+32 R，46.5° 仍 +3–4，60° 才归零），会把 S1/S2 窗间墙（离轴
# 30–37°）吹到 138–143，超 §45 上限 135；按 §45“调锥角重扫”条款改
# 25°（即 §45 想要的半角 25°），探针全口径通过（见 §47）。
# 位置 (-2.2, 1.8, +1.0)、目标 (-3.8, 0.7, +3.6)、色 #ffe0b3、
# 能量 0.8、锥角 25°、range 4m、衰减 1.0、无阴影。朝向用 rotation 定
# （Basis.looking_at 的 -z 对准目标方向再取 euler；探针核对 fwd·want=1.0，
# rot_deg (-19.81, 148.39, 0)），不用 look_at（§30 教训）。
const FILL3_POS := Vector3(-2.2, 1.8, 1.0)
const FILL3_TARGET := Vector3(-3.8, 0.7, 3.6)
const FILL3_ENERGY := 0.8
const FILL3_ANGLE := 25.0
const FILL3_RANGE := 4.0

func _add_fill_light() -> void:
	for dir in [-1.0, 1.0]:
		var sp := SpotLight3D.new()
		sp.name = "FillSpotNorth" if dir < 0.0 else "FillSpotSouth"
		sp.position = Vector3(0, FILL_HEIGHT, dir * FILL_ZOFF)
		sp.rotation = Vector3(0, PI, 0) if dir > 0.0 else Vector3.ZERO
		sp.light_color = FILL_COLOR
		sp.light_energy = FILL_ENERGY
		sp.spot_angle = FILL_ANGLE
		sp.spot_attenuation = 1.0
		sp.shadow_enabled = false
		add_child(sp)
	var sp3 := SpotLight3D.new()
	sp3.name = "FillSpotSouthWest"
	sp3.position = FILL3_POS
	sp3.rotation = Basis.looking_at(FILL3_TARGET - FILL3_POS, Vector3.UP).get_euler()
	sp3.light_color = FILL_COLOR
	sp3.light_energy = FILL3_ENERGY
	sp3.spot_angle = FILL3_ANGLE
	sp3.spot_range = FILL3_RANGE
	sp3.spot_attenuation = 1.0
	sp3.shadow_enabled = false
	add_child(sp3)

func _build_procedural() -> void:
	# 地面 / 天花
	_box(Vector3(0, 0.05, 0), Vector3(W, 0.1, D), _mat(Color("#cbb894")))
	_box(Vector3(0, H + 0.05, 0), Vector3(W, 0.1, D), _mat(Color("#f5f2ea")))
	# 北墙（黑板墙，-z）与东、西墙
	_box(Vector3(0, H / 2, -D / 2), Vector3(W, H, 0.15), _mat(Color("#f3ede0")))
	_box(Vector3(-W / 2, H / 2, 0), Vector3(0.15, H, D), _mat(Color("#f3ede0")))
	_box(Vector3(W / 2, H / 2, 0), Vector3(0.15, H, D), _mat(Color("#f3ede0")))
	# 南墙（+z）：左右两段 + 门楣，中间留 3m 剖切口
	var seg_w := (W - 3.0) / 2.0
	_box(Vector3(-(1.5 + seg_w / 2.0), H / 2, D / 2), Vector3(seg_w, H, 0.15), _mat(Color("#f3ede0")))
	_box(Vector3(1.5 + seg_w / 2.0, H / 2, D / 2), Vector3(seg_w, H, 0.15), _mat(Color("#f3ede0")))
	_box(Vector3(0, H - 0.4, D / 2), Vector3(3.0, 0.8, 0.15), _mat(Color("#f3ede0")))
	# 黑板（北墙）
	_box(Vector3(0, 1.7, -D / 2 + 0.12), Vector3(4.6, 1.3, 0.08), _mat(Color("#2e5d43"), 0.6))
	# 讲台
	_box(Vector3(0, 0.5, -D / 2 + 0.9), Vector3(2.0, 1.0, 0.7), _mat(Color("#8a6f4d")))
	# 课桌椅：6 排 × 4 列，朝北。2026-12-04 窄幅修复 #5：旧版桌子是两块通长
	# 侧板（0.06×0.5×0.5，整块落地、看上去像实心墩子）、椅子只有一块中央
	# 立板顶着一块平板（无椅背、无可见椅腿），720p 下读成“无腿无椅的平板
	# 贴地”。现改 4 条独立桌腿 + 4 条独立椅腿 + 椅背；桌面高 0.70m、椅面
	# 高 0.45m，与 GLB 教室（桌顶 y 0.67–0.70、椅面 y 约 0.40、椅背顶
	# 0.888）同口径，风格（同色板材 + 同色椅面）不变。
	var desk_mat := _mat(Color("#a9805a"))
	var chair_mat := _mat(Color("#5b7186"))
	var r := 0
	while r < 6:
		var c := 0
		while c < 4:
			var x := -3.3 + c * 2.2
			var z := -1.6 + r * 1.05
			# 桌面：1.1×0.55，顶面 y 0.74、底面 y 0.66（中心 0.70）
			_box(Vector3(x, 0.70, z), Vector3(1.1, 0.08, 0.55), desk_mat)
			# 桌腿：4 条 0.06 方柱，y 0–0.66（中心 0.33），内收于桌面四角
			for lx in [-0.48, 0.48]:
				for lz in [-0.22, 0.22]:
					_box(Vector3(x + lx, 0.33, z + lz), Vector3(0.06, 0.66, 0.06), desk_mat)
			# 椅面：0.95×0.45，顶面 y 0.485、底面 y 0.415（中心 0.45）
			_box(Vector3(x, 0.45, z + 0.55), Vector3(0.95, 0.07, 0.45), chair_mat)
			# 椅腿：4 条 0.05 方柱，y 0–0.42（中心 0.21）
			for lx in [-0.40, 0.40]:
				for lz in [0.38, 0.72]:
					_box(Vector3(x + lx, 0.21, z + lz), Vector3(0.05, 0.42, 0.05), chair_mat)
			# 椅背：0.9 宽 × 0.46 高 × 0.04 厚，y 0.45–0.91，立在椅面南沿
			_box(Vector3(x, 0.68, z + 0.75), Vector3(0.9, 0.46, 0.04), chair_mat)
			c += 1
		r += 1
	# 2 台空调（北墙两侧，美的 KFR-120LW 柜机示意为壁挂分体）
	var ac_x := [-3.6, 3.6]
	for ax in ac_x:
		_box(Vector3(ax, 2.9, -D / 2 + 0.25), Vector3(1.5, 0.5, 0.35), _mat(Color("#eef2f5"), 0.4))
		var louver := _box(Vector3(ax, 2.68, -D / 2 + 0.42), Vector3(1.3, 0.08, 0.06), _mat(Color("#b8c4ce"), 0.4))
		ac_louvers.append(louver)
		var led_mat := StandardMaterial3D.new()
		led_mat.albedo_color = Color("#888888")
		led_mat.emission_enabled = true
		led_mat.emission = Color("#38f27a")
		led_mat.emission_energy_multiplier = 0.4
		var led := _box(Vector3(ax + 0.55, 2.9, -D / 2 + 0.44), Vector3(0.12, 0.12, 0.05), led_mat)
		ac_leds.append(led)
	# 墙面温度计（东墙）
	_box(Vector3(W / 2 - 0.12, 1.9, 0.5), Vector3(0.06, 1.1, 0.35), _mat(Color("#e8e2d4")))
	var fill_mat := StandardMaterial3D.new()
	fill_mat.albedo_color = Color("#2fbf71")
	fill_mat.emission_enabled = true
	fill_mat.emission = Color("#2fbf71")
	fill_mat.emission_energy_multiplier = 0.5
	thermo_fill = _box(Vector3(W / 2 - 0.12, 1.55, 0.5), Vector3(0.07, 0.5, 0.2), fill_mat)
	# 冷气 / 热浪气流板（半透明，开关由 main 控制显隐）
	var cool_mat := StandardMaterial3D.new()
	cool_mat.albedo_color = Color(0.2, 0.6, 1.0, 0.18)
	cool_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	cool_fx = _box(Vector3(0, 1.9, -1.2), Vector3(8.0, 2.2, 2.4), cool_mat)
	cool_fx.visible = false
	var warm_mat := StandardMaterial3D.new()
	warm_mat.albedo_color = Color(1.0, 0.45, 0.2, 0.15)
	warm_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	warm_fx = _box(Vector3(0, 1.9, 0.5), Vector3(8.0, 2.2, 2.4), warm_mat)
	warm_fx.visible = false
	# 窗户（东、西墙各 2 扇亮窗）
	var win_mat := StandardMaterial3D.new()
	win_mat.albedo_color = Color("#bcdcf5")
	win_mat.emission_enabled = true
	win_mat.emission = Color("#bcdcf5")
	win_mat.emission_energy_multiplier = 0.5
	for wx in [-W / 2 + 0.08, W / 2 - 0.08]:
		for wz in [-1.8, 1.8]:
			_box(Vector3(wx, 2.0, wz), Vector3(0.06, 1.5, 1.4), win_mat)

func set_ac(on: bool, temp_c: float, t: float) -> void:
	for lv in ac_louvers:
		lv.rotation.x = (0.55 + 0.25 * sin(t * 3.0)) if on else 0.05
	for led in ac_leds:
		var m: StandardMaterial3D = led.material_override
		m.emission_energy_multiplier = 1.6 if on else 0.2
		m.albedo_color = Color("#38f27a") if on else Color("#888888")
	if thermo_fill != null:
		var frac := clampf((temp_c - 15.0) / 22.0, 0.04, 1.0)
		thermo_fill.scale.y = frac
		thermo_fill.position.y = 1.35 + 0.55 * frac
		var m2: StandardMaterial3D = thermo_fill.material_override
		var col := Color("#3b82c4") if temp_c < 24.0 else (Color("#e2574c") if temp_c > 28.0 else Color("#2fbf71"))
		m2.albedo_color = col
		m2.emission = col
	# GLB 模式下程序化气流板不存在（_build 已整体换成 GLB），判空避免报错
	if cool_fx != null:
		cool_fx.visible = on
	if warm_fx != null:
		warm_fx.visible = (not on) and temp_c > 26.3
