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
		_fix_desk_materials(inst)
		_add_thermometer_glb()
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
	for d in desks.values():
		(d as Node3D).rotation.y = 0.0
	# 桌面提亮已由 _fix_desk_materials 接管（2026-12-05 的 albedo 1.4 倍
	# 在实机上仍读成黑平板，见 _fix_desk_materials 注释），这里不再单改。
	for ch in chairs:
		var key := String(ch.name).substr(6)
		if not desks.has(key):
			continue
		var d := desks[key] as MeshInstance3D
		ch.rotation.y = 0.0
		ch.position = d.position + Vector3(0.55, 0, 0)

# 桌椅材质修复（2026-12-09 教室修复线）：GLB 桌椅在用户真机（Windows，
# GL Compatibility）上读成黑平板。探针事实：桌面贴图本身是暖木色
# （均值 0.77,0.62,0.41），近景探针里桌面也是亮木色；但实机整片黑，
# 2026-12-05 的 albedo 1.4 倍提亮也没救回来。材质对灯光/环境的依赖
# 太重是主因：chair_wood 底色近黑 (0.09,0.13,0.22)、leg_metal metallic
# 0.75（金属面在暗室内反射不到环境光就发黑）、desk_wood 还挂着法线贴图。
# 修法：三件套全部改纯色、无贴图、低金属——桌面暖木色、椅面蓝灰、腿中灰，
# 不依赖贴图与环境反射，任何灯光下都可读。讲台桌（DeskWood/DeskDark）
# 与黑板（BoardGreen）同法处理：讲台面暖木、体暖灰棕，黑板提亮 1.3 倍
# （仍是深绿黑板，不是黑块）。材质是共享实例（48 桌共用 1 个 desk_wood），
# 改一次全生效；只动教室 GLB 内的材质，不碰别的场景。
func _set_solid(sm: StandardMaterial3D, col: Color, metallic: float, rough: float) -> void:
	sm.albedo_texture = null
	sm.metallic_roughness_texture = null
	sm.normal_texture = null
	sm.albedo_color = col
	sm.metallic = metallic
	sm.roughness = rough

func _fix_desk_materials(inst: Node) -> void:
	var done := {}
	var fixed := 0
	var stack: Array = [inst]
	while not stack.is_empty():
		var nd: Node = stack.pop_back()
		for ch in nd.get_children():
			stack.append(ch)
		var mi := nd as MeshInstance3D
		if mi == null:
			continue
		var mesh := mi.mesh as ArrayMesh
		if mesh == null:
			continue
		var nm := String(mi.name)
		for si in range(mesh.get_surface_count()):
			var sm := mesh.surface_get_material(si) as StandardMaterial3D
			if sm == null:
				continue
			var key := sm.get_instance_id()
			if done.has(key):
				continue
			# 学生桌/椅按 surface 序号定材质（探针核对：surf0=木、surf1=腿）
			if nm.begins_with("desk_"):
				done[key] = true
				if si == 0:
					_set_solid(sm, Color(0.72, 0.52, 0.30), 0.0, 0.75)
				elif si == 1:
					_set_solid(sm, Color(0.45, 0.47, 0.50), 0.1, 0.55)
				fixed += 1
			elif nm.begins_with("chair_"):
				done[key] = true
				if si == 0:
					_set_solid(sm, Color(0.36, 0.44, 0.56), 0.0, 0.75)
				elif si == 1:
					_set_solid(sm, Color(0.45, 0.47, 0.50), 0.1, 0.55)
				fixed += 1
			elif nm == "DeskTop":
				done[key] = true
				_set_solid(sm, Color(0.62, 0.42, 0.24), 0.0, 0.75)
				fixed += 1
			elif nm == "DeskSideR" or nm == "DeskSideL" or nm == "DeskPlinth" or nm == "DeskFront":
				done[key] = true
				_set_solid(sm, Color(0.32, 0.27, 0.22), 0.0, 0.8)
				fixed += 1
			elif nm == "Blackboard":
				done[key] = true
				sm.albedo_color = Color(1.3, 1.3, 1.3)
				fixed += 1
	print("[Classroom] 桌椅材质修复：改了 %d 个共享材质" % fixed)

# 墙面温度计（2026-12-09 教室修复线）：GLB 模式之前没有温度计（只在
# 程序化回退分支里有个无刻度无数字的色块）。新版挂在黑板墙（西墙）黑板
# 北侧，默认机位可见。结构：白底板 + 温度管 + 5 档刻度 + 数字读数
# （Label3D，接 set_ac 的模型温度实时变，不是写死数）。
# 温度管本地坐标：管身 0.85 高、中心 y=-0.05（底 -0.475、顶 0.375）；
# 填充柱满高 0.8，按 frac 从管底往上长（set_ac 里算）。
const THERMO_TUBE_BOTTOM := -0.475
const THERMO_FILL_FULL_H := 0.8
var thermo_label: Label3D

func _add_thermometer_glb() -> void:
	# 西墙 x=-4.78，黑板占 z[-1.8,1.8]；温度计放 z=-2.4（黑板北侧），
	# y=1.9，朝 +x（向室内）。底板 0.04 厚、中心 x=-4.78，背面正好贴墙面
	# （黑板背面也在 -4.80），正面与黑板前沿齐平。
	# z=-2.7→-2.4（2026-12-10 任务 2）：旧位读数 label 右缘屏上 x≈874，
	# 超过面板左缘 868 被切约 6px；南移 0.3m 后 label 右缘约 834，离面板
	# 34px。label 南缘在局部 z=-1.95，仍在黑板北缘（-1.8）以北 0.15m，不压黑板。
	_add_thermometer(Vector3(-4.78, 1.9, -2.4), Vector3(1, 0, 0))

