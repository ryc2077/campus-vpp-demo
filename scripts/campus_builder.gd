class_name CampusBuilder
extends Node3D
## 校园 3D 建模：按 campus.json 的平面坐标与尺寸程序化搭建。
## 配色按航拍图：米色教学楼、红艺体馆、绿草地、红跑道、蓝灰配电。
## 坐标：米制，x 向东、z 向南（与原 Three.js Demo 同一套平面坐标）。
## （GlbLoader 用 preload 而不用全局 class_name：新文件进不了本地陈旧的
##  .godot 类缓存，headless 报未声明；见 ui_controller.gd 的 UITokens 注释。）
const GlbLoader = preload("res://scripts/glb_loader.gd")

var campus: Dictionary = {}
var hosts: Dictionary = {} # id -> Node3D（剖切时隐藏的宿主楼体）
var host_bodies: Dictionary = {} # id -> StaticBody3D（隐藏宿主时同步禁用，避免隐藏的楼还挡标签射线）
var pv_arrays: Dictionary = {} # id -> Node3D（屋顶光伏阵列）
var window_mats: Array[StandardMaterial3D] = []
var tree_canopies: Array[Node3D] = []
var storage_shell: Array[MeshInstance3D] = []
var storage_rack_bars: Array[MeshInstance3D] = []
var storage_rack_tracks: Array[MeshInstance3D] = [] # SOC 条底槽：固定不动的深色轨道，填充条左锚定在槽内伸缩
var storage_rack_bar_cx: Array[float] = [] # 填充条左锚定的基准中心 X（GLB 模式 −2.4/−0.8/0.8，回退时随 _move_soc_bars_to_proc 改写）
var car_fills: Array[Dictionary] = [] # {fill: MeshInstance3D, base_soc, v2g, cx, full_w}
var storage_group: Node3D
var storage_soc_group: Node3D # SOC 条组：GLB 成功时 storage_group 隐藏，条子留在组外才可见
var storage_glb_active := false # storage.glb 已接管储能站时，程序化储能组保持隐藏
var storage_glb_shell_mats: Array[StandardMaterial3D] = [] # GLB 壳/顶材质（外壳开关控制用，[0]=壳 [1]=顶）
var storage_glb_shell_base_alpha: Array[float] = [] # 开关关时恢复的原始 alpha
var storage_glb_shell_base_transp: Array[int] = [] # 开关关时恢复的原始透明模式
var storage_glb_shell_base_depth: Array[int] = [] # 开关关时恢复的原始深度模式
var transformer_group: Node3D
var charge_group: Node3D
var charge_glb_active := false # charge.glb 已接管充电区时，程序化充电组保持隐藏
var overview_glb_active := false # overview.glb 已接管总览时，程序化宿主保持隐藏
var overview_glb_root: Node = null # overview-v6h.glb 根节点（地下模式地面隐藏用）
# 地表淡化（地下模式）：0=正常，1=全淡（alpha→原始值×0.08，地面大 slab 直接隐藏）。
var _fade := 0.0
var _fade_mats: Array[StandardMaterial3D] = [] # 淡化收集的去重材质
var _fade_orig: Dictionary = {} # instance_id -> [transparency, albedo_a, depth_draw_mode]
var _ground_node: Node3D = null # 当前生效的地面大 slab（GLB 时为 s3_ground，回退时为程序化地面）
# 烘焙光照接线（2026-12-05 烘焙轮）：JPG 光 ×0.5，须补 ×2.0 增益。
const BAKE_GAIN := 2.0 # 烤图是光 ×0.5（EXR 均值约 0.42–0.49 的一半），接线须补 ×2.0 才回到真光照
# 接线防线阈值（2026-12-05 噪点修复线，按旧烤 GLB 实测标定）：
# 三角 UV 面积总量 <0.005 即塌陷（旧烤墙面全 ≤0.0002、唯一非平铺真岛面
# S3_GroundFar 为 0.0275，0.005 夹在中间）；活三角占比 <0.5 即退化面占优；
# UV 跨度 >1.05 即平铺 UV（wing_wall 总量 8999、Tree Bark 跨度超 [0,1]），
# 不是图集岛面。三角面积 ≤1e-6 视为退化三角。
const BAKE_UV2_AREA_MIN := 0.005
const BAKE_UV2_LIVE_FRAC_MIN := 0.5
const BAKE_UV2_TRI_EPS := 0.000001
const BAKE_UV2_SPAN_MAX := 1.05
# 名字门排除表（小写子串匹配）：树/草/灌木/背景一律不接，不管 UV2 长什么样。
# 节点名主网：s3t_tree1–4（511 节点）、v5_grass*、v6c_shrub_*/gatebush_*/hedge_*、
# v6e_background；材质名第二道网：叶/树皮/树干材质。
const BAKE_EXCLUDE_NAME_SUBS := ["tree", "grass", "shrub", "bush", "hedge", "background"]
const BAKE_EXCLUDE_MAT_SUBS := ["leaf", "bark", "trunk"]
var _bake_mats: Array[StandardMaterial3D] = [] # 接线复制出的 dup 材质（每烤过材质一个，原材质一律不动）
var _bake_base_albedo: Array[Color] = [] # 与 _bake_mats 平行的原始 albedo（含 alpha），set_bake_light 由此重算
var _bake_factor := 1.0 # 当前烘焙光因子（weather 每帧算出，main.gd 经 set_bake_light 传入）
var _proc_overview_nodes: Array[Node] = [] # 程序化总览件（地面/道路/操场/池塘/树/旗门），overview.glb 成功后隐藏

func build(data: Dictionary) -> void:
	campus = data
	_build_ground()
	_build_roads()
	for b in campus["buildings"]:
		_build_building(b)
	_build_playground()
	_build_pond()
	_build_storage()
	_build_charge()
	_build_transformer()
	_build_trees()
	_build_flag_and_gate()
	_load_scene_glbs()

