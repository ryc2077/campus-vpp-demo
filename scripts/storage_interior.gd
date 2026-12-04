class_name StorageInterior
extends Node3D
## 储能站内景细节组：置于储能柜原位置，入口时与校园储能组叠加显示。
## 含 PCS 风扇（旋转）、内部能量流光点（充蓝/放绿）、检修灯带。

var fan: MeshInstance3D
var flow_dots: Array[MeshInstance3D] = []
var flow_mats: Array[StandardMaterial3D] = []

func _ready() -> void:
	_build()

func _mat(c: Color, rough: float = 0.6, metal: float = 0.3) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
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
	# PCS 风扇（平放小圆盘 + 叶片，2026-12-04 v6h-fix2-1 改版）：
	# 旧款是 r0.55 立式大圆盘（中心 y 3.105，盘顶 3.655、柜顶上 1.1m），只以
	# 一条切线贴柜顶，远看就是柜子上方飘着的黑盘（02 图；另三台电池柜顶的
	# GLB 自带风扇都是 r0.2 平放小盘，PCS 柜顶唯独它竖着，最显眼）。
	# 改版：盘平放贴柜顶（与 GLB 自带风扇同款式），收小到 r0.20、高 0.10，
	# 中心 y = 2.555 + 0.05 = 2.605（盘底 2.555，柜顶 2.55 上 0.005m 防
	# z-fighting；盘顶 2.655）。位置避让 GLB 自带 PCS 风扇（X 2.2–2.6、
	# Y 2.555–2.60、Z ±0.2）与后侧立管（X 2.35–2.45、Y ≤2.68、Z −0.49–−0.39）：
	# 盘中心 (1.95, 2.605, 0)，X 1.75–2.15（在顶盖 X 1.69–3.11 内，离 GLB
	# 风扇 0.05m）、Z ±0.20（在顶盖 Z ±0.56 内）。颜色由深灰 #37424c 提亮
	# 为 #4a5865，不再是大黑盘。叶片改平放（0.34, 0.03, 0.10），中心
	# y = 2.655 + 0.015 + 0.005 = 2.675（底 2.66，盘顶上 0.005m），绕 Y 轴
	# 转（update_frame 里 rotation.y）；扫掠半径 √(0.17²+0.05²)=0.177 < 0.20，
	# 始终在盘面上方。以上尺寸均由 storage.glb 实测（TopCap Y 2.45–2.55、
	# PCS_FanDisc/Hub/Bar、CabinetRiser_4）。
	var hub := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.2
	cm.bottom_radius = 0.2
	cm.height = 0.1
	cm.radial_segments = 16
	hub.mesh = cm
	hub.position = Vector3(1.95, 2.605, 0.0)
	hub.material_override = _mat(Color("#4a5865"), 0.4, 0.5)
	add_child(hub)
	fan = MeshInstance3D.new()
	var fm := BoxMesh.new()
	fm.size = Vector3(0.34, 0.03, 0.1)
	fan.mesh = fm
	fan.position = Vector3(1.95, 2.675, 0.0)
	fan.material_override = _mat(Color("#d7dde3"), 0.4, 0.5)
	add_child(fan)
	# 能量流光点：沿机架竖向 3 条
	# 对齐 GLB（storage.glb 实测）：3 台电池柜局部中心 X −2.4/−0.8/0.8（柜体 X 依次
	# −3.05–−1.75、−1.45–−0.15、0.15–1.45；GLB 只有 3 台电池柜，另 1 台是 PCS 柜，
	# 中心 2.4，不放流光点），柜前脸局部 Z 0.5，柜顶 Y 2.55。
	# 球 r0.08，z=0.58 时球后缘恰贴前脸 0.5（格栅条最凸 0.514，球面仅在 y 1.71–2.10
	# 段与格栅平面相交 ≤0.014m，可忽略，与 r0.14/z=0.64 旧口径同值）；球前缘只探出
	# 柜面 0.16m（旧 0.28m）、近拍直径约 23px（旧约 40px），不再是浮空大圆点。
	# y 行程 0.3–2.37：球顶缘 2.37+0.08=2.45，柜顶 2.55 下留 0.10m 余量
	#（上一轮 2.47 时球顶缘 2.55 恰贴柜顶线，#101/#102 近拍仍见个别点顶端
	# 贴线；本轮行程顶端再下压 0.10m，球顶缘 ≤ 柜顶 −0.05m）；下缘 0.22
	# 仍高于踢脚顶 0.15。X 列/灯带/风扇一行未动。
	var i := 0
	while i < 9:
		var m := StandardMaterial3D.new()
		m.albedo_color = Color("#34d399")
		m.emission_enabled = true
		m.emission = Color("#34d399")
		m.emission_energy_multiplier = 1.4
		var dot := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.08
		sm.height = 0.16
		dot.mesh = sm
		dot.material_override = m
		dot.position = Vector3(-2.4 + (i % 3) * 1.6, 0.3 + (i / 3) * 1.035, 0.58)
		add_child(dot)
		flow_dots.append(dot)
		flow_mats.append(m)
		i += 1
	# 检修灯带（柜顶）
	# 对齐 GLB（storage.glb 实测）：屋顶板顶 Y 5.375（板 Y 5.025–5.375）。灯带厚 0.08，
	# 中心 y=5.415 时底面 5.375 恰贴屋顶顶面（原 5.35 时 81% 埋没，仅露 0.015m）；
	# 底面与屋顶顶面法向相反（下 vs 上），共面不产生可见 z-fighting，故不另留间隙。
	var strip_mat := StandardMaterial3D.new()
	strip_mat.albedo_color = Color("#fff3d6")
	strip_mat.emission_enabled = true
	strip_mat.emission = Color("#fff3d6")
	strip_mat.emission_energy_multiplier = 1.0
	_box(Vector3(0, 5.415, 0), Vector3(8.0, 0.08, 0.3), strip_mat)

func update_frame(batt_kw: float, t: float, delta: float) -> void:
	if fan != null:
		# 平放叶片绕 Y 轴转（旧竖盘绕 Z 轴）
		fan.rotation.y -= delta * (9.0 if absf(batt_kw) > 1.0 else 0.6)
	var col := Color("#38bdf8") if batt_kw < -1.0 else Color("#34d399")
	for i in range(flow_dots.size()):
		var d: MeshInstance3D = flow_dots[i]
		var m: StandardMaterial3D = flow_mats[i]
		m.albedo_color = col
		m.emission = col
		var active := absf(batt_kw) > 1.0
		d.visible = active
		if active:
			var u := fmod(t * (0.12 + absf(batt_kw) / 300.0) + float(i) / 9.0, 1.0)
			if batt_kw < -1.0:
				u = 1.0 - u
			d.position.y = 0.3 + u * 2.07