func _add_thermometer(pos: Vector3, facing: Vector3) -> void:
	var g := Node3D.new()
	g.name = "Thermometer"
	g.position = pos
	# Label3D 文字朝 +z；Basis.looking_at 让 -z 对准给定方向，
	# 要 +z 对准室内（facing），就传 -facing。
	g.rotation = Basis.looking_at(-facing, Vector3.UP).get_euler()
	add_child(g)
	# 底板：0.34 宽 × 1.1 高 × 0.04 厚，白底
	var plate := MeshInstance3D.new()
	var pb := BoxMesh.new()
	pb.size = Vector3(0.34, 1.1, 0.04)
	plate.mesh = pb
	plate.material_override = _mat(Color("#f8f6f0"), 0.6)
	g.add_child(plate)
	# 温度管（固定外框）：0.07 宽 × 0.85 高，浅灰
	var tube := MeshInstance3D.new()
	var tb := BoxMesh.new()
	tb.size = Vector3(0.07, 0.85, 0.02)
	tube.mesh = tb
	tube.position = Vector3(-0.06, -0.05, 0.03)
	tube.material_override = _mat(Color("#d7dee6"), 0.4)
	g.add_child(tube)
	# 填充柱（随温度伸缩，set_ac 驱动）
	var fill_mat := StandardMaterial3D.new()
	fill_mat.albedo_color = Color("#2fbf71")
	fill_mat.emission_enabled = true
	fill_mat.emission = Color("#2fbf71")
	fill_mat.emission_energy_multiplier = 0.5
	thermo_fill = MeshInstance3D.new()
	var fb := BoxMesh.new()
	fb.size = Vector3(0.05, THERMO_FILL_FULL_H, 0.03)
	thermo_fill.mesh = fb
	thermo_fill.position = Vector3(-0.06, THERMO_TUBE_BOTTOM + THERMO_FILL_FULL_H * 0.5, 0.045)
	thermo_fill.material_override = fill_mat
	g.add_child(thermo_fill)
	# 刻度：5 档（20/24/28/32/36℃），横条 + 数字
	var tick_mat := _mat(Color("#334155"), 0.6)
	for tv in [20.0, 24.0, 28.0, 32.0, 36.0]:
		var ty: float = THERMO_TUBE_BOTTOM + (tv - 15.0) / 22.0 * THERMO_FILL_FULL_H
		var tick := MeshInstance3D.new()
		var tk := BoxMesh.new()
		tk.size = Vector3(0.07, 0.015, 0.01)
		tick.mesh = tk
		tick.position = Vector3(0.045, ty, 0.03)
		tick.material_override = tick_mat
		g.add_child(tick)
		var num := Label3D.new()
		num.text = str(int(tv))
		num.font_size = 16
		num.pixel_size = 0.004
		num.position = Vector3(0.13, ty, 0.03)
		num.modulate = Color("#334155")
		g.add_child(num)
	# 数字读数：管下方大字，实时温度（set_ac 每帧更新）
	thermo_label = Label3D.new()
	thermo_label.text = "--.-℃"
	thermo_label.font_size = 32
	thermo_label.pixel_size = 0.008
	thermo_label.position = Vector3(0.0, -0.68, 0.03)
	thermo_label.modulate = Color("#1e293b")
	g.add_child(thermo_label)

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
	# 桌上补光（2026-12-09 教室修复线）：原有三盏全是水平打墙，桌面（朝上）
	# 几乎吃不到直射光。顶上加两盏朝下的宽锥聚光（x=±2.4，天花板下 2.9m），
	# 专照桌面与椅面；锥角 120°、能量 0.9、range 5m、无阴影，墙面只吃到
	# 掠射光、不抬亮。
	# 2026-12-10 任务 3：内景 +0.72m 抬升后灯在世界 y=3.62，没入二层板
	# （底 3.34）被板挡住、桌面吃不到光；降到局部 y=2.45（世界 3.17，
	# 板底之下），仍高于桌面 1.7m、锥角 120° 覆盖桌面，恢复照亮。
	var di := 0
	for lx in [-2.4, 2.4]:
		var sp4 := SpotLight3D.new()
		sp4.name = "FillSpotDown%d" % di
		di += 1
		sp4.position = Vector3(lx, 2.45, 0)
		sp4.rotation = Vector3(-PI / 2, 0, 0)
		sp4.light_color = FILL_COLOR
		sp4.light_energy = 0.9
		sp4.spot_angle = 120.0
		sp4.spot_range = 5.0
		sp4.spot_attenuation = 1.0
		sp4.shadow_enabled = false
		add_child(sp4)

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
	# 墙面温度计（东墙，与 GLB 版同一套组件；回退分支才走这里）
	_add_thermometer(Vector3(W / 2 - 0.10, 1.9, 0.5), Vector3(-1, 0, 0))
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
		# 填充柱本地坐标：从管底往上长（管底 THERMO_TUBE_BOTTOM，满高
		# THERMO_FILL_FULL_H）；旧版的世界坐标式 1.35+0.55*frac 已作废。
		thermo_fill.position.y = THERMO_TUBE_BOTTOM + THERMO_FILL_FULL_H * frac * 0.5
		var m2: StandardMaterial3D = thermo_fill.material_override
		var col := Color("#3b82c4") if temp_c < 24.0 else (Color("#e2574c") if temp_c > 28.0 else Color("#2fbf71"))
		m2.albedo_color = col
		m2.emission = col
	if thermo_label != null:
		thermo_label.text = "%.1f℃" % temp_c
	# GLB 模式下程序化气流板不存在（_build 已整体换成 GLB），判空避免报错
	if cool_fx != null:
		cool_fx.visible = on
	if warm_fx != null:
		warm_fx.visible = (not on) and temp_c > 26.3