func _mat(color: Color, rough: float = 0.85, metal: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metal
	return m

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

func _build_ground() -> void:
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(float(campus["ground"]["size"]), float(campus["ground"]["size"]))
	ground.mesh = pm
	ground.material_override = _mat(DataLoader.color_from_hex(campus["ground"]["color"]))
	add_child(ground)
	_proc_overview_nodes.append(ground)
	# 中央广场（浅灰）
	_proc_overview_nodes.append(_box(self, Vector3(0, 0.03, 55), Vector3(88, 0.06, 36), _mat(Color("#d7dee3"))))

func _build_roads() -> void:
	var road_mat := _mat(DataLoader.color_from_hex(campus["ground"]["road_color"]))
	_proc_overview_nodes.append(_box(self, Vector3(-165, 0.05, -29), Vector3(10, 0.1, 222), road_mat)) # 西路（x=-165，z -140..82）
	_proc_overview_nodes.append(_box(self, Vector3(165, 0.05, -29), Vector3(10, 0.1, 222), road_mat)) # 东路（x=165，z -140..82）
	_proc_overview_nodes.append(_box(self, Vector3(0, 0.05, -140), Vector3(340, 0.1, 10), road_mat)) # 北路（z=-140）
	_proc_overview_nodes.append(_box(self, Vector3(0, 0.05, 82), Vector3(340, 0.1, 10), road_mat)) # 南路（z=82）

func _build_building(b: Dictionary) -> void:
	var pos: Array = b["pos"]
	var size: Array = b["size"]
	var w: float = size[0]
	var d: float = size[1]
	var h: float = b["height"]
	var g := Node3D.new()
	g.name = String(b["id"])
	g.position = Vector3(pos[0], 0, pos[1])
	add_child(g)
	hosts[String(b["id"])] = g
	var wall := _mat(DataLoader.color_from_hex(b["color"]))
	_box(g, Vector3(0, h / 2.0, 0), Vector3(w, h, d), wall)
	# 碰撞体：标签深度遮挡射线用；隐藏宿主时由 set_host_visible() 同步禁用
	var body := StaticBody3D.new()
	body.name = "body"
	var shape := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(w, h, d)
	shape.shape = bs
	shape.position = Vector3(0, h / 2.0, 0)
	body.add_child(shape)
	g.add_child(body)
	host_bodies[String(b["id"])] = body
	# 屋顶板（略深一档）
	_box(g, Vector3(0, h + 0.15, 0), Vector3(w + 0.6, 0.3, d + 0.6), _mat(DataLoader.color_from_hex(b["color"]).darkened(0.12)))
	# 窗户带：南立面（+z）每层一排亮窗；北立面少半排
	var win_mat := StandardMaterial3D.new()
	win_mat.albedo_color = Color("#8cc8f0")
	win_mat.emission_enabled = true
	win_mat.emission = Color("#8cc8f0")
	win_mat.emission_energy_multiplier = 0.15
	window_mats.append(win_mat)
	var floors: int = b["floors"]
	var cols: int = max(3, int(w / 4.5))
	var fy := 0
	while fy < floors:
		var wy: float = 2.6 + float(fy) * (h - 3.0) / maxf(1.0, float(floors - 1))
		# 顶层窗顶不得超过墙顶：窗半高 0.7，旧公式顶层 wy = h-0.4、窗顶 h+0.30 埋入屋顶板；
		# 钳制到 h-0.75，顶层窗顶 = h-0.05（留 5cm），只影响顶层，其余楼层不变
		wy = minf(wy, h - 0.75)
		var cx := 0
		while cx < cols:
			var wx: float = -w / 2.0 + 2.2 + float(cx) * (w - 4.4) / maxf(1.0, float(cols - 1))
			_box(g, Vector3(wx, wy, d / 2.0 + 0.06), Vector3(1.9, 1.4, 0.12), win_mat)
			cx += 1
		fy += 1
	# 楼名牌：南立面顶部横牌（深色底 + 白字用 Label3D 由 labels.gd 另行处理，这里只留牌体）
	_box(g, Vector3(0, h - 1.2, d / 2.0 + 0.12), Vector3(minf(w * 0.6, 14.0), 1.6, 0.15), _mat(Color("#17557f")))
	if bool(b.get("pv", false)):
		_build_pv_array(g, w, d, h, String(b["id"]))

func _build_pv_array(host: Node3D, w: float, d: float, h: float, bid: String) -> void:
	var arr := Node3D.new()
	arr.name = "pvArray"
	host.add_child(arr)
	pv_arrays[bid] = arr
	var panel_mat := _mat(Color("#1d4e89"), 0.35, 0.55)
	var frame_mat := _mat(Color("#c8d2dc"), 0.5, 0.3)
	var rows := 2
	var cols := 4
	var r := 0
	while r < rows:
		var c := 0
		while c < cols:
			var px := -w * 0.28 + c * w * 0.19
			var pz := -d * 0.22 + r * d * 0.44
			_box(arr, Vector3(px, h + 0.75, pz), Vector3(w * 0.16, 0.18, d * 0.32), panel_mat)
			_box(arr, Vector3(px, h + 0.55, pz), Vector3(0.3, 0.5, 0.3), frame_mat)
			c += 1
		r += 1

func _build_playground() -> void:
	var pg: Dictionary = campus["playground"]
	var pos: Array = pg["pos"]
	var g := Node3D.new()
	g.name = "playground"
	g.position = Vector3(pos[0], 0, pos[1])
	add_child(g)
	_proc_overview_nodes.append(g)
	var track_mat := _mat(DataLoader.color_from_hex(campus["ground"]["track_color"]))
	var field_mat := _mat(DataLoader.color_from_hex(campus["ground"]["field_color"]))
	# 跑道：扁圆柱；内场：略小的绿扁圆柱
	_cyl(g, Vector3(0, 0.06, 0), float(pg["rx"]), float(pg["rx"]), 0.12, track_mat, 40)
	_cyl(g, Vector3(0, 0.10, 0), float(pg["rx"]) * 0.78, float(pg["rx"]) * 0.78, 0.12, field_mat, 40)
	g.scale.z = float(pg["rz"]) / float(pg["rx"])
	# 足球门
	_box(g, Vector3(-18, 0.6, 0), Vector3(0.25, 1.2, 7), _mat(Color.WHITE))
	_box(g, Vector3(18, 0.6, 0), Vector3(0.25, 1.2, 7), _mat(Color.WHITE))

func _build_pond() -> void:
	var pd: Dictionary = campus["pond"]
	var pos: Array = pd["pos"]
	var g := Node3D.new()
	g.name = "pond"
	g.position = Vector3(pos[0], 0, pos[1])
	add_child(g)
	_proc_overview_nodes.append(g)
	_cyl(g, Vector3(0, 0.05, 0), float(pd["rx"]), float(pd["rx"]), 0.1, _mat(Color("#8a9a6b")), 32)
	_cyl(g, Vector3(0, 0.1, 0), float(pd["rx"]) * 0.9, float(pd["rx"]) * 0.9, 0.12, _mat(Color("#9fd8d0"), 0.15, 0.1), 32)
	g.scale.z = float(pd["rz"]) / float(pd["rx"])

func _build_storage() -> void:
	var st: Dictionary = campus["storage"]
	var pos: Array = st["pos"]
	storage_group = Node3D.new()
	storage_group.name = "storageGroup"
	storage_group.position = Vector3(pos[0], 0, pos[1])
	add_child(storage_group)
	var st_body := StaticBody3D.new()
	var st_shape := CollisionShape3D.new()
	var st_bs := BoxShape3D.new()
	st_bs.size = Vector3(10, 5.5, 6)
	st_shape.shape = st_bs
	st_shape.position = Vector3(0, 2.75, 0)
	st_body.add_child(st_shape)
	storage_group.add_child(st_body)
	host_bodies["storage"] = st_body
	# 基座
	_box(storage_group, Vector3(0, 0.2, 0), Vector3(10, 0.4, 6), _mat(Color("#37424c")))
	# 柜体外壳（可半透明切换）：壳底 2.60-2.20=0.40 落在基座顶（0.40），旧值 2.85 时壳底 0.65 悬空 0.25；屋顶/状态灯随壳体同降 0.25，相对位置不变
	var shell_mat := StandardMaterial3D.new()
	shell_mat.albedo_color = Color("#059669")
	shell_mat.roughness = 0.45
	shell_mat.metallic = 0.3
	var shell := _box(storage_group, Vector3(0, 2.60, 0), Vector3(8.6, 4.4, 4.0), shell_mat)
	storage_shell.append(shell)
	var roof_mat := StandardMaterial3D.new()
	roof_mat.albedo_color = Color("#37424c")
	roof_mat.roughness = 0.6
	var roof := _box(storage_group, Vector3(0, 4.95, 0), Vector3(9.2, 0.35, 4.6), roof_mat)
	storage_shell.append(roof)
	# 内部电池簇：3 组机架 + SOC 条
	# SOC 条单独成组（与 storage_group 同原点 (108,0,38)）：storage.glb 加载成功时
	# storage_group 整体隐藏，条子留在组外才可见。条子位置按 GLB 实测对齐
	# （storage.glb）：3 台电池柜局部中心 X −2.4/−0.8/0.8、柜顶 2.55、前脸 Z 0.5；
	# 填充条宽 1.1（柜宽 1.3，左右各留 0.1）、中心 Z 0.65（厚 0.15，背面 0.575，
	# 距门板前脸 0.545 留 0.03，不埋进柜体）、Y 2.2（顶 2.375 < 柜顶 2.55，不悬空）。
	# 每台柜门上另有一条固定底槽（1.24×0.47×0.10，深色 #1f2937，Z 0.60）：
	# 填充条左锚定在槽内按 SOC 伸缩（main.gd _update_visuals），空槽部分可见，
	# 肉眼才能读出“条 + 填充比例”；旧版只有居中缩放的实心块，看着像贴片。
	# GLB 加载失败走回退时，_load_scene_glbs() 把条子与底槽移回程序化机架位置。
	var soc_group := Node3D.new()
	soc_group.name = "storageSocGroup"
	soc_group.position = Vector3(pos[0], 0, pos[1])
	add_child(soc_group)
	storage_soc_group = soc_group
	var i := 0
	while i < 3:
		var x := -2.6 + i * 2.6
		_box(storage_group, Vector3(x, 2.2, -0.6), Vector3(2.2, 3.6, 0.7), _mat(Color("#2b3a46"), 0.5, 0.4))
		# 底槽：固定不动（Z 0.60，厚 0.10，背面 0.55 距门板前脸 0.545 留 0.005，
		# 前面 0.65；填充条前面 0.725，比槽面凸出 0.075，无共面、不 z-fight）
		var track := _box(soc_group, Vector3(-2.4 + i * 1.6, 2.2, 0.60), Vector3(1.24, 0.47, 0.10), _mat(Color("#1f2937"), 0.6, 0.0))
		storage_rack_tracks.append(track)
		var bar_mat := StandardMaterial3D.new()
		bar_mat.albedo_color = Color("#34d399")
		bar_mat.emission_enabled = true
		bar_mat.emission = Color("#34d399")
		bar_mat.emission_energy_multiplier = 0.6
		var bar := _box(soc_group, Vector3(-2.4 + i * 1.6, 2.2, 0.65), Vector3(1.1, 0.35, 0.15), bar_mat)
		storage_rack_bars.append(bar)
		storage_rack_bar_cx.append(-2.4 + i * 1.6)
		# 风扇（2026-12-04 v6h-fix2-1：旧款 r0.55 立盘竖在柜前上方 y4.3，
		# 13 图三台柜顶各飘一块浅盘；改平放贴柜顶：盘 r0.30、高 0.15，
		# 中心 y = 4.0 + 0.075 + 0.005 = 4.08（盘底 4.005，柜顶 4.0 上
		# 0.005m）、Z −0.6（柜顶中心），X ±0.30 / Z ±0.30 均在柜顶
		#（X ±1.1、Z −0.95–−0.25）内，不伸出柜面）
		_cyl(storage_group, Vector3(x, 4.08, -0.6), 0.3, 0.3, 0.15, _mat(Color("#d7dde3"), 0.4, 0.5), 12)
		i += 1
	# PCS 柜：柜底 2.0-1.6=0.40 落在基座顶（0.40），旧值 1.6 时柜底 0.0 埋入基座 0.40
	_box(storage_group, Vector3(4.6, 2.0, -1.2), Vector3(1.6, 3.2, 1.4), _mat(Color("#5b7186"), 0.45, 0.4))
	# 状态灯
	var dot_mat := StandardMaterial3D.new()
	dot_mat.albedo_color = Color("#38f27a")
	dot_mat.emission_enabled = true
	dot_mat.emission = Color("#38f27a")
	dot_mat.emission_energy_multiplier = 1.5
	_box(storage_group, Vector3(0, 5.20, 1.6), Vector3(0.4, 0.4, 0.4), dot_mat)

func _build_charge() -> void:
	var ch: Dictionary = campus["charge"]
	var pos: Array = ch["pos"]
	var g := Node3D.new()
	g.name = "chargeGroup"
	g.position = Vector3(pos[0], 0, pos[1])
	add_child(g)
	charge_group = g
	_box(g, Vector3(0, 0.05, 0), Vector3(30, 0.1, 18), _mat(Color("#3a4550")))
	var cars: Array = ch["cars"]
	var i := 0
	while i < cars.size():
		var car: Dictionary = cars[i]
		var cx := -9.0 + i * 9.0
		# 充电桩
		_box(g, Vector3(cx, 1.0, -6.5), Vector3(0.9, 2.0, 0.8), _mat(Color("#0f8a7d")))
		# 车身：车身底 0.60-0.50=0.10 落在地面垫顶（0.10），旧值 0.85 时底 0.35 悬空 0.25；车舱/SOC 条随车身同降 0.25，相对位置不变
		_box(g, Vector3(cx, 0.60, 0), Vector3(3.9, 1.0, 1.8), _mat(DataLoader.color_from_hex(car["color"]), 0.35, 0.4))
		_box(g, Vector3(cx - 0.2, 1.40, 0), Vector3(2.0, 0.7, 1.6), _mat(DataLoader.color_from_hex(car["color"]).darkened(0.15), 0.35, 0.4))
		# 车轮：圆柱横置（轴沿 z），轮底 = 0.45-0.35 = 0.10 落在地面垫顶
		var wheel_mat := _mat(Color("#1c2126"), 0.6, 0.2)
		for wx_off in [-1.2, 1.2]:
			for wz_off in [-0.95, 0.95]:
				_cyl(g, Vector3(cx + wx_off, 0.45, wz_off), 0.35, 0.35, 0.25, wheel_mat, 16).rotation_degrees.x = 90
		# 车顶 SOC 条（缩放 x 反映 SOC）：条底 1.84-0.09=1.75 贴合车舱顶（1.75），旧值 1.90 时条底 1.81 悬空 0.06
		# 2026-12-04 v6h-fix2-2：条子由 3.4m 缩到 1.1m，中心落在车舱顶中点
		#（cx-0.2，车舱 2.0m 顶段 cx-1.2–cx+0.8），条子跨度 cx-0.75–cx+0.35
		# 全在平顶上，不再向前后悬空伸出；y=1.84 不动（S4 回退口径）。
		var fill_mat := StandardMaterial3D.new()
		fill_mat.albedo_color = Color("#2fbf71")
		fill_mat.emission_enabled = true
		fill_mat.emission = Color("#2fbf71")
		fill_mat.emission_energy_multiplier = 0.8
		var fill := _box(g, Vector3(cx - 0.2, 1.84, 0), Vector3(1.1, 0.18, 0.3), fill_mat)
		fill.scale.x = float(car["base_soc"])
		fill.position.x = (cx - 0.2) - 1.1 * (1.0 - float(car["base_soc"])) / 2.0
		car_fills.append({"fill": fill, "base_soc": float(car["base_soc"]), "v2g": bool(car.get("v2g", false)), "cx": cx - 0.2, "full_w": 1.1})
		i += 1

func _build_transformer() -> void:
	var tf: Dictionary = campus["transformer"]
	var pos: Array = tf["pos"]
	transformer_group = Node3D.new()
	transformer_group.name = "transformerGroup"
	transformer_group.position = Vector3(pos[0], 0, pos[1])
	add_child(transformer_group)
	var tf_body := StaticBody3D.new()
	var tf_shape := CollisionShape3D.new()
	var tf_bs := BoxShape3D.new()
	tf_bs.size = Vector3(6.5, 4.5, 4.5)
	tf_shape.shape = tf_bs
	tf_shape.position = Vector3(0, 2.25, 0)
	tf_body.add_child(tf_shape)
	transformer_group.add_child(tf_body)
	host_bodies["transformer"] = tf_body
	_box(transformer_group, Vector3(0, 0.2, 0), Vector3(6.5, 0.4, 4.5), _mat(Color("#37424c")))
	_box(transformer_group, Vector3(0, 2.0, 0), Vector3(5.6, 3.4, 3.6), _mat(Color("#7d8fa0"), 0.45, 0.55))
	# 绝缘子
	var j := 0
	while j < 3:
		_cyl(transformer_group, Vector3(-1.8 + j * 1.8, 4.3, 0), 0.28, 0.35, 1.2, _mat(Color("#d7dde3"), 0.4, 0.2), 10)
		j += 1

func _build_trees() -> void:
	# v6h 新布局点位：沿校园外围（北/西/东/南四边，路外侧）+ 池塘边 1 棵，
	# 均避开四条路（x=±165、z=-140/82）与全部楼体、操场、池塘水面。
	var spots: Array = [
		[-195, -195], [-100, -195], [0, -195], [100, -195], [195, -195],
		[-195, -60], [-195, 40], [-195, 130], [195, -60], [195, 30], [195, 130],
		[-80, 130], [80, 130], [104, 72],
	]
	for s in spots:
		var t := Node3D.new()
		t.position = Vector3(s[0], 0, s[1])
		add_child(t)
		_proc_overview_nodes.append(t)
		_cyl(t, Vector3(0, 1.0, 0), 0.28, 0.35, 2.0, _mat(Color("#7a5a38")), 8)
		var canopy := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 2.0
		sm.height = 3.6
		canopy.mesh = sm
		canopy.position = Vector3(0, 3.6, 0)
		canopy.material_override = _mat(Color("#3e8e4f"))
		t.add_child(canopy)
		tree_canopies.append(t)

func _build_flag_and_gate() -> void:
	# 旗杆 + 旗（广场中央）
	_cyl(self, Vector3(0, 6.0, 55), 0.12, 0.15, 12.0, _mat(Color("#c8d2dc"), 0.4, 0.6), 10)
	var flag := _box(self, Vector3(1.6, 10.6, 55), Vector3(3.0, 1.8, 0.08), _mat(Color("#de2910")))
	flag.name = "flag"
	_proc_overview_nodes.append(flag)
	# 南门：门柱 + 横梁（校门原位置，近景组常驻）
	var gate := Node3D.new()
	gate.name = "gateGroup"
	gate.position = Vector3(0, 0, 71)
	add_child(gate)
	_proc_overview_nodes.append(gate)
	_box(gate, Vector3(-7, 3.0, 0), Vector3(1.2, 6.0, 1.2), _mat(Color("#17557f")))
	_box(gate, Vector3(7, 3.0, 0), Vector3(1.2, 6.0, 1.2), _mat(Color("#17557f")))
	_box(gate, Vector3(0, 6.2, 0), Vector3(15.2, 1.0, 1.0), _mat(Color("#17557f")))
	_box(gate, Vector3(0, 5.4, 0), Vector3(10.0, 0.7, 0.2), _mat(Color("#f3e9d2")))

func set_shell_translucent(open: bool) -> void:
	# GLB 已接管：改 GLB 壳/顶材质——程序化组已隐藏，改它无可见效果。
	# 开：与程序化路同款半透明（alpha 0.22）；关：不透明（alpha 1.0、透明关、
	# 深度不透明），与程序化路一致。注意 GLB 壳原生 alpha 就是 0.35 半透明，
	# 所以“关”不能恢复原始值——恢复 0.35 等于开关失灵（面板写“关”、盒子
	# 仍半透明，run 45219977015 的 02-storage.png 正是此状）；原始值只作
	# 记录（storage_glb_shell_base_*），不再作为关态。
	if not storage_glb_shell_mats.is_empty():
		for i in range(storage_glb_shell_mats.size()):
			var mat: StandardMaterial3D = storage_glb_shell_mats[i]
			if open:
				mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				mat.albedo_color.a = 0.22
				mat.depth_draw_mode = 2 # BaseMaterial3D.DEPTH_DRAW_DISABLED
			else:
				mat.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
				mat.albedo_color.a = 1.0
				mat.depth_draw_mode = 0 # BaseMaterial3D.DEPTH_DRAW_OPAQUE
		return
	for m in storage_shell:
		var mat: StandardMaterial3D = m.material_override as StandardMaterial3D
		if mat == null:
			continue
		if open:
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.albedo_color.a = 0.22
			mat.depth_draw_mode = 2 # BaseMaterial3D.DEPTH_DRAW_DISABLED
		else:
			mat.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
			mat.albedo_color.a = 1.0
			mat.depth_draw_mode = 0 # BaseMaterial3D.DEPTH_DRAW_OPAQUE

## 收集 GLB 储能壳/顶的材质：节点名 Storage_Shell_ASSEMBLY_ADDED /
## Storage_Roof_ASSEMBLY_ADDED（storage.glb 实测）；导入的 glTF 材质在 mesh 表面
## 上（不在 material_override 上），用 get_active_material(0) 取；并记下原始
## alpha/透明/深度模式，开关关时原样恢复。先壳后顶，顺序固定（[0]=壳，[1]=顶）。
func _collect_glb_shell_mats(root: Node) -> void:
	_collect_glb_shell_named(root, "Storage_Shell")
	_collect_glb_shell_named(root, "Storage_Roof")
	if storage_glb_shell_mats.is_empty():
		push_warning("[CampusBuilder] storage.glb 里没找到 Storage_Shell/Storage_Roof 材质节点，外壳开关将无可见效果")

func _collect_glb_shell_named(root: Node, prefix: String) -> void:
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D and n.name.begins_with(prefix):
			var mat := (n as MeshInstance3D).get_active_material(0) as StandardMaterial3D
			if mat != null:
				storage_glb_shell_mats.append(mat)
				storage_glb_shell_base_alpha.append(mat.albedo_color.a)
				storage_glb_shell_base_transp.append(mat.transparency)
				storage_glb_shell_base_depth.append(mat.depth_draw_mode)
		for ch in n.get_children():
			stack.append(ch)

## GLB 加载失败回退：SOC 条与底槽移回程序化机架位置（x −2.6/0/+2.6，条宽 2.0、
## 槽宽 2.14，条 z −0.2、槽 z −0.22，条前面 −0.125 比槽面 −0.17 凸出 0.045），
## 否则条子会悬在机架前方空中；基准中心 storage_rack_bar_cx 同步改写，
## main.gd 的左锚定填充才不会按 GLB 中心错位。
func _move_soc_bars_to_proc() -> void:
	var i := 0
	for bar in storage_rack_bars:
		bar.position = Vector3(-2.6 + i * 2.6, 2.2, -0.2)
		var bm := bar.mesh as BoxMesh
		if bm != null:
			bm.size = Vector3(2.0, 0.35, 0.15)
		if i < storage_rack_bar_cx.size():
			storage_rack_bar_cx[i] = -2.6 + i * 2.6
		i += 1
	var j := 0
	for track in storage_rack_tracks:
		track.position = Vector3(-2.6 + j * 2.6, 2.2, -0.22)
		var tm := track.mesh as BoxMesh
		if tm != null:
			tm.size = Vector3(2.14, 0.47, 0.10)
		j += 1

func set_host_visible(id: String, visible: bool) -> void:
	# overview.glb 已接管时，程序化宿主不恢复可见（否则与 GLB 楼体重叠成双份）；
	# 隐藏方向不受影响（进教室/配电房时仍可调 false）。
	if visible and overview_glb_active and hosts.has(id):
		return
	var g: Node3D = hosts.get(id)
	if g != null:
		g.visible = visible
	var body: StaticBody3D = host_bodies.get(id)
	if body != null:
		body.set_deferred("disabled", not visible)

func set_night_windows(night_f: float) -> void:
	for m in window_mats:
		m.emission_energy_multiplier = 0.15 + night_f * 1.6

## 场景 GLB 接线（BLENDER_MODELS.md §7）：全局坐标场景一律挂 Campus 原点，
## 不移位置、不旋转；加载成功就隐藏对应的程序化模型（不要双份），
## 失败则保留程序化作回退（GlbLoader 已打印警告）。
## 户外变压器组 [140,38] 无 Blender 件（§6 缺口），始终保留程序化。
func _load_scene_glbs() -> void:
	# 总览：地面/道路/操场/池塘/树/旗门 + 全部宿主楼体（含配电房外壳）
	var ov_glb := GlbLoader.attach(self, "overview", "OverviewGLB")
	if ov_glb != null:
		overview_glb_active = true
		overview_glb_root = ov_glb
		for n in _proc_overview_nodes:
			n.visible = false
		for id in hosts.keys():
			set_host_visible(id, false)
		for arr in pv_arrays.values():
			(arr as Node3D).visible = false # 光伏板已由导出线做到 overview-v6h.glb 里，不留程序化阵列重叠
		_apply_baked_light(ov_glb)
		_tint_missing_bark(ov_glb)
		_thin_overview_trees(ov_glb)
	# 草丛拆分（2026-12-05 画质线 fix3）：草单独出 overview-v6h-grass.glb，
	# 与主 GLB 同坐标系、挂同一原点；加载失败时草坪只是变稀疏，不影响主场景
	#（程序化总览里本来就没有草丛回退件，地面仍是程序化草坪底色）。
	var grass_glb := GlbLoader.attach(self, "grass", "OverviewGrassGLB")
	if grass_glb != null:
		_convert_grass_to_multimesh(grass_glb)
	# 储能站（旧全局坐标，Blender 中心 (64,30)；新位 (108,38)：经 (44,0,68)
	# 偏移节点平移 +44/+68；含拼装补的半透明壳体）
	var st_offset := Node3D.new()
	st_offset.name = "StorageGLBOffset"
	st_offset.position = Vector3(44, 0, 68)
	add_child(st_offset)
	var st_glb := GlbLoader.attach(st_offset, "storage", "StorageGLB")
	if st_glb != null and storage_group != null:
		storage_group.visible = false
		storage_glb_active = true
		_collect_glb_shell_mats(st_glb)
	else:
		# GLB 回退：SOC 条移回程序化机架位置，否则条子会悬在机架前方空中。
		_move_soc_bars_to_proc()
	# 光伏屋顶不再单独加载 pv.glb：光伏板已由导出线做到 overview-v6h.glb 里；
	# 程序化阵列在 overview.glb 成功时已随上文隐藏，失败时留作回退。
	# 充电区（全局坐标，Blender 中心 (44,-76)）
	var ch_glb := GlbLoader.attach(self, "charge", "ChargeGLB")
	if ch_glb != null and charge_group != null:
		charge_group.visible = false
		charge_glb_active = true
		_build_charge_glb_soc_bars(ch_glb)

## 草 MultiMesh 化（2026-12-06 瘦身线）：草 GLB 是 12,862 个独立
## MeshInstance3D，总览共约 14,494 个 draw call，PSSM 4 分割等于阴影通道
## 把草再画 4 遍。改成一个 MultiMeshInstance3D（丛数不变，一棵不许少），
## draw call 约 1,650（-89%）；草阴影常驻关闭（草细、影子弱，画面无可见差）。
## 原节点只隐藏不删除：verify phase 17 的草株计数口径（不查 visible）不受影响。
var grass_multimesh: MultiMeshInstance3D = null # 草 MultiMesh 本体（转换成功时）
var grass_count := 0 # MultiMesh 实例数（应等于原草 MeshInstance3D 数，12,862）
var grass_b5_filtered := 0 # B5 滤掉的停车场沥青面草丛数（verify 用：mm = 原草数 − 该数）

func _convert_grass_to_multimesh(grass_root: Node3D) -> void:
	var instances: Array[MeshInstance3D] = []
	_collect_grass_instances(grass_root, instances)
	if instances.is_empty():
		print("[Campus] 草 MultiMesh 化跳过：草根下无草实例")
		return
	# B5（2026-12-10）：充电区停车场沥青面上的草丛须排除——停车场是铺装，
	# 草长在车位内/压路缘线是布放错误。按全局 (x,z) 过滤停车场矩形
	# x[30,62]、z[64,88]（充电区 target_box x[24,64]、z[56,96] 内收，
	# 盖住篷下车位与行车道，留出四周草坪边缘）。被滤的不进 MultiMesh，
	# 但原 MeshInstance3D 也要一并隐藏 + 关阴影（否则仍以单节点渲染在沥青面上）。
	var all_instances: Array[MeshInstance3D] = instances.duplicate()
	var kept: Array[MeshInstance3D] = []
	var dropped := 0
	for inst in instances:
		var gp: Vector3 = inst.global_position
		if gp.x >= 30.0 and gp.x <= 62.0 and gp.z >= 64.0 and gp.z <= 88.0:
			dropped += 1
			continue
		kept.append(inst)
	grass_b5_filtered = dropped
	if dropped > 0:
		print("[Campus] 草 MultiMesh 化：停车场沥青面滤掉 %d 丛" % dropped)
	instances = kept
	if instances.is_empty():
		print("[Campus] 草 MultiMesh 化跳过：过滤后无草实例")
		return
	var mesh := instances[0].mesh
	if mesh == null:
		print("[Campus] 草 MultiMesh 化跳过：草 mesh 为空")
		return
	for inst in instances:
		if inst.mesh != mesh:
			print("[Campus] 草 MultiMesh 化跳过：草 mesh 不唯一（", inst.name, "）")
			return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = instances.size()
	var inv := grass_root.global_transform.affine_inverse()
	for i in instances.size():
		mm.set_instance_transform(i, inv * instances[i].global_transform)
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "OverviewGrassMultiMesh"
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	grass_root.add_child(mmi)
	# 原节点全部隐藏 + 关阴影（含 B5 滤掉的——它们不进 MultiMesh，但不藏
	# 起来仍以单节点渲染在沥青面上；verify 查的就是全部原节点）。
	for inst in all_instances:
		inst.visible = false
		inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	grass_multimesh = mmi
	grass_count = instances.size()
	print("[Campus] 草 MultiMesh 化：", grass_count, " 丛（原 ", all_instances.size(), " 个 MeshInstance3D 已隐藏，草阴影已关）")

func _collect_grass_instances(node: Node, out: Array[MeshInstance3D]) -> void:
	for child in node.get_children():
		var mi := child as MeshInstance3D
		if mi != null:
			# 与 verify phase 17 同口径：名字 v5_grass 开头，或 mesh 名为 High Grass。
			if mi.name.begins_with("v5_grass") or (mi.mesh != null and mi.mesh.resource_name == "High Grass"):
				out.append(mi)
		_collect_grass_instances(child, out)

## 树皮补色（2026-12-05 噪点修复线跟进）：Material.001 是 291 处树干/树枝
## 的树皮材质，.blend 里它的 Base Color 连着 bark003-color.jpg，但那张图
## 没打包进 .blend（绝对路径），Actions runner 上导出时找不到 → GLB 里该
## 材质既无贴图也无 baseColorFactor，Godot 按默认白色渲染，整片树成了白
## 色光秃枝干（Blender 里是灰褐树皮，bark003 均值约 0.475）。接线不碰树，
## 所以防线修不了它；这里运行时补色：只有无贴图的 Material.001 才染成
## 树皮均值色，有贴图的新 GLB 不动（治标；治本是把图打包进 .blend 重导出）。
## 只染原材质（树不在接线集里，不产生 dup，不干扰 _bake_mats）。
func _tint_missing_bark(overview_root: Node) -> void:
	var done := {}
	var stack: Array[Node] = [overview_root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		var mi := n as MeshInstance3D
		if mi != null and mi.mesh != null:
			for s in range(mi.mesh.get_surface_count()):
				var mat := mi.get_active_material(s) as StandardMaterial3D
				if mat == null or mat.resource_name != "Material.001":
					continue
				if mat.albedo_texture != null:
					continue # 新 GLB 带树皮贴图了，不用补
				var mid := mat.get_instance_id()
				if done.has(mid):
					continue
				done[mid] = true
				mat.albedo_color = Color(0.475, 0.472, 0.475, mat.albedo_color.a)
		for ch in n.get_children():
			stack.append(ch)
	if not done.is_empty():
		print("[CampusBuilder] 树皮补色：Material.001（无贴图）%d 个材质染成 bark003 均值色" % done.size())

## 树疏伐（2026-12-10 fix2-7）：总览 GLB 里 511 棵树，中位间距 4.16m、
## <3m 占比 37%，冠重叠成团；verify phase 17 要求中位 ≥5.0m、<3m ≤25%。
## 删树不改 GLB：运行时按 data/tree_thin.json 的预计算清单（贪心疏伐，
## 每次删最近邻最小的那棵；64 棵 → 447 棵、中位 5.31m、<3m 17.0%），
## 在总览 GLB 接管后按名 queue_free。O(n) 瞬时，不用运行时贪心
## （O(k·n²) GDScript 太慢）。verify 从 GLB 节点数，不查 visible，
## 所以必须真正删节点，隐藏无效。被删的多为外围林带与同坐标重叠树，
## 叶材质是共享的，不影响叶材质检查与草计数。
func _thin_overview_trees(overview_root: Node) -> void:
	var f := FileAccess.open("res://data/tree_thin.json", FileAccess.READ)
	if f == null:
		print("[CampusBuilder] 疏伐清单缺失，跳过")
		return
	var data: Dictionary = JSON.parse_string(f.get_as_text())
	f.close()
	var removed: Array = data.get("removed", [])
	var n := 0
	for nm in removed:
		var name := String(nm)
		var node: Node = overview_root.find_child(name, true, false)
		if node == null and name.contains("."):
			# GLB 导入器把节点名里的 "." 改成 "_"（如 s3t_tree1_025.013 →
			# s3t_tree1_025_013），原名查不到；13 个带点名即因此漏删。
			node = overview_root.find_child(name.replace(".", "_"), true, false)
		if node != null:
			node.queue_free()
			n += 1
	print("[CampusBuilder] 树疏伐：删 %d/%d 棵" % [n, removed.size()])

## 烘焙光照接线（2026-12-05 噪点修复线）：把烤图以 detail 贴图 ×UV2 乘到
## 真正烤过的表面上。每个烤过的材质只复制一次（dup），只对烤过的表面调
## set_surface_override_material(s, dup)，没烤过的面继续用原材质、不受影响。
## detail 相乘 + unshaded：烤图即光照本身，unshaded 让它成为唯一光项，
## 不再叠加太阳/天光（否则烤光与实时光双份）。
## 防线（2026-12-05 噪点诊断报告：旧接线只认“有非空 TEXCOORD_1”，把塌陷
## UV2 当真 UV 用，立面逐三角黑白噪点、白秃树即由此来）：
## 1. UV 门：三角 UV 面积总量 ≥ BAKE_UV2_AREA_MIN、活三角占比 ≥ 0.5、
##    UV 跨度 ≤ 1.05（图集内）三条全过才接；塌陷的 BakeUV 与平铺 UV 一律
##    跳过、保留原材质。建筑走 TEXCOORD_1；地面只有一层 UV（平面 0–1，
##    面积 2.0），走 TEXCOORD_0 且不查活三角占比（地面是盒子，只有上下
##    两面 4/12 个三角是活的）。
## 2. 名字门：树/草/灌木/背景一律不接（节点名或材质名命中排除表就跳过），
##    不管 UV2 长什么样——树本来就不在烤集里，它的 BakeUV 是 blen3d 遗留旧层。
## 3. 地面分流：地面（S3_Ground / s3_ground）只用 campus_ground_2048.jpg，
##    以 TEXCOORD_0 采样（detail_uv_layer = DETAIL_UV_1）；该文件不存在时
##    地面不接线，绝不回退到建筑图。注意 "background" 含 "ground" 子串，
##    排除检查必须先于地面判定（v6e_background 是背景平面，不接）。
## 4. 面数/材质数不写死：旧烤 GLB 上门算结果是建筑 0 面 / 地面 0 面（旧烤里
##    s3_ground 没有 UV2、地面分支走不通，唯一过门的 S3_GroundFar 是背景平面），
##    这是正确的 fail-closed，不是回归；新烤 GLB 落地后 CI 日志里的实测数才是
##    新基线，见 verify 探针。
static func _uv_stats(arrs: Array, uv_layer: int = Mesh.ARRAY_TEX_UV2) -> Dictionary:
	# 三角 UV 面积统计（接线防线与 verify 探针共用同一口径，免得两边漂移）。
	# 无索引时按顺序每 3 个顶点一组；退化三角（面积 ≤ BAKE_UV2_TRI_EPS）不计入 live。
	# uv_layer 默认 TEXCOORD_1（建筑）；地面只有一层 UV（平面 0–1），走
	# TEXCOORD_0（见 _apply_baked_light 地面分支）。
	var out := {"has_uv": false, "tri_count": 0, "live_count": 0, "total_area": 0.0, "u_span": 0.0, "v_span": 0.0}
	var uv2_var: Variant = arrs[uv_layer]
	if uv2_var == null:
		return out
	var uv2: PackedVector2Array = uv2_var
	if uv2.is_empty():
		return out
	out["has_uv"] = true
	var umin := INF
	var umax := -INF
	var vmin := INF
	var vmax := -INF
	for p in uv2:
		umin = minf(umin, p.x)
		umax = maxf(umax, p.x)
		vmin = minf(vmin, p.y)
		vmax = maxf(vmax, p.y)
	out["u_span"] = umax - umin
	out["v_span"] = vmax - vmin
	var idx_var: Variant = arrs[Mesh.ARRAY_INDEX]
	var tris := 0
	var live := 0
	var total := 0.0
	if idx_var != null:
		var idx: PackedInt32Array = idx_var
		var t := 0
		while t + 2 < idx.size():
			var a: Vector2 = uv2[idx[t]]
			var b: Vector2 = uv2[idx[t + 1]]
			var c: Vector2 = uv2[idx[t + 2]]
			var area := absf((b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)) * 0.5
			total += area
			tris += 1
			if area > BAKE_UV2_TRI_EPS:
				live += 1
			t += 3
	else:
		var t := 0
		while t + 2 < uv2.size():
			var a: Vector2 = uv2[t]
			var b: Vector2 = uv2[t + 1]
			var c: Vector2 = uv2[t + 2]
			var area := absf((b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)) * 0.5
			total += area
			tris += 1
			if area > BAKE_UV2_TRI_EPS:
				live += 1
			t += 3
	out["tri_count"] = tris
	out["live_count"] = live
	out["total_area"] = total
	return out


static func _uv_passes_gate(stats: Dictionary, check_live_frac: bool = true) -> bool:
	# UV 门：面积/活三角占比/跨度三条全过。地面不查活三角占比：地面是盒子，
	# 12 个三角只有上下两面 4 个活，占比 0.33，可见的顶面本身是满幅平面 UV，
	# 面积 2.0、跨度 1.0，查面积与跨度就够了。
	if not bool(stats["has_uv"]) or int(stats["tri_count"]) == 0:
		return false
	if float(stats["total_area"]) < BAKE_UV2_AREA_MIN:
		return false
	if check_live_frac and float(stats["live_count"]) / float(stats["tri_count"]) < BAKE_UV2_LIVE_FRAC_MIN:
		return false
	if float(stats["u_span"]) > BAKE_UV2_SPAN_MAX or float(stats["v_span"]) > BAKE_UV2_SPAN_MAX:
		return false
	return true


static func _bake_excluded(node_name: String, mat_name: String) -> bool:
	# 名字门：树/草/灌木/背景一律不接。节点名是主网（s3t_tree1–4 共 511 节点、
	# v5_grass*、v6c_shrub_*/gatebush_*/hedge_*、v6e_background），材质名是
	# 第二道网（叶/树皮/树干材质，防共享网格挂在非树节点下）。
	var nn := node_name.to_lower()
	for sub in BAKE_EXCLUDE_NAME_SUBS:
		if nn.contains(sub):
			return true
	var mn := mat_name.to_lower()
	for sub in BAKE_EXCLUDE_MAT_SUBS:
		if mn.contains(sub):
			return true
	return false


static func _bake_is_ground(node_name: String) -> bool:
	# 地面判定（节点名含 ground）。调用方必须先过 _bake_excluded：
	# "background" 含 "ground" 子串，v6e_background 绝不能走到地面分支。
	return node_name.to_lower().contains("ground")


func _apply_baked_light(overview_root: Node) -> void:
	var bake_tex := load("res://assets/models/scenes/campus_light_2048.jpg") as Texture2D
	if bake_tex == null:
		push_warning("[CampusBuilder] 烘焙烤图 campus_light_2048.jpg 未找到，跳过烘焙接线（场景照常渲染，只是没烤光）")
		return
	# 地面烤图由重烤子线另出；文件未到之前地面不接线（不回退到建筑图），
	# 建筑接线继续。exists() 先判，避免 load() 对缺失文件刷错。
	var ground_tex: Texture2D = null
	if ResourceLoader.exists("res://assets/models/scenes/campus_ground_2048.jpg"):
		ground_tex = load("res://assets/models/scenes/campus_ground_2048.jpg") as Texture2D
	if ground_tex == null:
		push_warning("[CampusBuilder] 地面烤图 campus_ground_2048.jpg 未找到，地面不接线（不回退建筑图），建筑接线继续")
	var baked_surfaces := 0
	var ground_surfaces := 0
	var skipped_degenerate := 0
	var skipped_excluded := 0
	var seen: Dictionary = {} # 建筑：原材质 instance_id -> 其 dup 在 _bake_mats 里的下标
	var ground_seen: Dictionary = {} # 地面另记：地面材质与建筑材质须用不同贴图，不能共用同一个 dup
	var stack: Array[Node] = [overview_root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		var mi := n as MeshInstance3D
		if mi != null and mi.mesh != null:
			for s in range(mi.mesh.get_surface_count()):
				var mat := mi.get_active_material(s) as StandardMaterial3D
				var mat_name := mat.resource_name if mat != null else ""
				if _bake_excluded(mi.name, mat_name):
					skipped_excluded += 1
					continue
				var arrs: Array = mi.mesh.surface_get_arrays(s)
				var is_ground := _bake_is_ground(mi.name)
				# 地面只有一层 UV（平面 0–1），用 TEXCOORD_0 算门且不查活三角占比；
				# 建筑用 TEXCOORD_1。没对应 UV 层：不碰，继续用原材质。
				var stats := _uv_stats(arrs, Mesh.ARRAY_TEX_UV if is_ground else Mesh.ARRAY_TEX_UV2)
				if not bool(stats["has_uv"]):
					continue
				if mat == null:
					push_warning("[CampusBuilder] 烘焙接线：UV 表面 %s/%d 无 StandardMaterial3D，跳过" % [mi.name, s])
					continue
				if is_ground:
					if ground_tex == null:
						continue # 地面烤图未到：地面不接线，不回退建筑图
					if not _uv_passes_gate(stats, false):
						skipped_degenerate += 1
						continue
					_wire_baked_surface(mi, s, mat, ground_tex, ground_seen, BaseMaterial3D.DETAIL_UV_1)
					ground_surfaces += 1
				else:
					if not _uv_passes_gate(stats):
						skipped_degenerate += 1
						continue
					_wire_baked_surface(mi, s, mat, bake_tex, seen)
					baked_surfaces += 1
		for ch in n.get_children():
			stack.append(ch)
	print("[CampusBuilder] 烘焙接线：建筑面 %d（dup 材质 %d），地面面 %d，跳过退化 UV2 %d、树/草/灌木/背景 %d" % [baked_surfaces, _bake_mats.size(), ground_surfaces, skipped_degenerate, skipped_excluded])


## 单个表面接线：每原材质只复制一次 dup（原材质一律不动），dup 设
## UNSHADED + detail 贴图 ×UV ×MULTIPLY；出生即带 BAKE_GAIN（当前
## _bake_factor 下），之后只由 set_bake_light 按 base 重算。
## uv_layer 默认 DETAIL_UV_2（建筑）；地面走 DETAIL_UV_1（只有一层 UV）。
## 注意：dup 不改树/草颜色——树/草根本到不了这里（名字门已拦住），
## 接线只会让真正烤过的建筑面变亮，不会让树变绿；树只求恢复成 fix2 的
## 深绿团块、不变白。
func _wire_baked_surface(mi: MeshInstance3D, surf: int, mat: StandardMaterial3D, tex: Texture2D, seen: Dictionary, uv_layer: int = BaseMaterial3D.DETAIL_UV_2) -> void:
	var dup: StandardMaterial3D
	var mid := mat.get_instance_id()
	if seen.has(mid):
		dup = _bake_mats[int(seen[mid])]
	else:
		dup = mat.duplicate() as StandardMaterial3D
		dup.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		dup.detail_enabled = true
		dup.detail_albedo = tex # Godot 4.4：detail albedo 贴图叫 detail_albedo，没有 detail_texture（那是 Godot 3 旧名，赋值只报 warning 且不生效）
		dup.detail_uv_layer = uv_layer
		dup.detail_blend_mode = BaseMaterial3D.BLEND_MODE_MUL # Godot 4.4：detail 混合复用 BlendMode 枚举，乘法是 BLEND_MODE_MUL（无 DETAIL_BLEND_MULTIPLY）
		# dup 出生即带 BAKE_GAIN（当前 _bake_factor 下），没等到第一帧
		# set_bake_light 也已是正确亮度；之后只由 set_bake_light 按 base 重算。
		var base_col: Color = mat.albedo_color
		dup.albedo_color = Color(base_col.r * BAKE_GAIN * _bake_factor, base_col.g * BAKE_GAIN * _bake_factor, base_col.b * BAKE_GAIN * _bake_factor, base_col.a)
		seen[mid] = _bake_mats.size()
		_bake_mats.append(dup)
		_bake_base_albedo.append(mat.albedo_color)
	mi.set_surface_override_material(surf, dup)

## 烘焙光随天气/昼夜调亮：只改接线复制出的 dup，原材质一律不动。
## factor 由 weather_system.update_frame 每帧算出（晴天正午恰好 1.0），
## main.gd _process 里经 campus.set_bake_light(weather.bake_factor) 传入。
func set_bake_light(factor: float) -> void:
	if absf(factor - _bake_factor) < 0.001:
		return
	_bake_factor = factor
	var gain := BAKE_GAIN * factor
	for i in range(_bake_mats.size()):
		var base: Color = _bake_base_albedo[i]
		_bake_mats[i].albedo_color = Color(base.r * gain, base.g * gain, base.b * gain, base.a * (1.0 - _fade * 0.92))

## 地下模式：地表整体淡化（旧 HTML setView 同口径：地表材质压到 0.08、
## 地面大 slab 直接隐藏）。烘焙 dup 材质的 alpha 每帧由 set_bake_light 从
## _bake_base_albedo 重算，淡化切换当帧这里直接写一次，之后 set_bake_light
## 按 _fade 折算（见上）；透明/深度模式只在这里改。
## 注意：SOC 条/车顶条的 albedo 由 main.gd 每帧重写，那里已改成保留 alpha，
## 否则条子会在淡化里被刷回不透明。
func set_surface_fade(t: float) -> void:
	_fade = clampf(t, 0.0, 1.0)
	if _fade_mats.is_empty():
		_collect_fade_mats()
	for m in _fade_mats:
		var mid := m.get_instance_id()
		var o: Array = _fade_orig[mid]
		if _fade <= 0.001:
			m.transparency = o[0]
			m.albedo_color.a = o[1]
			m.depth_draw_mode = o[2]
		else:
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.albedo_color.a = float(o[1]) * (1.0 - _fade * 0.92)
			m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	# 地面大 slab：淡化过半直接隐藏（它是最大的面，留着会挡住地下）。
	var g := _active_ground()
	if g != null:
		g.visible = _fade <= 0.5

func get_surface_fade() -> float:
	return _fade

func ground_hidden() -> bool:
	var g := _active_ground()
	return g != null and not g.visible

func _active_ground() -> Node3D:
	if _ground_node != null:
		return _ground_node
	if overview_glb_active and overview_glb_root != null:
		_ground_node = overview_glb_root.find_child("s3_ground", true, false) as Node3D
	elif not _proc_overview_nodes.is_empty():
		_ground_node = _proc_overview_nodes[0] as Node3D
	return _ground_node

## 懒收集：遍历 Campus 子树，收全部去重 StandardMaterial3D（取 active 材质，
## 烘焙 dup 已在 build 时接线，收进来的是 dup 本体）；记原始透明/alpha/深度模式。
func _collect_fade_mats() -> void:
	var seen := {}
	var stack: Array[Node] = [self]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		var mi := n as MeshInstance3D
		if mi != null and mi.mesh != null:
			for s in range(mi.mesh.get_surface_count()):
				var mat := mi.get_active_material(s) as StandardMaterial3D
				if mat == null:
					continue
				var mid := mat.get_instance_id()
				if seen.has(mid):
					continue
				seen[mid] = true
				_fade_mats.append(mat)
				_fade_orig[mid] = [mat.transparency, mat.albedo_color.a, mat.depth_draw_mode]
		for ch in n.get_children():
			stack.append(ch)

## GLB 分支车顶 SOC 条（run 45297927902 修补：主场景车顶条缺失，回退分支有、主场景无）。
## 根因：charge.glb 加载成功时上面把整个程序化 charge_group 藏掉，车顶 SOC 条
## （car_fills）是该组子节点，连带被藏；GLB 车自带车顶，无条。S4 只量条位置不量
## 可见，整组隐藏时也全过，故回归未被拦住。
## 修法：GLB 车组（ch-cars_blue/red/white，各自绕 Y 转 −90°、车身长沿全局 z）
## 下挂条子，作车组子节点——车组局部系里条仍沿 x，仍用 main.gd _update_visuals
## 的 scale.x / position.x 驱动（锚定改用每条的 full_w，见 main.gd）。
## 2026-12-04 v6h-fix2-2 根因修正：*_roof 网格不是顶板、是整块座舱壳，
## AABB 顶只是拱顶顶点（白 1.578/红 1.269/蓝 1.233）；3.4m 平条横跨风挡
## 与尾部斜面，两端悬空 0.4–0.6m（charge.glb 三角形插值实测：白 0.61/
## 红 0.46/蓝 0.52）。改法：条底仍贴 AABB 顶点（中心 y = roof_top + 0.09，
## 与 S4 / verify phase 14 同口径，不动），条长缩到 min(1.1, 平顶脊长）、
## 中心落在脊中点——脊长取 roof 顶点中 y ≥ 峰顶−0.05m 的 x 跨度（运行时
## 由 mesh 顶点算，不写死；白 1.75/红 1.03/蓝 0.89m，取后条长白 1.10/
## 红 1.03/蓝 0.89m，端部离真车顶面 ≤0.041m）。程序化 car_fills 由此三条
## 替换（仍为 3 条），回退分支不动。
## 车色按 campus.json hex 认组（蓝 #3b82c4 / 红 #c4534e / 白 #d7dde3），找不到组时
## 警告并跳过该车（verify 的 3 条计数会拦住，不静默错挂）。
## 车顶平顶脊（脊长，脊中点 x；mesh 局部坐标）：roof 全部表面顶点中
## y ≥ 峰顶 −0.05m 的 x 跨度与中点，与 tools/verify_fixes.gd phase 14
##（fix2-2）同口径。取不到顶点时回退 (2.0, 0)。
func _roof_ridge(roof: MeshInstance3D) -> Vector2:
	var verts := PackedVector3Array()
	if roof.mesh != null:
		for s in range(roof.mesh.get_surface_count()):
			var arrs: Array = roof.mesh.surface_get_arrays(s)
			var sv: PackedVector3Array = arrs[Mesh.ARRAY_VERTEX]
			verts.append_array(sv)
	if verts.is_empty():
		return Vector2(2.0, 0.0)
	var ymax := -1e9
	for v in verts:
		ymax = maxf(ymax, v.y)
	var xmin := 1e9
	var xmax := -1e9
	for v in verts:
		if v.y >= ymax - 0.05:
			xmin = minf(xmin, v.x)
			xmax = maxf(xmax, v.x)
	return Vector2(xmax - xmin, (xmin + xmax) / 2.0)

func _build_charge_glb_soc_bars(ch_glb: Node3D) -> void:
	var color_key := {"#3b82c4": "blue", "#c4534e": "red", "#d7dde3": "white"}
	var cars: Array = campus["charge"]["cars"]
	var glb_fills: Array[Dictionary] = []
	var i := 0
	while i < cars.size():
		var car: Dictionary = cars[i]
		var key: String = String(color_key.get(String(car["color"]).to_lower(), ""))
		if key == "":
			push_warning("[CampusBuilder] GLB 车顶 SOC 条：颜色 %s 未认出，跳过该车" % str(car["color"]))
			i += 1
			continue
		var grp := ch_glb.find_child("ch-cars_" + key, true, false) as Node3D
		var roof := ch_glb.find_child("ch-cars_" + key + "_roof", true, false) as MeshInstance3D
		if grp == null or roof == null or roof.mesh == null:
			push_warning("[CampusBuilder] GLB 车顶 SOC 条：%s 车组/车顶未找到，跳过该车" % key)
			i += 1
			continue
		var roof_top: float = roof.position.y + roof.mesh.get_aabb().size.y / 2.0
		var ridge := _roof_ridge(roof)
		var bar_len := minf(1.1, ridge.x)
		var bar_cx := roof.position.x + ridge.y
		var fill_mat := StandardMaterial3D.new()
		fill_mat.albedo_color = Color("#2fbf71")
		fill_mat.emission_enabled = true
		fill_mat.emission = Color("#2fbf71")
		fill_mat.emission_energy_multiplier = 0.8
		var fill := _box(grp, Vector3(bar_cx, roof_top + 0.09, roof.position.z), Vector3(bar_len, 0.18, 0.3), fill_mat)
		fill.scale.x = float(car["base_soc"])
		fill.position.x = bar_cx - bar_len * (1.0 - float(car["base_soc"])) / 2.0
		glb_fills.append({"fill": fill, "base_soc": float(car["base_soc"]), "v2g": bool(car.get("v2g", false)), "cx": bar_cx, "full_w": bar_len})
		i += 1
	car_fills = glb_fills
