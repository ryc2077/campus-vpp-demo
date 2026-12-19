extends SceneTree
## 无头逻辑验证：不渲染，只跑代码并检查运行时的实际状态。
## 用法：godot --headless --path . -s tools/verify_fixes.gd
## 检查：P0 面板数值列/标题颜色、P1-1 HintLabel、P1-2 舒适带绿、P1-3 ABC 保供逻辑、
##      P2-3 标签色、P2-5 WxLabel、labels fixed_size、标题/时钟色、
##      屋顶光伏/艺体馆标签净空（总览 + 冻结帧，1280×720）、
##      池塘标签不进场景栏（总览）+ 屏内标签栏带扫查（储能场景/总览/冻结帧）、
##      总览池塘水面底缘 y<640（v6h 取景：总览 dist 380）、
##      F2/F3 标签锚点修补：R2-T6 删 pin 后总览变压器取 +44 档，与 SOC 字盒
##      分开（净空 ≥20px，GLB/回退两分支同口径，不再有叠放例外）、
##      宿舍（单栋，A/B 已合并）总览屏内可见、
##      好学/立德/启方三翼标签总览屏内可见、明德/励学藏掉（prio 7 九档全撞，
##      旧一号/二号/三号已不存在）、ABC 打开/关闭基线 18 条、
##      ABC 面板遮挡（充电区 + 总览 ABC 打开态：屏内可见标签无一与 ABC 面板相交）、
##      冻结帧屏外标签审计（x 钳制不折回的基线：v6h 屏内 6 / 屏外 3，锚点在画面外）、
##      面板进场动效（场景面板 + ABC 面板 scale 0.95 中段：_final_rect = 终态 rect、
##      标签可见集合与终态一致，储能 ABC 打开态 SOC 不闪现）、
##      v6h 换模型修复轮：储能/充电区/变压器近景机位不在宿舍楼体内、视线不穿楼体；
##      7 组云基位置抬高北移、晴天 3 号云总览投影在屏上部；
##      data/tree_moves.json 8 棵移树新位置几何复核（不压路/楼/池塘/广场/跑道、
##      距 8 条场景视线 ≥5m）；充电区 ABC 打开态操场标签改藏（新机位下被
##      明德西端真实遮挡）。
##      v6h-fix2 窄幅修复轮（2026-12-04，7 项 + SOC 钳制；本文件新增 phase 13–17）：
##      1 储能黑圆盘——StorageInterior PCS 风扇竖盘（r0.55 深灰 #37424c、
##        局部 (2.4,3.105,0.32)，02 图柜顶上方黑盘 + 斜叶片即它；回退分支
##        程序化风扇同款竖盘在柜顶 y4.3）须消失（移除/藏掉/平放贴柜顶均可，
##        只要柜顶上方不再有竖立深色圆盘）；2 车顶平板——车顶 SOC 条 3.4m
##        长、架在车顶斜面峰顶（平顶脊仅蓝 0.89m/红 1.03m/白 1.75m，
##        回退 2.0m），条子两端悬空 0.3–0.5m 成飘板；修后条子须短到能坐进
##        平顶脊内（可见长 ≤ 脊长 +0.3m 且条底贴脊顶），或移除；
##      3 配电房太素——05 图机位过近（dist 3.45），只见 3 柜 + 空米墙；
##        修后须见天花板（拉远机位）或屏内细节 ≥100 个（塞满细节），
##        二选一；4 暴雨总览——07 图过暗 + 天气条深灰字压深底读不出；
##        修后暴雨 09:00 太阳光 ≥0.18、天光 ≥0.45（旧值 0.124/0.385，
##        仍须 < 晴天一半），天气条字与胶囊底对比度 ≥4.5（改实色 fallback
##        白 0.93 或改浅色字均可）；5 教室课桌——GLB 椅子错排在桌东侧
##        （chair.x = desk.x +0.44，同 z），与桌并成一块宽棕板、椅子看不见；
##        修后椅子须在桌后东侧（dx 0.4–0.9m、|dz|≤0.35m）、不转
##        （rotation.y=0，椅面朝西对黑板；-90° 会把学生转去面朝北侧墙），桌椅腿须
##        落地（probe_desk_legs 口径）；6 草坪——overview GLB 草 8362 株、
##        10m 格中位仅 5 株/100㎡，大片平绿；修后总数 ≥12000 且中位 ≥10 株；
##      7 树糊团——511 棵树中位间距仅 4.16m、58% 在 5m 内，9m 冠大量重叠；
##        修后中位间距 ≥5.0m 且 <3m 的 ≤25%，叶材质 metallic≈0、非 ALPHA
##        混合、带贴图；另查 SOC 显示：_blur10 把 215 吹成 220（13 图
##        “100% · 220 / 215 kWh”），面板 SOC 行 kWh 数须 ≤215。
##      断言不到的（须截图目视）：暴雨校园是否真看清、配电房细节观感、
##      课桌椅肉眼可辨度、草坪/树最终观感、09 冻结帧空旷度。
##      注意：R2-T7 暴雨天光/雾密度旧等值已放宽为区间（本轮提亮留口子，
##      下限仍为旧值）；其余旧断言一律不动。
## 每项打印 PASS/FAIL，最后汇总。退出码 0=全过，1=有 FAIL。

var _main: Node = null
var _frames := 0
var _fails := 0
var _passes := 0
var _phase := 0


func _chk(name: String, ok: bool, detail: String = "") -> void:
	if ok:
		_passes += 1
		print("PASS: ", name, " ", detail)
	else:
		_fails += 1
		print("FAIL: ", name, " ", detail)


func _scan_class_names(path: String, counts: Dictionary) -> void:
	# 递归扫全仓行首 class_name 声明，记每个全局类名出现次数（审计 40872866
	# 建议 3：旧 _count_wx_class 只数 WeatherSystem 一类，换个类名重蹈 run #97
	#（Class "X" hides a global script class，系统加载失败）时 verify 拦不住）。
	# 跳过隐藏目录（.godot 等）与 export/（导出产物不参与类注册）。
	# 只认行首声明（行首紧跟 class_name），不认字符串/注释里的提及——
	# 本文件自身就在字串与注释里提及多个类名，不能算进去。
	var d := DirAccess.open(path)
	if d == null:
		return
	d.list_dir_begin()
	var f := d.get_next()
	while f != "":
		if f != "." and f != "..":
			var p: String = path + ("" if path.ends_with("/") else "/") + f
			if d.current_is_dir():
				if not f.begins_with(".") and f != "export":
					_scan_class_names(p, counts)
			elif f.ends_with(".gd"):
				var fa := FileAccess.open(p, FileAccess.READ)
				if fa != null:
					for line in fa.get_as_text().split("\n"):
						if line.begins_with("class_name ") or line.begins_with("class_name\t"):
							var rest := line.substr("class_name".length()).strip_edges()
							if rest == "":
								continue
							var nm := rest.split(" ")[0].split("\t")[0]
							counts[nm] = int(counts.get(nm, 0)) + 1
		f = d.get_next()
	d.list_dir_end()


func _init() -> void:
	var packed := load("res://scenes/main.tscn") as PackedScene
	_main = packed.instantiate()
	root.add_child(_main)


func _col(c: Color) -> String:
	# 注意：Godot Color 是 float32，hex 解析后 ×255 会差 1（如 0x17→22.99），必须四舍五入不能截断
	return "#%02x%02x%02x" % [int(c.r * 255.0 + 0.5), int(c.g * 255.0 + 0.5), int(c.b * 255.0 + 0.5)]


func _label_color(n: Node) -> Color:
	if n is Label:
		return (n as Label).get_theme_color("font_color")
	return Color(0, 0, 0, 0)


func _labels_rect(labels: Node, d: Dictionary) -> Rect2:
	# 与 labels.gd 同口径的渲染字盒：实测字宽 ×1.25 + 20px 裕量，高 30px，
	# 中心 = 相机对 Label3D 实际位置的投影（不是锚点投影；钳制/档位折回后两者会差几十 px）。
	var l: Label3D = d["label"]
	var cam: Camera3D = labels.camera as Camera3D
	var sp: Vector2 = cam.unproject_position(l.position)
	var w: float = 100.0
	var font: Font = labels.font
	if font != null:
		var m: Vector2 = font.get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 16)
		w = minf(260.0, m.x * 1.25 + 20.0)
	return Rect2(sp.x - w / 2.0, sp.y - 15.0, w, 30.0)


func _labels_pair(labels: Node) -> Array:
	# [屋顶光伏 def, 艺体馆 def]，找不到时对应位为空字典。
	var pv := {}
	var gym := {}
	for d in labels.defs:
		if String(d["text"]) == "屋顶光伏":
			pv = d
		elif String(d["text"]) == "艺体馆":
			gym = d
	return [pv, gym]


func _labels_pair_clear(labels: Node, min_gap: float) -> bool:
	# 两标签都可见、渲染字盒不相交、且盒间净空 ≥ min_gap（横向重叠时算纵向净空）。
	var pair := _labels_pair(labels)
	var pv: Dictionary = pair[0]
	var gym: Dictionary = pair[1]
	if pv.is_empty() or gym.is_empty():
		return false
	var lp: Label3D = pv["label"]
	var lg: Label3D = gym["label"]
	if not lp.visible or not lg.visible:
		return false
	var rp := _labels_rect(labels, pv)
	var rg := _labels_rect(labels, gym)
	if rp.intersects(rg):
		return false
	if rp.end.x <= rg.position.x or rg.end.x <= rp.position.x:
		return true # 横向不重叠，纵向净空不适用
	var gap: float
	if rp.end.y <= rg.position.y:
		gap = rg.position.y - rp.end.y
	else:
		gap = rp.position.y - rg.end.y
	return gap >= min_gap


func _labels_pair_detail(labels: Node) -> String:
	var pair := _labels_pair(labels)
	var pv: Dictionary = pair[0]
	var gym: Dictionary = pair[1]
	if pv.is_empty() or gym.is_empty():
		return "defs 里没找到"
	var lp: Label3D = pv["label"]
	var lg: Label3D = gym["label"]
	if not lp.visible or not lg.visible:
		return "visible=" + str(lp.visible) + "/" + str(lg.visible)
	return "pv=" + str(_labels_rect(labels, pv)) + " gym=" + str(_labels_rect(labels, gym))


func _labels_band_detail(labels: Node) -> Array:
	# [是否全部通过, 详情]：屏内可见标签的渲染中心不得落进顶栏带（y<72）或
	# 场景栏带（y652–708）；留余量：要求 90≤y≤642。屏外标签（中心越界）不审——
	# 它们不在画面内，x 钳制未折回的已知遗留也不在本轮范围。
	# 口径与 labels.gd 的栏带守卫一致：顶栏守卫保盒顶 ≥80（中心 ≥95），
	# 场景栏守卫保中心 ≤636；渲染中心 = rect 中心时两者即栏带外的保证。
	var cam: Camera3D = labels.camera as Camera3D
	var bad: Array[String] = []
	var n := 0
	for d in labels.defs:
		var l: Label3D = d["label"]
		if not l.visible:
			continue
		var sp: Vector2 = cam.unproject_position(l.position)
		if sp.x < 0.0 or sp.x > 1280.0 or sp.y < 0.0 or sp.y > 720.0:
			continue
		n += 1
		if sp.y < 90.0 or sp.y > 642.0:
			bad.append(String(d["text"]) + " y=" + str(sp.y))
	return [bad.is_empty(), "onscreen=" + str(n) + " bad=[" + ", ".join(bad) + "]"]


func _labels_panel_detail(labels: Node) -> Array:
	# [是否全部通过, 详情]：面板打开时，屏内可见标签的渲染字盒不得与场景面板实时 rect 相交；
	# 面板隐藏时（总览）不审。口径与 labels.gd 的面板守卫一致（判定盒与面板 rect 相交即撞上）。
	var panel: Control = _main.get_node("UI/ScenePanel")
	if not panel.is_visible_in_tree():
		return [true, "panel hidden"]
	var pr: Rect2 = panel.get_global_rect()
	var cam: Camera3D = labels.camera as Camera3D
	var bad: Array[String] = []
	var n := 0
	for d in labels.defs:
		var l: Label3D = d["label"]
		if not l.visible:
			continue
		var sp: Vector2 = cam.unproject_position(l.position)
		if sp.x < 0.0 or sp.x > 1280.0 or sp.y < 0.0 or sp.y > 720.0:
			continue
		n += 1
		var r := _labels_rect(labels, d)
		if r.intersects(pr):
			bad.append(String(d["text"]) + " overlap=" + str(snappedf(r.intersection(pr).get_area() / r.get_area(), 0.01)))
	return [bad.is_empty(), "panel=" + str(pr) + " onscreen=" + str(n) + " bad=[" + ", ".join(bad) + "]"]


func _labels_abc_detail(labels: Node) -> Array:
	# [是否全部通过, 详情]：ABC 面板打开时，屏内可见标签的渲染字盒不得与 ABC 面板实时 rect 相交；
	# ABC 关闭时不审。口径与 labels.gd 的 ABC 守卫一致（判定盒与面板 rect 相交即撞上）。
	# 注意双开时 ABC 打开会把场景面板顶到 y452，原先被场景面板藏掉的标签会复活到
	# ABC 矩形里——探针里储能/充电区/冻结帧 ABC 打开态的屏内可见数因此比关闭态还多，
	# 正是本修要藏掉的那批（储能 5、充电区 7、冻结帧 6，关闭态各为 3/3/4）。
	var abc: Control = _main.get_node("UI/ABCPanel")
	if not abc.is_visible_in_tree():
		return [true, "abc hidden"]
	var ar: Rect2 = abc.get_global_rect()
	var cam: Camera3D = labels.camera as Camera3D
	var bad: Array[String] = []
	var n := 0
	for d in labels.defs:
		var l: Label3D = d["label"]
		if not l.visible:
			continue
		var sp: Vector2 = cam.unproject_position(l.position)
		if sp.x < 0.0 or sp.x > 1280.0 or sp.y < 0.0 or sp.y > 720.0:
			continue
		n += 1
		var r := _labels_rect(labels, d)
		if r.intersects(ar):
			bad.append(String(d["text"]) + " overlap=" + str(snappedf(r.intersection(ar).get_area() / r.get_area(), 0.01)))
	return [bad.is_empty(), "abc=" + str(ar) + " onscreen=" + str(n) + " bad=[" + ", ".join(bad) + "]"]


func _soc_sp(labels: Node) -> Vector2:
	# SOC 标签渲染中心（动态文本，按 dynamic=="soc" 找）；不可见时返回 Vector2.ZERO。
	var cam: Camera3D = labels.camera as Camera3D
	for d in labels.defs:
		if String(d["dynamic"]) == "soc":
			var l: Label3D = d["label"]
			if l.visible:
				return cam.unproject_position(l.position)
	return Vector2.ZERO


func _label_visible(labels: Node, text: String) -> bool:
	for d in labels.defs:
		if String(d["text"]) == text:
			return bool((d["label"] as Label3D).visible)
	return false


func _label_onscreen_visible(labels: Node, text: String) -> bool:
	var cam: Camera3D = labels.camera as Camera3D
	for d in labels.defs:
		if String(d["text"]) == text:
			var l: Label3D = d["label"]
			if not l.visible:
				return false
			var sp: Vector2 = cam.unproject_position(l.position)
			return sp.x >= 0.0 and sp.x <= 1280.0 and sp.y >= 0.0 and sp.y <= 720.0
	return false


func _soc_visible(labels: Node) -> bool:
	# SOC 标签是动态文本（l.text 随 SOC 变），按 dynamic=="soc" 找，不按文案找。
	for d in labels.defs:
		if String(d["dynamic"]) == "soc":
			return bool((d["label"] as Label3D).visible)
	return false


func _soc_onscreen_visible(labels: Node) -> bool:
	var cam: Camera3D = labels.camera as Camera3D
	for d in labels.defs:
		if String(d["dynamic"]) == "soc":
			var l: Label3D = d["label"]
			if not l.visible:
				return false
			var sp: Vector2 = cam.unproject_position(l.position)
			return sp.x >= 0.0 and sp.x <= 1280.0 and sp.y >= 0.0 and sp.y <= 720.0
	return false


func _vis_set(labels: Node) -> Array:
	# 屏内可见标签集合（已排序；SOC 是动态文本，用 [soc] 作稳定键，
	# 免得 SOC 百分比随 hour 变导致集合比对抖动）。
	var cam: Camera3D = labels.camera as Camera3D
	var out: Array[String] = []
	for d in labels.defs:
		var l: Label3D = d["label"]
		if not l.visible:
			continue
		var sp: Vector2 = cam.unproject_position(l.position)
		if sp.x >= 0.0 and sp.x <= 1280.0 and sp.y >= 0.0 and sp.y <= 720.0:
			out.append("[soc]" if String(d["dynamic"]) == "soc" else String(d["text"]))
	out.sort()
	return out


func _offscreen_visible_texts(labels: Node) -> Array:
	# visible=true 但渲染中心在屏外的标签（已排序；x 钳制未折回的遗留审计用）。
	var cam: Camera3D = labels.camera as Camera3D
	var out: Array[String] = []
	for d in labels.defs:
		var l: Label3D = d["label"]
		if not l.visible:
			continue
		var sp: Vector2 = cam.unproject_position(l.position)
		if sp.x < 0.0 or sp.x > 1280.0 or sp.y < 0.0 or sp.y > 720.0:
			out.append(String(d["text"]))
	out.sort()
	return out


func _rect_close(a: Rect2, b: Rect2, tol: float) -> bool:
	return absf(a.position.x - b.position.x) < tol and absf(a.position.y - b.position.y) < tol and absf(a.size.x - b.size.x) < tol and absf(a.size.y - b.size.y) < tol


func _collect_all(root_node: Node, out: Array) -> void:
	# 迭代遍历整棵子树（含 root 自身），不递归（OverviewGLB 上万节点）。
	var stack: Array[Node] = [root_node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		out.append(n)
		for ch in n.get_children():
			stack.push_back(ch)


func _collect_labels(node: Node, out: Array) -> void:
	if node is Label:
		out.append(node as Label)
	for ch in node.get_children():
		_collect_labels(ch, out)


func _mesh_verts(mesh: Mesh) -> PackedVector3Array:
	# 全部表面的顶点拼成一个数组（mesh 局部坐标；导入 mesh 适用）。
	var out := PackedVector3Array()
	if mesh == null:
		return out
	for s in range(mesh.get_surface_count()):
		var arrs: Array = mesh.surface_get_arrays(s)
		var verts: PackedVector3Array = arrs[Mesh.ARRAY_VERTEX]
		out.append_array(verts)
	return out


func _surf_aabb2(mesh: ArrayMesh, surf: int) -> AABB:
	# 与 tools/probe_desk_legs.gd 同口径：单表面顶点 AABB（mesh 局部坐标）。
	var arrs: Array = mesh.surface_get_arrays(surf)
	var verts: PackedVector3Array = arrs[Mesh.ARRAY_VERTEX]
	var a := AABB()
	if verts.is_empty():
		return a
	a.position = verts[0]
	a.size = Vector3.ZERO
	for v in verts:
		a = a.expand(v)
	return a


func _lin(v: float) -> float:
	# WCAG 相对亮度用的 sRGB 线性化。
	return v / 12.92 if v <= 0.04045 else pow((v + 0.055) / 1.055, 2.4)


func _lum(c: Color) -> float:
	return 0.2126 * _lin(c.r) + 0.7152 * _lin(c.g) + 0.0722 * _lin(c.b)


func _contrast(a: Color, b: Color) -> float:
	var l1 := _lum(a)
	var l2 := _lum(b)
	if l1 < l2:
		var t := l1
		l1 = l2
		l2 = t
	return (l1 + 0.05) / (l2 + 0.05)


func _proj_pure(cam_pos: Vector3, target: Vector3, p: Vector3) -> Array:
	# 与 phase 12 云投影同口径的纯算投影（FOV 55°、1280×720、系数 691）：
	# [是否在相机前方且屏内, Vector2]。相机位姿未落稳时用，不依赖 live rig。
	var fwd := (target - cam_pos).normalized()
	var right := fwd.cross(Vector3.UP).normalized()
	var up := right.cross(fwd)
	var v := p - cam_pos
	var d := v.dot(fwd)
	if d <= 0.0:
		return [false, Vector2.ZERO]
	var sp := Vector2(640.0 + (v.dot(right) / d) * 691.0, 360.0 - (v.dot(up) / d) * 691.0)
	return [sp.x >= 0.0 and sp.x <= 1280.0 and sp.y >= 0.0 and sp.y <= 720.0, sp]


func _cam_pos_of(cam: Dictionary) -> Vector3:
	var t: Array = cam["target"]
	return Vector3(
		float(t[0]) + float(cam["dist"]) * cos(float(cam["el"])) * sin(float(cam["az"])),
		float(t[1]) + float(cam["dist"]) * sin(float(cam["el"])),
		float(t[2]) + float(cam["dist"]) * cos(float(cam["el"])) * cos(float(cam["az"])))


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames < 5:
		return false
	# 防空转：检查中途报错会跳过 quit()、下帧重跑、无限循环（曾在 Actions 上刷出 193MB 日志）。
	# 60 帧还没跑完就直接失败退出；场景脚本没挂上也立刻失败退出。
	# v6h-fix2：phase 13–17 需跑到约 70 帧，超时放宽到 150 帧。
	if _frames > 150:
		print("VERIFY-TIMEOUT: checks did not finish")
		quit(2)
		return true
	if _phase == 2:
		if _frames >= 8:
			# ---- 储能浮动标签不被顶栏遮（run 45226479162 回归）：锚点原投影 y≈48，
			# 旧代码钳制只改判定 rect、不折回 3D 位置，渲染中心 ≈72 正好压顶栏底边、
			# 上半截字被盖住；修后渲染中心应与 rect 一致，字盒顶（中心 −15）≥ 80，
			# 完全在顶栏（底 72）之下。v6h 换模型：像素带待新截图后收紧——此处只断言
			# 结构性结论（屏内可见、中心 90≤y≤642、字盒顶 ≥80），不写死旧 y≈102。
			var _labels_st = _main.get_node("Labels")
			_labels_st.call("_update")
			var _sto_lab: Label3D = null
			for _d2 in _labels_st.defs:
				if String(_d2["dynamic"]) == "soc":
					_sto_lab = _d2["label"] as Label3D
			var _sto_sp := Vector2.ZERO
			var _sto_vis := false
			if _sto_lab != null:
				_sto_vis = _sto_lab.visible
				if _sto_vis:
					_sto_sp = (_labels_st.camera as Camera3D).unproject_position(_sto_lab.position)
			var _vp := _labels_st.get_viewport().get_visible_rect().size
			_chk("储能标签渲染中心不进顶栏（屏内可见、90≤y≤642、字盒顶 ≥80）", _sto_lab != null and _sto_vis and absf(_vp.y - 720.0) < 1.0 and _sto_sp.y >= 95.0 and _sto_sp.y <= 642.0, "vp=" + str(_vp) + " visible=" + str(_sto_vis) + " y=" + str(_sto_sp.y))
			# ---- 储能场景栏带扫查（本轮审计）：旧布局修前三号 y≈48、配电房 y≈70
			# 落进顶栏带（钳制量未折回，与池塘同类）；v6h 储能场景屏内只剩 SOC
			# 一条（y≈102），屏内标签应全在 90≤y≤642 内。
			var _band_st: Array = _labels_band_detail(_labels_st)
			_chk("储能场景：屏内标签渲染中心都不进顶栏/场景栏（90≤y≤642）", bool(_band_st[0]), String(_band_st[1]))
			# ---- 场景面板遮挡（run 45247090332 的 02-storage 半截“餐厅”标签）：
			# 面板 rect 作碰撞区，档位逃不出的标签整条藏掉。修前餐厅 overlap 0.69、
			# 配电变压器 overlap 0.64，均在面板后；修后两者都应隐藏，SOC 标签仍在面板外可见。
			var _panel_st: Array = _labels_panel_detail(_labels_st)
			_chk("02-storage：屏内可见标签无一与场景面板相交", bool(_panel_st[0]), String(_panel_st[1]))
			_chk("02-storage：餐厅标签藏掉（面板后半截标签不留）", not _label_visible(_labels_st, "餐厅"), "visible=" + str(_label_visible(_labels_st, "餐厅")))
			_chk("02-storage：配电变压器标签藏掉（同在面板后）", not _label_visible(_labels_st, "配电变压器"), "visible=" + str(_label_visible(_labels_st, "配电变压器")))
			_chk("02-storage：储能 SOC 标签仍屏内可见（在面板外，未被误藏）", _soc_onscreen_visible(_labels_st), "visible=" + str(_soc_visible(_labels_st)))
			_main.call("enter_scene", "dist")
			_phase = 1
		return false
	if _phase == 1:
		if _frames >= 10:
			# 场景页导航栏与总览同一口径：进配电房后玻璃仍关、实色 fallback 仍开
			#（run 45226479162：旧逻辑进场景恢复玻璃，半透明深色底压住深色字）。
			var _bar_glass2 = _main.get_node("UI/SceneBar/BarGlass")
			var _bar_fb2 = _main.get_node("UI/SceneBar/BarGlassFallback")
			_chk("场景页（配电房）：场景栏玻璃关、实色 fallback 开", not _bar_glass2.visible and _bar_fb2.visible, str(_bar_glass2.visible) + "/" + str(_bar_fb2.visible))
			var panel2 = _main.get_node("UI/ScenePanel")
			_chk("配电房面板宽 ≤412（不撑出屏）", panel2.size.x <= 412.0, str(panel2.size))
			# ---- R2-T6 配电房黄雾：GLB 分支墙/顶 7 节点应已冷色补偿
			#（dist_interior.gd _neutralize_glb_background：Wall_* ×6 + Ceiling；
			# 回退分支无 GLB，跳过，CI 跑 GLB 路径）。只量材质状态，不渲染。
			if GlbLoader.was_loaded("dist"):
				var _di = _main.dist_interior
				var _wn = _di.find_child("Wall_North", true, false) as MeshInstance3D
				var _ce = _di.find_child("Ceiling", true, false) as MeshInstance3D
				var _tint_w := Color(0, 0, 0, 0)
				var _tint_c := Color(0, 0, 0, 0)
				if _wn != null and _wn.material_override is StandardMaterial3D:
					_tint_w = (_wn.material_override as StandardMaterial3D).albedo_color
				if _ce != null and _ce.material_override is StandardMaterial3D:
					_tint_c = (_ce.material_override as StandardMaterial3D).albedo_color
				_chk("配电房：GLB 墙/顶冷色补偿命中 7 节点（6 墙 + 顶）", _di.bg_neutralized == 7, "bg_neutralized=" + str(_di.bg_neutralized))
				_chk("配电房：北墙补偿为冷色（B>R，约 0.88/0.90/1.15）", _tint_w.b > _tint_w.r and absf(_tint_w.r - 0.88) < 0.02 and absf(_tint_w.b - 1.15) < 0.02, "tint=" + str(_tint_w))
				_chk("配电房：天花板补偿为冷色（B>R，约 0.90/0.92/1.20）", _tint_c.b > _tint_c.r and absf(_tint_c.r - 0.90) < 0.02 and absf(_tint_c.b - 1.20) < 0.02, "tint=" + str(_tint_c))
			else:
				print("R2-T6-SKIP: dist.glb 未加载（本地无头未 --import），墙/顶补偿检查跳过，CI 跑 GLB 路径")
			# 储能近拍机位（?close=1）下一 phase 量：先置开关再 _enter_instant，
			# 等几帧让 rig._process 按放宽的 limits 钳制定位后再量。
			_main._close_cam = true
			_main.call("_enter_instant", "storage")
			_phase = 3
		return false
	if _phase == 3:
		if _frames >= 13:
			var _rig = _main.rig
			_chk("储能近拍机位：dist 5m（不是默认 17m）", absf(_rig.dist - 5.0) < 0.01, str(_rig.dist))
			_chk("储能近拍机位：目标柜面中心 (107.2, 1.4, 38.6)", _rig.target.is_equal_approx(Vector3(107.2, 1.4, 38.6)), str(_rig.target))
			_chk("储能近拍机位：正对柜面 az=0", absf(_rig.az) < 0.01, str(_rig.az))
			# 标签净空放到新 phase 再量：_enter_instant 只改轨道状态，相机位置由
			# rig._process 逐帧算出，等几帧再量渲染位置才准（与储能标签同理）。
			# 注意：储能近拍把 limits 钳在储能区（dist [3,36] + target_box），
			# _enter_instant("overview") 不清 limits，rig._process 会把总览机位
			#（dist 380 / target (−10,2,−27)）钳回储能区，量到的根本不是总览；
			# 先 _restore_scene_state 解除 limits（_enter_frozen 内部就是这么做的）。
			_main._close_cam = false
			_main.call("_restore_scene_state")
			# 总览无面板：exit_scene 会藏面板，_enter_instant("overview") 不动面板；
			# 不藏会让总览标签误撞 stale 面板 rect（餐厅在总览本在面板外可见）。
			(_main.get_node("UI/ScenePanel") as Control).visible = false
			_main.call("_enter_instant", "overview")
			_phase = 4
		return false
	if _phase == 4:
		if _frames >= 16:
			# ---- 屋顶光伏 / 艺体馆标签净空（总览）：旧去重叠只要求盒不相交，
			# 总览两盒只差 6px、看着挤成一团；修后净空规则（labels.gd _min_gap=20）
			# 应把艺体馆推到 −44 档，盒间净空 ≥20px。渲染位置为准（unproject 实测），
			# 不是锚点投影。视口已是 1280×720（phase 0 末置起）：无头默认 720×1280
			# 竖屏下两标签横向不重叠，量不到本次修的去重叠路径。
			var _labels_ov = _main.get_node("Labels")
			_labels_ov.call("_update")
			# ---- 池塘标签不被场景栏遮（本轮主修）：锚点原投影 y≈660，旧折回丢了
			# 钳制量，渲染中心 659.7 落进场景栏带（y652–708）、被实白底盖住，
			# 总览里看不见；修后渲染中心应与 rect 一致，字盒底在栏顶 652 之上。
			# v6h 换模型：像素带待新截图后收紧——此处只断言结构性结论（屏内可见、
			# 中心 90≤y≤642），不写死旧 580–642 区间。视口已是 1280×720（phase 0 末置起）。
			var _pond_sp := Vector2.ZERO
			var _pond_vis := false
			for _d3 in _labels_ov.defs:
				if String(_d3["text"]) == "池塘":
					var _pl: Label3D = _d3["label"]
					_pond_vis = _pl.visible
					if _pond_vis:
						_pond_sp = (_labels_ov.camera as Camera3D).unproject_position(_pl.position)
			var _vp_ov: Vector2 = _labels_ov.get_viewport().get_visible_rect().size
			_chk("总览：池塘标签渲染中心不在场景栏带（屏内可见、90≤y≤642）", _pond_vis and absf(_vp_ov.y - 720.0) < 1.0 and _pond_sp.y >= 90.0 and _pond_sp.y <= 642.0, "vp=" + str(_vp_ov) + " visible=" + str(_pond_vis) + " y=" + str(_pond_sp.y))
			# ---- 总览池塘水面底缘（v6h 取景：总览机位 dist 380）----
			# 水面椭圆（campus.json 口径：中心 (77,58)、水面 rx 27/rz 13、y=0.1），
			# 采样 72 点取最大屏 y；修后应 <640（栏顶 652 之上，留余量）。
			# dist 守卫同上：本 phase 进总览前已 _restore_scene_state 解除近拍 limits，
			# 量之前不再重复解除；limits 未解除时量到的是钳回的近拍机位。
			var _pond_bottom := 0.0
			for _i in range(72):
				var _a := TAU * float(_i) / 72.0
				var _sp9: Vector2 = (_labels_ov.camera as Camera3D).unproject_position(Vector3(77 + 27 * cos(_a), 0.1, 58 + 13 * sin(_a)))
				_pond_bottom = maxf(_pond_bottom, _sp9.y)
			_chk("总览：池塘水面底缘 y<640（完整露出在场景栏之上）", _pond_bottom < 640.0 and absf(_main.rig.dist - 380.0) < 0.5, "bottom=" + str(_pond_bottom) + " dist=" + str(_main.rig.dist))
			var _band_ov: Array = _labels_band_detail(_labels_ov)
			_chk("总览：屏内标签渲染中心都不进顶栏/场景栏（90≤y≤642）", bool(_band_ov[0]), String(_band_ov[1]))
			# ---- F2/F3 标签锚点修补（run 45261531067）----
			# F2：变压器标签锚点 (140,8.8,38)（v6h 新位；旧 (74,8.8,-30)）投影距
			# 箱体顶面中心仅约 13px，旧修 pin 原位叠放（dy 0，仅撞 SOC 时放行，
			# 见 labels.gd 旧规则 6），GLB 总览 00 帧字形微叠即此规则所致。
			# R2-T6（2026-11-24）：pin 整段删除，GLB/回退两分支同走正常档位，
			# 不再有任何叠放例外。v6h 换模型：变压器与 SOC 的相对方位随新位变化，
			# 此处只断言两盒不重叠且净空 ≥20px（纵向或横向），不写死谁上谁下；
			# 像素带待新截图后收紧。
			var _tf_sp := Vector2.ZERO
			var _tf_vis := false
			for _d8 in _labels_ov.defs:
				if String(_d8["text"]) == "配电变压器":
					var _tl: Label3D = _d8["label"]
					_tf_vis = _tl.visible
					if _tf_vis:
						_tf_sp = (_labels_ov.camera as Camera3D).unproject_position(_tl.position)
			var _soc_r4 := Rect2()
			var _tf_r4 := Rect2()
			for _dR in _labels_ov.defs:
				if String(_dR["dynamic"]) == "soc":
					_soc_r4 = _labels_rect(_labels_ov, _dR)
				if String(_dR["text"]) == "配电变压器":
					_tf_r4 = _labels_rect(_labels_ov, _dR)
			var _tf_gap := 0.0
			if not _soc_r4.intersects(_tf_r4):
				if _soc_r4.end.x <= _tf_r4.position.x or _tf_r4.end.x <= _soc_r4.position.x:
					_tf_gap = 20.0
				elif _tf_r4.position.y >= _soc_r4.end.y:
					_tf_gap = _tf_r4.position.y - _soc_r4.end.y
				else:
					_tf_gap = _soc_r4.position.y - _tf_r4.end.y
			_chk("总览：配电变压器与 SOC 字盒不重叠（pin 已删，净空 ≥20px）", _tf_vis and _label_onscreen_visible(_labels_ov, "配电变压器") and not _soc_r4.intersects(_tf_r4) and _tf_gap >= 20.0, "soc=" + str(_soc_r4) + " tf=" + str(_tf_r4))
			_chk("总览：配电变压器屏内可见、不进顶栏/场景栏（90≤y≤642）", _tf_vis and _tf_sp.y >= 90.0 and _tf_sp.y <= 642.0, "render=" + str(_tf_sp))
			# v6h：宿舍单栋（A/B 已合并，campus.json dorm (132,55)），旧宿舍楼 A/B
			# 检查改为单栋宿舍结构性断言（屏内可见、不进顶栏/场景栏）。
			var _dorm_sp := Vector2.ZERO
			for _dD in _labels_ov.defs:
				if String(_dD["text"]) == "宿舍":
					_dorm_sp = (_labels_ov.camera as Camera3D).unproject_position((_dD["label"] as Label3D).position)
			_chk("总览：宿舍标签屏内可见（单栋，A/B 已合并）", _label_onscreen_visible(_labels_ov, "宿舍") and _dorm_sp.y >= 90.0 and _dorm_sp.y <= 642.0, "dorm=" + str(_dorm_sp))
			# v6h：旧一号/二号/三号教学楼已不存在，五翼为好学/立德/明德/启方/
			# 励学（campus.json，皆 88×17 h14）。v6h 总览探针（GLB 模式）：
			# 好学/立德/启方屏内可见；明德 prio 7 最低，九档全撞相邻字盒
			# 而隐藏（occ=false，非遮挡）。励学 2026-12-10 起可见：充电区
			# 标签由“充电区 · V2G”改短为“充电区”后，励学九档有一档不再
			# 撞相邻字盒（两两无重叠检查仍过，不是误显示）。旧 F3/一号锚点
			# 修补检查改为：可见三翼结构性断言（屏内可见、不进顶栏/场景栏
			# 90≤y≤642）+ 明德藏掉、励学可见。
			# 像素带待新截图后收紧。
			var _wings_ok := true
			var _wings_detail := ""
			for _wn in ["好学", "立德", "启方"]:
				var _w_sp := Vector2.ZERO
				var _w_on := _label_onscreen_visible(_labels_ov, _wn)
				for _dW in _labels_ov.defs:
					if String(_dW["text"]) == _wn:
						_w_sp = (_labels_ov.camera as Camera3D).unproject_position((_dW["label"] as Label3D).position)
				if not _w_on or _w_sp.y < 90.0 or _w_sp.y > 642.0:
					_wings_ok = false
				_wings_detail += _wn + "=" + str(_w_sp) + " "
			_chk("总览：好学/立德/启方三翼标签屏内可见", _wings_ok, _wings_detail)
			_chk("总览：明德标签藏掉、励学可见（励学九档已有一档不撞，见上注）", not _label_visible(_labels_ov, "明德") and _label_visible(_labels_ov, "励学"), "mingde=" + str(_label_visible(_labels_ov, "明德")) + " lixue=" + str(_label_visible(_labels_ov, "励学")))
			# 好学与屋顶光伏锚点几乎重合（(-14,16,-85.5) vs (-14,16.5,-85.5)，
			# 去重叠须把两者推开：v6h 只断言两盒不重叠（不写死谁上谁下、不断言
			# 旧 20px 纵向净空方向），像素带待新截图后收紧。
			var _bldA_r := Rect2()
			var _pv_r := Rect2()
			for _dB in _labels_ov.defs:
				if String(_dB["text"]) == "好学":
					_bldA_r = _labels_rect(_labels_ov, _dB)
				if String(_dB["text"]) == "屋顶光伏":
					_pv_r = _labels_rect(_labels_ov, _dB)
			_chk("总览：好学与屋顶光伏字盒不重叠", not _bldA_r.intersects(_pv_r), "haoxue=" + str(_bldA_r) + " pv=" + str(_pv_r))
			# 无新重叠：屏内可见标签两两字盒不相交——R2-T6 删 pin 后不再有
			# 任何叠放例外，SOC/变压器也须分开。其余任何一对相交即新重叠。
			var _ov_bad: Array[String] = []
			var _ov_defs: Array = []
			for _d9 in _labels_ov.defs:
				var _l9: Label3D = _d9["label"]
				if not _l9.visible:
					continue
				var _spx: Vector2 = (_labels_ov.camera as Camera3D).unproject_position(_l9.position)
				if _spx.x < 0.0 or _spx.x > 1280.0 or _spx.y < 0.0 or _spx.y > 720.0:
					continue
				_ov_defs.append(_d9)
			for _k in range(_ov_defs.size()):
				for _m in range(_k + 1, _ov_defs.size()):
					var _a1: Dictionary = _ov_defs[_k]
					var _a2: Dictionary = _ov_defs[_m]
					var _t1 := String(_a1["text"])
					var _t2 := String(_a2["text"])
					if _labels_rect(_labels_ov, _a1).intersects(_labels_rect(_labels_ov, _a2)):
						_ov_bad.append(_t1 + "/" + _t2)
			_chk("总览：屏内可见标签两两无重叠（无例外）", _ov_bad.is_empty(), "bad=[" + ", ".join(_ov_bad) + "]")
			# 附加 dist 守卫：limits 没解除时总览机位会被钳成 dist 36 的储能近拍，
			# 两标签盒不交就成了空通过；真总览 dist 380，target (−10,2,−27)。
			_chk("总览：屋顶光伏与艺体馆字盒不重叠（净空 ≥20px）", _labels_pair_clear(_labels_ov, 20.0) and absf(_main.rig.dist - 380.0) < 0.5, _labels_pair_detail(_labels_ov) + " dist=" + str(_main.rig.dist) + " target=" + str(_main.rig.target))
			_main.call("_enter_frozen", "classroom", 0.5)
			_phase = 5
		return false
	if _phase == 5:
		if _frames >= 19:
			# ---- 同上，冻结帧（总览 → 教室楼前飞行中段，09-freeze 同机位）：
			# 旧去重叠冻结帧两盒只差 16px；修后艺体馆应推到 +44 档，净空 ≥20px。
			var _labels_fz = _main.get_node("Labels")
			_labels_fz.call("_update")
			# 同总览的 dist 守卫：冻结帧 easeOutCubic(0.5)=0.875、弧线抬升后
			# dist = 380 + (38−380)×0.875 + sin(0.875π)×26 ≈ 90.70；若 limits
			# 意外钳住会变成 36，盒不交就是空通过。
			_chk("冻结帧：屋顶光伏与艺体馆字盒不重叠（净空 ≥20px）", _labels_pair_clear(_labels_fz, 20.0) and absf(_main.rig.dist - 90.70) < 1.0, _labels_pair_detail(_labels_fz) + " dist=" + str(_main.rig.dist))
			var _band_fz: Array = _labels_band_detail(_labels_fz)
			_chk("冻结帧：屏内标签渲染中心都不进顶栏/场景栏（90≤y≤642）", bool(_band_fz[0]), String(_band_fz[1]))
			# ---- 09-freeze 面板遮挡（同类旧局限）：v6h 冻结帧探针（GLB 模式）：
			# 大诚厅 occ=false、渲染中心 (1165.9,251.5) 在场景面板内，整条在面板后
			# 而隐藏；创造力中心锚点 (951.3,140.2) 在面板内，九档全撞而隐藏；
			# 好学仍在面板外可见。
			var _panel_fz: Array = _labels_panel_detail(_labels_fz)
			_chk("09-freeze：屏内可见标签无一与场景面板相交", bool(_panel_fz[0]), String(_panel_fz[1]))
			_chk("09-freeze：大诚厅标签藏掉（整条在面板后）", not _label_visible(_labels_fz, "大诚厅"), "visible=" + str(_label_visible(_labels_fz, "大诚厅")))
			_chk("09-freeze：创造力中心标签藏掉（整条在面板后）", not _label_visible(_labels_fz, "创造力中心"), "visible=" + str(_label_visible(_labels_fz, "创造力中心")))
			_chk("09-freeze：好学仍屏内可见（在面板外，未被误藏）", _label_onscreen_visible(_labels_fz, "好学"), "visible=" + str(_label_visible(_labels_fz, "好学")))
			# ---- 冻结帧屏外标签审计（x 钳制未折回的已知遗留；探针结论：不修）：
			# 修前审计（1280×720，无头探针，7 视图全量）：屏外可见共 8 条——
			# pv 二号/操场、storage 操场、classroom 操场、charge 池塘/南门、
			# freeze 宿舍楼 A/操场；锚点投影全在画面外几百～几千 px（宿舍楼 A
			# x=9135、操场 x=−284/y=741），楼根本不在本帧内。临时折回实验：
			# 折回后 freeze 4→6（宿舍楼 A 落 (1227,636)、操场落 (79,636)，
			# 双双贴底边）、classroom 0→1（操场凭空出现在内景）、pv 3→5、
			# charge 3→5——多出来的全是贴边浮标，不指向任何可见楼体；
			# y 折回不同：锚点 x 在屏内、只 y 出带，楼在帧内才值得拉回。
			# 故不修 x 折回；以下三项把审计基线锁死，防后人误修。
			# v6h 冻结帧基线（GLB 模式探针）：屏内 6 条（大美轩/大美轩南附楼/
			# 好学/屋顶光伏/立德/艺体馆），屏外可见 3 条（启方/操场 · 田径场/
			# 明德），三者锚点投影均在画面外（启方 (3983,989)、操场 (-889,625)、
			# 明德 (-386,2144)）。
			# 2026-12-10 面板批：面板底 620→640（SPBack 固定页脚）后启方掉出
			# 屏外可见——其钳制位在右缘 y636，候选盒 dy=0 为 y621–651；旧面板底
			# 620 时盒底 621 刚好擦过面板底边而可见，新面板底 640 后盒与面板相交，
			# 9 档 dy 上逃撞面板、下逃撞场景栏，全部撞上遂隐藏。屏上无变化：
			# 启方 Label3D 的 x 从不折回（只折 y），渲染始终在 x=3983 屏外，
			# 审计计的只是节点 visible 旗标。基线改为屏外可见 2 条
			#（操场 · 田径场/明德），屏内仍 6 条。
			var _fz_on := 0
			for _d5 in _labels_fz.defs:
				var _l5: Label3D = _d5["label"]
				if not _l5.visible:
					continue
				var _sp5: Vector2 = (_labels_fz.camera as Camera3D).unproject_position(_l5.position)
				if _sp5.x >= 0.0 and _sp5.x <= 1280.0 and _sp5.y >= 0.0 and _sp5.y <= 720.0:
					_fz_on += 1
			var _fz_off: Array = _offscreen_visible_texts(_labels_fz)
			# v6h 冻结帧：屏内 6 条（大美轩/大美轩南附楼/好学/屋顶光伏/立德/
			# 艺体馆），屏外可见 2 条（操场 · 田径场/明德；启方自面板底 620→640
			# 起被面板守卫藏掉，见上，屏上无变化）。
			_chk("冻结帧审计：屏内可见 6 条、屏外可见 2 条（操场 · 田径场 / 明德）", _fz_on == 6 and _fz_off == ["操场 · 田径场", "明德"], "onscreen=" + str(_fz_on) + " offscreen=" + str(_fz_off))
			var _fz_ap_out := true
			for _d6 in _labels_fz.defs:
				if _fz_off.has(String(_d6["text"])):
					var _anch6: Vector3 = _d6["anchor"]
					var _ap6: Vector2 = (_labels_fz.camera as Camera3D).unproject_position(_anch6)
					if _ap6.x >= 0.0 and _ap6.x <= 1280.0 and _ap6.y >= 0.0 and _ap6.y <= 720.0:
						_fz_ap_out = false
			_chk("冻结帧审计：屏外可见标签的锚点投影都在画面外（楼不在本帧内，不值得折回）", _fz_ap_out, "offscreen=" + str(_fz_off))
			var _fz_x_ok := true
			for _d7 in _labels_fz.defs:
				var _l7: Label3D = _d7["label"]
				if not _l7.visible:
					continue
				var _rp7: Vector2 = (_labels_fz.camera as Camera3D).unproject_position(_l7.position)
				if _rp7.x < 0.0 or _rp7.x > 1280.0 or _rp7.y < 0.0 or _rp7.y > 720.0:
					continue
				var _anch7: Vector3 = _d7["anchor"]
				var _ap7: Vector2 = (_labels_fz.camera as Camera3D).unproject_position(_anch7)
				if absf(_rp7.x - _ap7.x) >= 1.0:
					_fz_x_ok = false
			_chk("冻结帧审计：屏内标签渲染 x = 锚点投影 x（x 未折回，无边角浮标）", _fz_x_ok, "")
			# 04-charge 放到新 phase 再量：切场景后等 4 帧再量（与储能标签同理），
			# 04 用 shots_all.sh 的 hour=18。
			_main.hour = 18.0
			_main.call("_restore_scene_state")
			_main.call("_enter_instant", "charge")
			_phase = 6
		return false
	if _phase == 6:
		if _frames >= 23:
			# ---- 04-charge 面板遮挡（同类旧局限）：v6h 充电区机位探针（GLB 模式）：
			# 好学 occ=true 被遮挡而隐藏；配电房 / 配电变压器 / 储能 SOC 整条在
			# 面板后（overlap 1.0/0.97/1.0）；创造力中心锚点 (966.9,120.8) 在面板内，
			# 9 档全撞而隐藏；修后五者都应隐藏。明德是充电区机位下五翼唯一可见
			# 的标签，充电区仍在面板外可见。
			var _labels_ch = _main.get_node("Labels")
			_labels_ch.call("_update")
			var _panel_ch: Array = _labels_panel_detail(_labels_ch)
			_chk("04-charge：屏内可见标签无一与场景面板相交", bool(_panel_ch[0]), String(_panel_ch[1]))
			_chk("04-charge：好学标签藏掉（充电区机位下被遮挡，occ=true）", not _label_visible(_labels_ch, "好学"), "visible=" + str(_label_visible(_labels_ch, "好学")))
			_chk("04-charge：明德仍屏内可见（充电区机位下五翼唯一可见）", _label_onscreen_visible(_labels_ch, "明德"), "visible=" + str(_label_visible(_labels_ch, "明德")))
			_chk("04-charge：配电房标签藏掉（整条在面板后）", not _label_visible(_labels_ch, "配电房"), "visible=" + str(_label_visible(_labels_ch, "配电房")))
			_chk("04-charge：配电变压器标签藏掉（整条在面板后）", not _label_visible(_labels_ch, "配电变压器"), "visible=" + str(_label_visible(_labels_ch, "配电变压器")))
			_chk("04-charge：储能 SOC 标签藏掉（整条在面板后）", not _soc_visible(_labels_ch), "visible=" + str(_soc_visible(_labels_ch)))
			_chk("04-charge：创造力中心标签藏掉（面板加宽后字盒右缘 880 跨进面板左缘 868，9 档全撞）", not _label_visible(_labels_ch, "创造力中心"), "visible=" + str(_label_visible(_labels_ch, "创造力中心")))
			_chk("04-charge：充电区仍屏内可见（在面板外，未被误藏）", _label_onscreen_visible(_labels_ch, "充电区"), "visible=" + str(_label_visible(_labels_ch, "充电区")))
			var _band_ch: Array = _labels_band_detail(_labels_ch)
			_chk("04-charge：屏内标签渲染中心都不进顶栏/场景栏（90≤y≤642）", bool(_band_ch[0]), String(_band_ch[1]))
			# ---- 04-charge ABC 打开放到新 phase 再量：ABC 打开会把场景面板顶到 y452，
			# 切面板后等 4 帧再量（与切场景同理）。
			(_main.get_node("UI/ABCPanel") as Control).visible = true
			_main.get_node("UI").call("layout_panels")
			_phase = 7
		return false
	if _phase == 7:
		if _frames >= 27:
			# ---- 04-charge ABC 打开（本轮主修）：ABC rect (588,60,680,380) 与场景面板
			# 同一模式作碰撞区。v6h 充电区 ABC 打开态屏内可见 3 条（南门/操场 · 田径场/
			# 明德），其中明德走 +22 档下移（y145.6→167.6）避开 ABC 矩形；好学仍被
			# 遮挡而隐藏，创造力中心/配电房/配电变压器/储能 SOC 在 ABC 矩形里藏掉，
			# 充电区字盒改短后仍跨进 ABC 左缘 588 也藏掉。场景面板（已下移）
			# 也仍无相交。
			# v6h 换模型修复轮（充电区机位 dist 30→15、相机 (59.4,7.6,101.1)→
			# (51.6,5.3,88.4)，出南侧林带）：操场 · 田径场改藏——新机位下相机到
			# 操场锚点 (-109,5,-18) 的射线在明德西端面 x=-58 处过 z≈15.6（明德
			# z -1..16、高 14），正穿楼体、被遮挡（occ=true）；旧机位同射线过
			# z≈18.1 才绕过楼角。是机位拉近后的真实遮挡，不是 ABC/面板误藏，
			# 屏内可见改 2 条（南门/明德）。
			var _labels_ab = _main.get_node("Labels")
			_labels_ab.call("_update")
			var _abc_ch: Array = _labels_abc_detail(_labels_ab)
			_chk("04-charge ABC 打开：屏内可见标签无一与 ABC 面板相交", bool(_abc_ch[0]), String(_abc_ch[1]))
			var _panel_ab: Array = _labels_panel_detail(_labels_ab)
			_chk("04-charge ABC 打开（双开）：屏内可见标签无一与场景面板相交", bool(_panel_ab[0]), String(_panel_ab[1]))
			_chk("04-charge ABC 打开：好学标签藏掉（充电区机位下被遮挡，occ=true）", not _label_visible(_labels_ab, "好学"), "visible=" + str(_label_visible(_labels_ab, "好学")))
			_chk("04-charge ABC 打开：明德仍屏内可见（走 +22 档下移，避开 ABC 矩形）", _label_onscreen_visible(_labels_ab, "明德"), "visible=" + str(_label_visible(_labels_ab, "明德")))
			_chk("04-charge ABC 打开：创造力中心标签藏掉（在 ABC 矩形里）", not _label_visible(_labels_ab, "创造力中心"), "visible=" + str(_label_visible(_labels_ab, "创造力中心")))
			_chk("04-charge ABC 打开：配电房标签藏掉（在 ABC 矩形里）", not _label_visible(_labels_ab, "配电房"), "visible=" + str(_label_visible(_labels_ab, "配电房")))
			_chk("04-charge ABC 打开：配电变压器标签藏掉（在 ABC 矩形里）", not _label_visible(_labels_ab, "配电变压器"), "visible=" + str(_label_visible(_labels_ab, "配电变压器")))
			_chk("04-charge ABC 打开：储能 SOC 标签藏掉（在 ABC 矩形里）", not _soc_visible(_labels_ab), "visible=" + str(_soc_visible(_labels_ab)))
			_chk("04-charge ABC 打开：操场 · 田径场藏掉（新机位下被明德西端遮挡，occ=true，见上注）", not _label_visible(_labels_ab, "操场 · 田径场"), "visible=" + str(_label_visible(_labels_ab, "操场 · 田径场")))
			_chk("04-charge ABC 打开：充电区标签藏掉（在 ABC 矩形里，ABC 加宽后左缘 588）", not _label_visible(_labels_ab, "充电区"), "visible=" + str(_label_visible(_labels_ab, "充电区")))
			var _band_ab: Array = _labels_band_detail(_labels_ab)
			_chk("04-charge ABC 打开：屏内标签渲染中心都不进顶栏/场景栏（90≤y≤642）", bool(_band_ab[0]), String(_band_ab[1]))
			# ---- 16 双开溢出修补：场景面板内容包进 SPMain/SPScroll（滚动方案）----
			# 根因：双开时 layout_panels 只给场景面板 192px 锚高（顶 452、底 644），
			# 但充电面板内容最小高约 500px；Control 的 rect 会被内容最小高撑大，
			# 面板背景与行一直画到视口底边之外，「车辆 3」行被截、导航「配电房」
			# 被半遮。修后面板 rect 就是 452–644，超出的内容在 SPMain/SPScroll 里滚，
			# 不再撑大面板；单开排版一行未动（内容未超高时不出现滚动条）。
			# 本轮底缘 -84→-76（底 636→644）：字号 18px 后“车辆 1”行底正好压在
			# 旧底缘上被切一半，多 8px 才能完整露出；折叠口最终由 snap 收到行边界。
			var _sp7: Control = _main.get_node("UI/ScenePanel")
			var _r7: Rect2 = _sp7.get_global_rect()
			# 进场缩放要折算：phase 7 在 ABC 打开后 4 帧量，此时场景面板 180ms
			# scale 0.95→1.0 动效可能还在跑（CI 量到 scale 0.981：宽 353.2、高
			# 180.5，右缘不动、顶边不动）；终态 400×192，量值按当前 scale 折算。
			var _s7: Vector2 = _sp7.scale
			_chk("16 双开：场景面板 rect 顶 452 / 底 644（不被内容最小高撑大，进场缩放已折算）", absf(_r7.position.y - 452.0) < 1.5 and absf(_r7.size.y - 192.0 * _s7.y) < 1.5 and absf(_r7.size.x - 400.0 * _s7.x) < 1.5, str(_r7) + " scale=" + str(_s7))
			_chk("16 双开：场景面板底边在场景栏顶 652 之上（不盖底部导航）", _r7.end.y < 652.0, str(_r7))
			var _sc7 = _sp7.get_node_or_null("SPMain/SPScroll") as ScrollContainer
			var _vb7 = _sp7.get_node_or_null("SPMain/SPScroll/VBox") as VBoxContainer
			var _vb7_min := _vb7.get_combined_minimum_size().y if _vb7 != null else -1.0
			_chk("16 双开：SPMain/SPScroll 在场且内容高于面板（可滚动）", _sc7 != null and _vb7 != null and _vb7_min > _r7.size.y, "vbox_min=" + str(_vb7_min) + " panel_h=" + str(_r7.size.y))
			# 「车辆 3」行滚到底可见：滚到最大时该行底边仍在面板底边之上、顶边
			# 在面板顶边之下（纯算术，不依赖下一帧排版：子节点随 scroll 上移恰好一个 scroll 值）。
			var _row7: Control = null
			for _ch7 in _main.panel.live_box.get_children():
				if _ch7 is HBoxContainer and (_ch7 as HBoxContainer).get_child_count() > 0:
					var _k7 := (_ch7 as HBoxContainer).get_child(0) as Label
					if _k7 != null and String(_k7.text).begins_with("车辆 3"):
						_row7 = _ch7 as Control
			# 「车辆 3」行够得着：滚 need px 后其底边进面板底边、顶边仍在面板顶边
			# 之下；need ≤ 最大可滚偏移即滚得到。注意滚动条 max_value 含 page，
			# 最大可滚偏移 = max_value − page（不是 max_value 本身）；行在内容
			# 中部（offset 约 200/534），滚到底反而会把它顶出面板上方，须按 need 算。
			var _bar7 = _sc7.get_v_scroll_bar() if _sc7 != null else null
			var _max7: float = (_bar7.max_value - _bar7.page) if _bar7 != null else -1.0
			_chk("16 双开：内容可滚动（最大可滚偏移 >0）", _max7 > 0.0, "max_value=" + str(_bar7.max_value if _bar7 != null else -1.0) + " page=" + str(_bar7.page if _bar7 != null else -1.0) + " offset=" + str(_max7))
			var _need7: float = (_row7.get_global_rect().end.y - _r7.end.y) if _row7 != null else -1.0
			_chk("16 双开：「车辆 3」行滚 need px 后完整在面板内（不再被截）", _row7 != null and _need7 >= 0.0 and _need7 <= _max7 and _row7.get_global_rect().position.y - _need7 >= _r7.position.y - 1.0, "row=" + str(_row7.get_global_rect() if _row7 != null else Rect2()) + " need=" + str(_need7) + " max_off=" + str(_max7) + " panel=" + str(_r7))
			# ---- 折叠口对齐（本轮修补）：snap 后底缘必须落在叶子行边界上，
			# 任何叶子行不得被底缘从中间切开（充电区“车辆 1”行只剩上半截即回归）。
			# 同步调一次 _apply_fold_snap（deferred 版 0.35s 后才跑，phase 7 量时未必已跑）；
			# 用它返回的收底后可见高作折叠口（同帧读 scroll.size 可能还是旧值）。
			var _snap7 := float(_sp7.call("_apply_fold_snap"))
			var _sc7b = _sp7.get_node_or_null("SPMain/SPScroll") as ScrollContainer
			var _vb7b = _sp7.get_node_or_null("SPMain/SPScroll/VBox") as VBoxContainer
			var _live7b = _sp7.get_node_or_null("SPMain/SPScroll/VBox/SPLive") as VBoxContainer
			var _r7b: Rect2 = _sp7.get_global_rect()
			var _vis7b: float = _snap7 if _snap7 > 0.0 else (_sc7b.size.y if _sc7b != null else -1.0)
			var _cut7 := 0
			var _shown7 := 0
			if _vb7b != null:
				for _c7 in _vb7b.get_children():
					var _cc7 := _c7 as Control
					if _cc7 == null or not _cc7.visible or _cc7.size.y <= 0.0:
						continue
					if _cc7 == _live7b:
						for _r7c in _cc7.get_children():
							var _rr7 := _r7c as Control
							if _rr7 == null or not _rr7.visible or _rr7.size.y <= 0.0:
								continue
							var _top7 := _cc7.position.y + _rr7.position.y
							var _bot7 := _top7 + _rr7.size.y
							if _top7 < _vis7b - 0.5 and _bot7 > _vis7b + 0.5:
								_cut7 += 1
							elif _bot7 <= _vis7b + 0.5:
								_shown7 += 1
					else:
						var _top7 := _cc7.position.y
						var _bot7 := _top7 + _cc7.size.y
						if _top7 < _vis7b - 0.5 and _bot7 > _vis7b + 0.5:
							_cut7 += 1
						elif _bot7 <= _vis7b + 0.5:
							_shown7 += 1
			_chk("16 双开：snap 后无叶子行被底缘切开", _cut7 == 0 and _shown7 > 0, "cut=" + str(_cut7) + " shown=" + str(_shown7) + " vis_h=" + str(_vis7b))
			_chk("16 双开：snap 后面板顶仍为 452、底仍在场景栏顶 652 之上", absf(_r7b.position.y - 452.0) < 1.5 and _r7b.end.y < 652.0, str(_r7b))
			# 总览 ABC 打开放到新 phase 再量：先关 ABC、回总览（_restore_scene_state
			# 解除近拍 rig limits + 藏场景面板，见 phase 3 同款陷阱），切场景后等 4 帧。
			(_main.get_node("UI/ABCPanel") as Control).visible = false
			_main.get_node("UI").call("layout_panels")
			_main.call("_restore_scene_state")
			(_main.get_node("UI/ScenePanel") as Control).visible = false
			_main.call("_enter_instant", "overview")
			_phase = 8
		return false
	if _phase == 8:
		if _frames >= 31:
			# 总览无场景面板：ABC 单开，rect 同为 (588,60,680,380)。
			(_main.get_node("UI/ABCPanel") as Control).visible = true
			_main.get_node("UI").call("layout_panels")
			_phase = 9
		return false
	if _phase == 9:
		if _frames >= 35:
			# ---- 总览 ABC 打开（本轮主修，标签最密的一处）：v6h 总览屏内可见
			# 18 条，其中 9 条在 ABC 矩形附近（好学/立德/启方/创造力中心/餐厅/
			# 配电房/宿舍/储能 SOC/配电变压器）；修后 7 条藏掉（好学/立德/启方/
			# 创造力中心/餐厅/配电房在 ABC 矩形里；宿舍 0 档撞 ABC 底边、+22/+44
			# 档撞 SOC 字盒、+66/+88 档撞配电变压器字盒，9 档全撞而隐藏），
			# 储能 SOC 与配电变压器各走 +88 档逃到 ABC 底边之下（SOC y425→469、
			# 配电变压器 y432.9→520.9，字盒顶均 ≥ ABC 底 440），ABC 打开态屏内
			# 可见 6 条（SOC/充电区/南门/操场 · 田径场/艺体馆/配电变压器）。
			var _labels_ov2 = _main.get_node("Labels")
			_labels_ov2.call("_update")
			var _abc_ov: Array = _labels_abc_detail(_labels_ov2)
			_chk("总览 ABC 打开：屏内可见标签无一与 ABC 面板相交", bool(_abc_ov[0]), String(_abc_ov[1]))
			_chk("总览 ABC 打开：好学标签藏掉（在 ABC 矩形里）", not _label_visible(_labels_ov2, "好学"), "visible=" + str(_label_visible(_labels_ov2, "好学")))
			_chk("总览 ABC 打开：立德标签藏掉（在 ABC 矩形里）", not _label_visible(_labels_ov2, "立德"), "visible=" + str(_label_visible(_labels_ov2, "立德")))
			_chk("总览 ABC 打开：创造力中心标签藏掉（在 ABC 矩形里）", not _label_visible(_labels_ov2, "创造力中心"), "visible=" + str(_label_visible(_labels_ov2, "创造力中心")))
			_chk("总览 ABC 打开：餐厅标签藏掉（在 ABC 矩形里）", not _label_visible(_labels_ov2, "餐厅"), "visible=" + str(_label_visible(_labels_ov2, "餐厅")))
			_chk("总览 ABC 打开：配电房标签藏掉（在 ABC 矩形里）", not _label_visible(_labels_ov2, "配电房"), "visible=" + str(_label_visible(_labels_ov2, "配电房")))
			_chk("总览 ABC 打开：配电变压器仍屏内可见（走 +88 档逃到 ABC 底边之下，未被误藏）", _label_onscreen_visible(_labels_ov2, "配电变压器"), "visible=" + str(_label_visible(_labels_ov2, "配电变压器")))
			var _soc_sp2 := _soc_sp(_labels_ov2)
			# v6h 换模型：像素带待新截图后收紧——此处只断言结构性结论：SOC 未被
			# 藏掉而是走档位逃到 ABC 底边之下（ABC 底 440，中心 y≥445）、屏内可见、
			# 不进顶栏/场景栏（90≤y≤642）。不写死旧 455–485 区间。
			_chk("总览 ABC 打开：储能 SOC 逃到 ABC 底边之下（屏内可见、y≥445）", _soc_onscreen_visible(_labels_ov2) and _soc_sp2.y >= 445.0 and _soc_sp2.y <= 642.0, "y=" + str(_soc_sp2.y))
			# v6h 总览 ABC 打开：启方在 ABC 矩形里藏掉；宿舍 0 档撞 ABC 底边、
			# 逃逸档撞 SOC/配电变压器字盒，9 档全撞而隐藏（见上）。
			_chk("总览 ABC 打开：启方标签藏掉（在 ABC 矩形里）", not _label_visible(_labels_ov2, "启方"), "visible=" + str(_label_visible(_labels_ov2, "启方")))
			_chk("总览 ABC 打开：宿舍标签藏掉（逃逸档与 SOC/配电变压器字盒相撞，9 档全撞）", not _label_visible(_labels_ov2, "宿舍"), "visible=" + str(_label_visible(_labels_ov2, "宿舍")))
			var _band_ov2: Array = _labels_band_detail(_labels_ov2)
			_chk("总览 ABC 打开：屏内标签渲染中心都不进顶栏/场景栏（90≤y≤642）", bool(_band_ov2[0]), String(_band_ov2[1]))
			# 关闭 ABC：总览应恢复 19 条（v6h 总览基线 18 条 + 励学现可见，见总览
			# 明德/励学注；关上面板不误藏的回归对照）。
			(_main.get_node("UI/ABCPanel") as Control).visible = false
			_main.get_node("UI").call("layout_panels")
			_labels_ov2.call("_update")
			var _n_back := 0
			for _d4 in _labels_ov2.defs:
				var _l4: Label3D = _d4["label"]
				if not _l4.visible:
					continue
				var _sp4: Vector2 = (_labels_ov2.camera as Camera3D).unproject_position(_l4.position)
				if _sp4.x >= 0.0 and _sp4.x <= 1280.0 and _sp4.y >= 0.0 and _sp4.y <= 720.0:
					_n_back += 1
			_chk("总览 ABC 关闭后：屏内可见恢复 19 条（v6h 总览基线 18 + 励学）", _n_back == 19, "onscreen=" + str(_n_back))
			# 动效闪现放到新 phase 再量：进储能场景、等 4 帧让面板排版定型。
			_main.call("_restore_scene_state")
			(_main.get_node("UI/ABCPanel") as Control).visible = false
			_main.get_node("UI").call("layout_panels")
			_main.call("_enter_instant", "storage")
			_phase = 10
		return false
	if _phase == 10:
		if _frames >= 39:
			# ---- 场景面板进场动效（180ms scale 0.95→1.0，origin 右缘）：
			# 动效期间 get_global_rect() 比终态小一圈（左缘 +18px、底边 −28px），
			# 修前标签按实时 rect 碰撞，终态应藏掉的可能先可见、下一轮 _update
			# 才藏掉（闪现约 150ms）。修后 labels.gd 用 _final_rect（终态 rect）
			# 碰撞，动效中与终态的可见集合应一致。直接置 scale 0.95 模拟动效中段
			#（与 _play_enter 同值同 pivot；真 tween 的时序不等，机制等价），
			# 不等真 tween 跑完，免得帧预算超 60。
			var _labels_an = _main.get_node("Labels")
			var _p_an: Control = _main.get_node("UI/ScenePanel")
			_p_an.pivot_offset = Vector2(_p_an.size.x, 0)
			_p_an.scale = Vector2(0.95, 0.95)
			var _fr_an = _labels_an.call("_final_rect", _p_an)
			_labels_an.call("_update")
			var _mid_an: Array = _vis_set(_labels_an)
			_p_an.scale = Vector2.ONE
			var _fin_rect_an: Rect2 = _p_an.get_global_rect()
			_labels_an.call("_update")
			var _fin_an: Array = _vis_set(_labels_an)
			_chk("场景面板动效中：_final_rect(0.95) = 终态 rect（±1px）", _fr_an is Rect2 and _rect_close(_fr_an, _fin_rect_an, 1.0), "mid=" + str(_fr_an) + " fin=" + str(_fin_rect_an))
			_chk("场景面板动效中：标签可见集合与终态一致（无闪现）", _mid_an == _fin_an, "mid=" + str(_mid_an) + " fin=" + str(_fin_an))
			_chk("场景面板动效中：储能 SOC 终态仍可见（未被终态 rect 误藏）", _fin_an.has("[soc]"), "fin=" + str(_fin_an))
			# ABC 动效放到新 phase 再量：打开 ABC、等 4 帧让面板排版定型。
			(_main.get_node("UI/ABCPanel") as Control).visible = true
			_main.get_node("UI").call("layout_panels")
			_phase = 11
		return false
	if _phase == 11:
		if _frames >= 43:
			# ---- ABC 面板进场动效（同 180ms scale 0.95→1.0，origin 右缘）：
			# 动效期间 rect 左缘 +27px、底边 −19px；修前储能 ABC 打开态 SOC 标签
			# 终态 overlap 仅 0.09，动效中段实测会闪现（mid 含 SOC、fin 不含）。
			# 修后 _final_rect 碰撞，mid 与 fin 应一致、SOC 动效中也不出现。
			# ABC 是直接置 visible（?abc=1 同款，不走进入 tween），无真 tween 在跑。
			var _labels_ab2 = _main.get_node("Labels")
			var _a_an: Control = _main.get_node("UI/ABCPanel")
			_a_an.pivot_offset = Vector2(_a_an.size.x, 0)
			_a_an.scale = Vector2(0.95, 0.95)
			var _fr_ab = _labels_ab2.call("_final_rect", _a_an)
			_labels_ab2.call("_update")
			var _mid_ab: Array = _vis_set(_labels_ab2)
			_a_an.scale = Vector2.ONE
			var _fin_rect_ab: Rect2 = _a_an.get_global_rect()
			_labels_ab2.call("_update")
			var _fin_ab: Array = _vis_set(_labels_ab2)
			_chk("ABC 面板动效中：_final_rect(0.95) = 终态 rect（±1px）", _fr_ab is Rect2 and _rect_close(_fr_ab, _fin_rect_ab, 1.0), "mid=" + str(_fr_ab) + " fin=" + str(_fin_rect_ab))
			_chk("ABC 面板动效中：标签可见集合与终态一致（无闪现）", _mid_ab == _fin_ab, "mid=" + str(_mid_ab) + " fin=" + str(_fin_ab))
			_chk("ABC 面板动效中：储能 SOC 不闪现（终态藏掉，动效中也不出现）", not _mid_ab.has("[soc]"), "mid=" + str(_mid_ab))
			_chk("ABC 面板动效终态：储能场景 ABC 打开态屏内可见 0 条（与 v6h 探针一致）", _fin_ab == [], "fin=" + str(_fin_ab))
			# ---- T2 变压器近景放到新 phase 再量：先关 ABC、回总览（_restore_scene_state
			# 解除储能区 rig limits + 藏场景面板，见 phase 3 同款陷阱），置 _close_cam
			# 再 _enter_instant("overview")，等 4 帧让 rig._process 按放宽 limits 定位后再量。
			(_main.get_node("UI/ABCPanel") as Control).visible = false
			_main.get_node("UI").call("layout_panels")
			_main.call("_restore_scene_state")
			(_main.get_node("UI/ScenePanel") as Control).visible = false
			_main._close_cam = true
			_main.call("_enter_instant", "overview")
			_phase = 12
		return false
	if _phase == 12:
		if _frames >= 47:
			# ---- T2 变压器近景（总览全景验收待确认项 1b6fee23）----
			# v6h：变压器无 Blender 件（campus_builder §6 缺口），始终程序化；
			# overview-v6h.glb 内无 TF/Fence 节点（9918 节点实查为零），旧围栏
			# 12 立柱 + 8 横杆检查整段删除，改查程序化箱体几何（campus_builder
			# _build_transformer）：基座 6.5×0.4×4.5（中心 y 0.2）、箱体
			# 5.6×3.4×3.6（中心 y 2.0）、3 绝缘子（中心 y 4.3、高 1.2、顶 4.9）。
			var _rig12 = _main.rig
			_chk("T2 近景机位：dist 14m（不是总览 380m）", absf(_rig12.dist - 14.0) < 0.01, str(_rig12.dist))
			_chk("T2 近景机位：目标箱体中心 (140, 2.0, 38)", _rig12.target.is_equal_approx(Vector3(140.0, 2.0, 38.0)), str(_rig12.target))
			# v6h 换模型修复轮：旧机位 az 0.73/el 0.29（东南侧）算出的相机
			# (148.9, 6.0, 48.0) 落在新宿舍楼体内（x 110.5–153.5、z 47.5–62.5、
			# 高 14），17 图全黑；改从正北看，az PI、el 0.35，相机 (140, 6.8, 25.3)。
			_chk("T2 近景机位：正北侧 az≈PI / el≈0.35", absf(_rig12.az - PI) < 0.01 and absf(_rig12.el - 0.35) < 0.01, "az=" + str(_rig12.az) + " el=" + str(_rig12.el))
			var _cam12: Camera3D = _main.rig as Camera3D
			# 程序化变压器组在场、位置 (140,0,38)：GLB/回退两分支共用（变压器
			# 始终程序化，与 overview GLB 是否加载无关）。
			var _tf12: Node3D = _main.campus.transformer_group
			_chk("T2：程序化变压器组在场、位置 (140,0,38)", _tf12 != null and _tf12.global_position.is_equal_approx(Vector3(140.0, 0.0, 38.0)), str(_tf12))
			# 基座/箱体/绝缘子实测几何：按网格尺寸在 transformer_group 子节点里找，
			# 不写死节点名（程序化件无稳定命名）。
			var _tf_base: MeshInstance3D = null
			var _tf_body: MeshInstance3D = null
			var _tf_ins_n := 0
			var _tf_ins_ok := true
			if _tf12 != null:
				for _tc in _tf12.get_children():
					var _tm := _tc as MeshInstance3D
					if _tm == null or _tm.mesh == null:
						continue
					if _tm.mesh is BoxMesh and (_tm.mesh as BoxMesh).size.is_equal_approx(Vector3(6.5, 0.4, 4.5)):
						_tf_base = _tm
					elif _tm.mesh is BoxMesh and (_tm.mesh as BoxMesh).size.is_equal_approx(Vector3(5.6, 3.4, 3.6)):
						_tf_body = _tm
					elif _tm.mesh is CylinderMesh:
						_tf_ins_n += 1
						if absf(_tm.position.y - 4.3) >= 0.01 or absf((_tm.mesh as CylinderMesh).height - 1.2) >= 0.01:
							_tf_ins_ok = false
			_chk("T2：基座 6.5×0.4×4.5 在场、中心 y 0.2（贴地、不埋地、不悬空）", _tf_base != null and absf(_tf_base.position.y - 0.2) < 0.01, str(_tf_base.position if _tf_base != null else "null"))
			_chk("T2：箱体 5.6×3.4×3.6 在场、中心 y 2.0（底 0.3 落在基座顶 0.4 内）", _tf_body != null and absf(_tf_body.position.y - 2.0) < 0.01, str(_tf_body.position if _tf_body != null else "null"))
			_chk("T2：绝缘子 3 个、中心 y 4.3、高 1.2（顶 4.9）", _tf_ins_n == 3 and _tf_ins_ok, "n=" + str(_tf_ins_n))
			# 基座完整包住箱体：基座 x 136.75–143.25 / z 35.75–40.25，箱体
			# x 137.2–142.8 / z 36.2–39.8，四边净空各 0.45m（基座边比箱体边
			# 各外伸 0.45m）。基座/箱体均为 transformer_group 的子节点，局部
			# x/z 均为 0，故 global_position.x/z 相同，净空 = 半尺寸之差。
			var _clr_x0 := (_tf_body.global_position.x - 2.8) - (_tf_base.global_position.x - 3.25) if _tf_base != null and _tf_body != null else -1.0
			var _clr_x1 := (_tf_base.global_position.x + 3.25) - (_tf_body.global_position.x + 2.8) if _tf_base != null and _tf_body != null else -1.0
			var _clr_z0 := (_tf_body.global_position.z - 1.8) - (_tf_base.global_position.z - 2.25) if _tf_base != null and _tf_body != null else -1.0
			var _clr_z1 := (_tf_base.global_position.z + 2.25) - (_tf_body.global_position.z + 1.8) if _tf_base != null and _tf_body != null else -1.0
			_chk("T2：基座完整包住箱体（四边净空各 0.45m）", _tf_base != null and _tf_body != null and absf(_clr_x0 - 0.45) < 0.01 and absf(_clr_x1 - 0.45) < 0.01 and absf(_clr_z0 - 0.45) < 0.01 and absf(_clr_z1 - 0.45) < 0.01, "clr=" + str([_clr_x0, _clr_x1, _clr_z0, _clr_z1]))
			# 近景取景：基座四角、箱体顶角、绝缘子顶（y 4.9）全在屏内；基座南沿
			# 屏上跨度 >250px（变压器不是远处小点，是可看清的近景）。
			var _frame_pts: Array = [Vector3(136.75, 0.0, 35.75), Vector3(143.25, 0.0, 35.75), Vector3(136.75, 0.4, 40.25), Vector3(143.25, 0.4, 40.25), Vector3(137.2, 3.7, 36.2), Vector3(142.8, 3.7, 39.8), Vector3(140.0, 4.9, 38.0)]
			var _frame_ok := true
			var _frame_detail := ""
			for _fp in _frame_pts:
				var _sp12: Vector2 = _cam12.unproject_position(_fp)
				if _sp12.x < 0.0 or _sp12.x > 1280.0 or _sp12.y < 0.0 or _sp12.y > 720.0:
					_frame_ok = false
					_frame_detail += str(_fp) + "->" + str(_sp12) + " "
			_chk("T2 近景：基座四角 + 箱体顶角 + 绝缘子顶全在屏内", _frame_ok, _frame_detail)
			var _s_a: Vector2 = _cam12.unproject_position(Vector3(136.75, 0.2, 40.25))
			var _s_b: Vector2 = _cam12.unproject_position(Vector3(143.25, 0.2, 40.25))
			_chk("T2 近景：基座南沿屏上跨度 >250px（可看清，非远处小点）", _s_a.distance_to(_s_b) > 250.0, "span=" + str(_s_a.distance_to(_s_b)) + " a=" + str(_s_a) + " b=" + str(_s_b))
			# overview-v6h.glb 已加载且可见（GLB 分支；回退分支跳过，CI 跑 GLB 路径）。
			var _glb12: bool = GlbLoader.was_loaded("overview")
			var _ov12 = _main.get_node_or_null("Campus/OverviewGLB")
			if _glb12:
				_chk("T2：总览 GLB 已接管（OverviewGLB 在场）", _ov12 != null, "node=" + str(_ov12))
				_chk("总览 GLB：overview-v6h.glb 已加载且可见", _ov12 != null and (_ov12 as Node3D).visible, "visible=" + str((_ov12 as Node3D).visible if _ov12 != null else "null"))
			if not _glb12:
				print("T2-SKIP: overview-v6h.glb 未加载（本地无头未 --import），总览 GLB 检查跳过，CI 跑 GLB 路径")
			# ---- 变压器近景 ?close=1 隐藏 V2G 弧线（17 图左草地横线）----
			# 17-transformer-closeup.png 里左草地的细橙色横线是弧线远段：
			# 近景机位下贝塞尔后半程恰成水平细线，初看像 stray 光效。
			# 只藏近景：_transformer_closeup 只在 _enter_instant("overview")
			# 的 close 分支置起，进场景/回总览即清；总览与充电区的弧线
			# 门控（7.5<hour<17.5、pv_factor>0.30）一行不动。
			# 此时态：_close_cam=true、已 _enter_instant("overview")、
			# active_scene=""、hour 9 晴天（弧线本应显示的阳性条件）。
			# 注意：_enter_instant("overview") 的总览分支不赋值 active_scene，
			# 前面的 phase 把它留在了 "storage"；真实 17 截图流是全新加载、
			# active_scene 本就是 ""，这里按既有弧线门控检查的写法显式置 ""。
			_main.active_scene = ""
			_main.hour = 9.0
			_main.set_weather("sunny")
			_main.call("_update_visuals", _main.sim.state_at(_main.hour), 0.016)
			_chk("变压器近景：近景标志置起", _main._transformer_closeup, str(_main._transformer_closeup))
			_chk("变压器近景：V2G 弧线整组隐藏", not _main.chg_detail.visible, str(_main.chg_detail.visible))
			_chk("变压器近景：弧线流光点不在树上可见", not (_main.chg_detail.arc_dots[0] as MeshInstance3D).is_visible_in_tree(), "")
			_chk("变压器近景：弧线基线不在树上可见", not (_main.chg_detail.arc_segs[0] as MeshInstance3D).is_visible_in_tree(), "")
			# 回总览正常机位：标志清掉、弧线回来（不粘滞）。
			_main._close_cam = false
			_main.call("_restore_scene_state")
			_main.call("_enter_instant", "overview")
			_main.call("_update_visuals", _main.sim.state_at(_main.hour), 0.016)
			_chk("回总览：近景标志清掉", not _main._transformer_closeup, str(_main._transformer_closeup))
			_chk("回总览：V2G 弧线重新显示", _main.chg_detail.visible, str(_main.chg_detail.visible))
			_chk("回总览：弧线流光点重新显示", (_main.chg_detail.arc_dots[0] as MeshInstance3D).visible, "")
			# _close_cam 常驻也不误藏充电区：带 close 进充电区，标志应清、弧线仍在。
			_main._close_cam = true
			_main.call("_enter_instant", "charge")
			_main.call("_update_visuals", _main.sim.state_at(_main.hour), 0.016)
			_chk("充电区（带 close）：近景标志清掉", not _main._transformer_closeup, str(_main._transformer_closeup))
			_chk("充电区（带 close）：V2G 弧线仍显示", _main.chg_detail.visible, str(_main.chg_detail.visible))
			_main._close_cam = false
			# ---- v6h 换模型修复轮：机位/视线/云/移树（本轮新增断言）----
			# 口径：机位按 CameraRig 同式由 (az,el,dist,target) 算；楼体盒用
			# v6h .blend 实测（宿舍顶取 14m，不是 campus.json 的 12m；配电房
			# 高 8.15m 含屋顶板）。树距用视线段到树干竖线（0–12m）的最近距离。
			var _bld12: Array[AABB] = [
				AABB(Vector3(110.5, 0, 47.5), Vector3(43, 14, 15)), # 宿舍
				AABB(Vector3(96.5, 0, -75), Vector3(55, 14, 50)), # 报告厅
				AABB(Vector3(94, 0, -132.5), Vector3(60, 11, 55)), # 餐厅
				AABB(Vector3(117, 0, 33), Vector3(16, 8.15, 10)), # 配电房
				AABB(Vector3(18, 0, -128), Vector3(28, 32, 28)), # 塔
				AABB(Vector3(-156, 0, -128), Vector3(100, 11, 16)), # 艺体馆
			]
			var _sto_box12 := AABB(Vector3(103.7, 0, 36), Vector3(8.6, 5.1, 4))
			var _tf_box12 := AABB(Vector3(136.75, 0, 35.75), Vector3(6.5, 5.43, 4.5))
			var _cam_pos12 := func(cam: Dictionary) -> Vector3:
				var _ct: Array = cam["target"]
				return Vector3(
					float(_ct[0]) + float(cam["dist"]) * cos(float(cam["el"])) * sin(float(cam["az"])),
					float(_ct[1]) + float(cam["dist"]) * sin(float(cam["el"])),
					float(_ct[2]) + float(cam["dist"]) * cos(float(cam["el"])) * cos(float(cam["az"])))
			var _in_bld12 := func(p: Vector3) -> String:
				for _bb in _bld12:
					if (_bb as AABB).has_point(p):
						return "in-building"
				return ""
			var _sight_clear12 := func(a: Vector3, b: Vector3) -> String:
				for _bb in _bld12:
					if (_bb as AABB).intersects_segment(a, b):
						return "hits-building"
				return ""
			var _sc12: Dictionary = _main.scenes_data["scenes"]
			var _sto_cam12: Dictionary = _sc12["storage"]["cam"]
			var _chg_cam12: Dictionary = _sc12["charge"]["cam"]
			var _sto_pos12: Vector3 = _cam_pos12.call(_sto_cam12)
			var _chg_pos12: Vector3 = _cam_pos12.call(_chg_cam12)
			var _sto_tgt12 := Vector3(108, 2.6, 38)
			var _chg_tgt12 := Vector3(44, 1.6, 76)
			# 变压器近景机位（main.gd _enter_instant close 分支同款：az PI/el 0.35/dist 14）。
			var _tf_pos12 := Vector3(140.0, 2.0 + 14.0 * sin(0.35), 38.0 - 14.0 * cos(0.35))
			var _tf_tgt12 := Vector3(140.0, 2.0, 38.0)
			_chk("修复轮：储能机位 (105.8,8.8,52.6) 不在任何楼体内", _in_bld12.call(_sto_pos12) == "", str(_sto_pos12))
			_chk("修复轮：储能视线不穿楼体（只到柜体本身）", _sight_clear12.call(_sto_pos12, _sto_tgt12) == "", str(_sto_pos12))
			_chk("修复轮：充电区机位 (51.6,5.3,88.4) 不在任何楼体内", _in_bld12.call(_chg_pos12) == "", str(_chg_pos12))
			_chk("修复轮：充电区视线不穿楼体", _sight_clear12.call(_chg_pos12, _chg_tgt12) == "", str(_chg_pos12))
			_chk("修复轮：变压器近景机位 (140,6.8,25.3) 不在宿舍楼体内", _in_bld12.call(_tf_pos12) == "", str(_tf_pos12))
			_chk("修复轮：变压器近景视线不穿楼体（只到箱体本身）", _sight_clear12.call(_tf_pos12, _tf_tgt12) == "", str(_tf_pos12))
			# 云：基位置一律抬高北移（y≥130、z≤-35），总览投影进天幕带。
			var _wsys12 = _main.get_node("Weather")
			var _clouds_ok := true
			var _clouds_detail := ""
			for _ci in _wsys12.clouds.size():
				var _cp: Vector3 = (_wsys12.clouds[_ci] as MeshInstance3D).position
				if _cp.y < 130.0 or _cp.z > -35.0:
					_clouds_ok = false
					_clouds_detail += str(_ci) + "=" + str(_cp) + " "
			_chk("修复轮：7 组云基位置 y≥130 且 z≤-35（不盖校园中部）", _clouds_ok, _clouds_detail)
			# 晴天首显的 3 号云在总览屏内须落在上部天幕带（屏 y<300，1280×720）。
			# 注意：_enter_instant 只改 az/el/dist/target，相机 position 由
			# CameraRig._process 下一帧才重算，同帧 unproject 读到的仍是旧
			# 机位（如充电区），故这里按总览机位纯算投影（与 T2 实测口径一致，
			# 南沿跨度实测 268.7px、手算约 274px，误差 <10px）。
			var _ov_cam12: Dictionary = _main.scenes_data["overview"]["cam"]
			var _ov_pos12: Vector3 = _cam_pos12.call(_ov_cam12)
			var _ov_tgt12 := Vector3(-10, 2, -27)
			var _ov_fwd12 := (_ov_tgt12 - _ov_pos12).normalized()
			var _ov_right12 := _ov_fwd12.cross(Vector3.UP).normalized()
			var _ov_up12 := _ov_right12.cross(_ov_fwd12)
			var _c3: Vector3 = (_wsys12.clouds[3] as MeshInstance3D).position
			var _c3v12: Vector3 = _c3 - _ov_pos12
			var _c3d12: float = _c3v12.dot(_ov_fwd12)
			var _c3x12: float = 640.0 + (_c3v12.dot(_ov_right12) / _c3d12) * 691.0
			var _c3y12: float = 360.0 - (_c3v12.dot(_ov_up12) / _c3d12) * 691.0
			_chk("修复轮：晴天 3 号云总览投影在屏上部（y<300，不盖中部）", _c3d12 > 0.0 and _c3y12 >= 0.0 and _c3y12 < 300.0, "cloud3=" + str(_c3) + " screen=(" + str(_c3x12) + "," + str(_c3y12) + ")")
			# 移树清单几何复核（data/tree_moves.json，纯数据几何，与 GLB 是否
			# 已重导出无关）：新位置不压路/不进楼/不进池塘/广场/跑道，且距全部
			# 8 条场景视线中心线 ≥5m（实测最小 7.6m）。
			var _tm_text := FileAccess.get_file_as_string("res://data/tree_moves.json")
			var _tm_json := JSON.new()
			var _tm_err := _tm_json.parse(_tm_text)
			_chk("修复轮：tree_moves.json 可解析", _tm_err == OK, str(_tm_err))
			if _tm_err == OK:
				var _tm_moves: Array = (_tm_json.data as Dictionary)["moves"]
				_chk("修复轮：移树清单 8 棵", _tm_moves.size() == 8, str(_tm_moves.size()))
				var _sight12: Array = []
				_sight12.append([_sto_pos12, _sto_tgt12])
				_sight12.append([_chg_pos12, _chg_tgt12])
				_sight12.append([_tf_pos12, _tf_tgt12])
				_sight12.append([_cam_pos12.call(_main.scenes_data["overview"]["cam"]), Vector3(-10, 2, -27)])
				_sight12.append([_cam_pos12.call(_sc12["pv"]["cam"]), Vector3(-14, 15.5, -85.5)])
				_sight12.append([_cam_pos12.call(_sc12["classroom"]["front"]), Vector3(-14, 8, -85.5)])
				_sight12.append([_cam_pos12.call(_sc12["dist"]["front"]), Vector3(125, 4, 38)])
				_sight12.append([_cam_pos12.call({"az": 0.0, "el": 0.18, "dist": 5.0, "target": [107.2, 1.4, 38.6]}), Vector3(107.2, 1.4, 38.6)])
				var _seg_axis12 := func(p1: Vector3, p2: Vector3, tx: float, tz: float) -> float:
					var _q1 := Vector3(tx, 0, tz)
					var _q2 := Vector3(tx, 12, tz)
					var _d1 := p2 - p1
					var _d2 := _q2 - _q1
					var _r := p1 - _q1
					var _a := _d1.dot(_d1)
					var _e := _d2.dot(_d2)
					var _f := _d2.dot(_r)
					var _c := _d1.dot(_r)
					var _b := _d1.dot(_d2)
					var _den := _a * _e - _b * _b
					var _s := 0.0
					if _den > 0.000001:
						_s = clampf((_b * _f - _c * _e) / _den, 0.0, 1.0)
					var _t := 0.0
					if _e > 0.000001:
						_t = (_b * _s + _f) / _e
						if _t < 0.0:
							_t = 0.0
							_s = clampf(-_c / _a, 0.0, 1.0) if _a > 0.000001 else 0.0
						elif _t > 1.0:
							_t = 1.0
							_s = clampf((_b - _c) / _a, 0.0, 1.0) if _a > 0.000001 else 0.0
					return (p1 + _d1 * _s).distance_to(_q1 + _d2 * _t)
				var _tm_ok := true
				var _tm_detail := ""
				for _mv in _tm_moves:
					var _mg: Array = (_mv as Dictionary)["new_godot"]
					var _mx := float(_mg[0])
					var _mz := float(_mg[1])
					var _bad := ""
					if (_mx >= 160.0 and _mx <= 170.0) or (_mx >= -170.0 and _mx <= -160.0) or (_mz >= 77.0 and _mz <= 87.0) or (_mz >= -145.0 and _mz <= -135.0):
						_bad += "on-road "
					if _in_bld12.call(Vector3(_mx, 1.0, _mz)) != "":
						_bad += "in-building "
					if _mx >= 50.0 and _mx <= 104.0 and _mz >= 45.0 and _mz <= 71.0:
						_bad += "in-pond "
					if _mx >= -44.0 and _mx <= 44.0 and _mz >= 37.0 and _mz <= 73.0:
						_bad += "in-plaza "
					if pow((_mx + 109.0) / 88.0, 2.0) + pow((_mz + 18.0) / 46.0, 2.0) <= 1.0:
						_bad += "on-track "
					var _min_d := 999.0
					for _sg in _sight12:
						_min_d = minf(_min_d, float(_seg_axis12.call(_sg[0], _sg[1], _mx, _mz)))
					if _min_d < 5.0:
						_bad += "sightline=" + str(_min_d) + " "
					if _bad != "":
						_tm_ok = false
						_tm_detail += str((_mv as Dictionary)["name"]) + ":" + _bad
				_chk("修复轮：移树新位置不压路/楼/池塘/广场/跑道、距视线 ≥5m", _tm_ok, _tm_detail)
			# v6h-fix2：汇总改到 phase 17（本轮新增断言跑完再结账）。
			_phase = 13
		return false

	if _phase == 13:
		if _frames >= 51:
			# ---- v6h-fix2-1 储能黑圆盘 + SOC 钳制（储能场景，hour=12，SOC 100%）----
			_main.call("_restore_scene_state")
			_main.hour = 12.0
			_main.call("_enter_instant", "storage")
			_main.call("_update_visuals", _main.sim.state_at(_main.hour), 0.016)
			_main.call("_show_panel_for", "storage")
			_main.call("_refresh_panel")
			var _cb13 = _main.campus
			# 1a 内景 PCS 风扇竖盘：StorageInterior 的 hub（CylinderMesh r0.55、
			# 局部 (2.4,3.105,0.32)，深灰 #37424c）+ 叶片 fan（亮条）。
			# 修后两者须满足其一：不存在 / 不在树上可见 / 平贴柜顶（AABB 顶 ≤2.75
			# 且薄在 y 向，即平放）——竖立在柜顶上方即 FAIL。
			var _sto13 = _main.sto_interior
			var _fan_ok13 := true
			var _fan_detail13 := ""
			if _sto13 != null:
				var _hub13: MeshInstance3D = null
				for _fc13 in _sto13.get_children():
					var _fm13 := _fc13 as MeshInstance3D
					if _fm13 != null and _fm13.mesh is CylinderMesh and absf((_fm13.mesh as CylinderMesh).top_radius - 0.55) < 0.01:
						_hub13 = _fm13
				var _blade13 := _sto13.fan as MeshInstance3D
				for _part13 in [_hub13, _blade13]:
					if _part13 == null:
						continue
					if not _part13.is_visible_in_tree():
						continue
					if _part13.mesh == null:
						continue
					var _pa13: AABB = _part13.global_transform * _part13.mesh.get_aabb()
					# 平放的盘：薄在 y（size.y ≤0.3）且顶贴柜顶（≤2.75）；竖盘 size.y≈1.1。
					var _flat13 := _pa13.size.y <= 0.3 and _pa13.end.y <= 2.75
					if not _flat13:
						_fan_ok13 = false
						_fan_detail13 += str(_part13.name) + " aabb=" + str(_pa13) + " "
			_chk("fix2-1：储能内景 PCS 风扇竖盘已消失（移除/隐藏/平贴柜顶）", _fan_ok13, _fan_detail13)
			# 1b 全景扫查：储能站体积（x 100–116、z 30–46、y 2.6–5.0）内不得有
			# 任何可见的竖立圆盘（程序化风扇若漏进 GLB 分支也拦住；GLB 自带
			# 小风扇盘 r0.2 平放在柜顶 y2.57 不在此列；屋顶是 Box 不是圆柱）。
			var _all13: Array = []
			_collect_all(_main, _all13)
			var _discs13: Array[String] = []
			for _n13 in _all13:
				var _mi13 := _n13 as MeshInstance3D
				if _mi13 == null or _mi13.mesh == null or not (_mi13.mesh is CylinderMesh):
					continue
				if not _mi13.is_visible_in_tree():
					continue
				if (_mi13.mesh as CylinderMesh).top_radius < 0.4:
					continue
				var _ga13: AABB = _mi13.global_transform * _mi13.mesh.get_aabb()
				var _cc13 := _ga13.get_center()
				if _cc13.x < 100.0 or _cc13.x > 116.0 or _cc13.z < 30.0 or _cc13.z > 46.0:
					continue
				if _cc13.y <= 2.6 or _cc13.y >= 5.0:
					continue
				# 竖盘：y 向跨度大（≈直径 1.1）；平放的盘 y 向薄（≈0.03），放行。
				if _ga13.size.y > 0.5:
					_discs13.append(str(_mi13.name) + "@" + str(_cc13))
			_chk("fix2-1：储能站柜顶上方无竖立圆盘（全景扫查）", _discs13.is_empty(), str(_discs13))
			# 1c 程序化储能组在 GLB 分支须隐藏（与充电区同款分支一致性）。
			_chk("fix2-1：GLB 分支程序化储能组隐藏（回退分支留）", _cb13.storage_glb_active == (not _cb13.storage_group.visible), str(_cb13.storage_group.visible))
			# 1d SOC 钳制：hour=12 SOC 100%，面板 SOC 行 kWh 数须 ≤215
			#（修前 _blur10(215)=220，13 图 “100% · 220 / 215 kWh”）。
			var _soc_labels13: Array = []
			_collect_labels(_main.get_node("UI/ScenePanel"), _soc_labels13)
			var _soc_found13 := 0
			var _soc_bad13: Array[String] = []
			var _soc_shown13 := ""
			for _lb13 in _soc_labels13:
				var _tx13 := (_lb13 as Label).text
				if not _tx13.contains("/ 215 kWh"):
					continue
				_soc_found13 += 1
				_soc_shown13 = _tx13
				var _parts13 := _tx13.split(" / ")
				if _parts13.size() >= 2:
					var _toks13 := String(_parts13[0]).strip_edges().split(" ")
					var _num13 := int(_toks13[_toks13.size() - 1])
					if _num13 > 215:
						_soc_bad13.append(_tx13)
			_chk("fix2-SOC：面板 SOC 行 kWh 数 ≤215（修前 220）", _soc_found13 >= 1 and _soc_bad13.is_empty(), "found=" + str(_soc_found13) + " shown=" + _soc_shown13 + " bad=" + str(_soc_bad13))
			_chk("fix2-SOC：12:00 SOC 100% 显示 215 / 215 kWh", _soc_shown13.contains("215 / 215 kWh"), _soc_shown13)
			_phase = 14
		return false
	if _phase == 14:
		if _frames >= 55:
			# ---- v6h-fix2-2 车顶平板（充电区，hour=18，与 04 图同机位同时刻）----
			_main.call("_restore_scene_state")
			_main.hour = 18.0
			_main.call("_enter_instant", "charge")
			_main.call("_update_visuals", _main.sim.state_at(_main.hour), 0.016)
			var _cb14 = _main.campus
			# 条子须坐进车顶平顶脊：可见长 ≤ 脊长 +0.3m 且条底贴脊顶（±0.05m）。
			# 脊长口径：GLB 分支取 roof 网格顶点中 y ≥ 峰顶 −0.05m 的 x 向跨度
			#（蓝 0.89 / 红 1.03 / 白 1.75m，修前条子可见长 2.1–2.9m 全超）；
			# 回退分支取程序化车舱顶平段 2.0m。条子已整体移除也算通过。
			var _fills14: Array = _cb14.car_fills
			var _bar_ok14 := true
			var _bar_detail14 := ""
			if _fills14.is_empty():
				_bar_detail14 = "条子已移除"
			elif _fills14.size() != 3:
				_bar_ok14 = false
				_bar_detail14 = "条数=" + str(_fills14.size())
			else:
				for _cf14 in _fills14:
					var _fl14 := _cf14["fill"] as MeshInstance3D
					if _fl14 == null or _fl14.mesh == null or not (_fl14.mesh is BoxMesh):
						_bar_ok14 = false
						_bar_detail14 += "非BoxMesh条 "
						continue
					var _blen14: float = (_fl14.mesh as BoxMesh).size.x * _fl14.scale.x
					var _bhalf14: float = (_fl14.mesh as BoxMesh).size.y / 2.0
					var _ridge14 := 2.0
					var _top14 := 1.75
					if _cb14.charge_glb_active:
						var _grp14 := _fl14.get_parent() as Node3D
						var _roof14: MeshInstance3D = null
						if _grp14 != null:
							for _ch14 in _grp14.get_children():
								if _ch14 is MeshInstance3D and String(_ch14.name).ends_with("_roof"):
									_roof14 = _ch14 as MeshInstance3D
									break
						if _roof14 == null or _roof14.mesh == null:
							_bar_ok14 = false
							_bar_detail14 += "roof未找到 "
							continue
						_top14 = _roof14.position.y + _roof14.mesh.get_aabb().size.y / 2.0
						var _verts14 := _mesh_verts(_roof14.mesh)
						var _ymax14 := -1e9
						for _v14 in _verts14:
							_ymax14 = maxf(_ymax14, _v14.y)
						var _xmin14 := 1e9
						var _xmax14 := -1e9
						for _v14 in _verts14:
							if _v14.y >= _ymax14 - 0.05:
								_xmin14 = minf(_xmin14, _v14.x)
								_xmax14 = maxf(_xmax14, _v14.x)
						_ridge14 = _xmax14 - _xmin14
					var _gap14: float = (_fl14.position.y - _bhalf14) - _top14
					if _blen14 > _ridge14 + 0.3 or absf(_gap14) > 0.05:
						_bar_ok14 = false
						_bar_detail14 += "len=" + str(snappedf(_blen14, 0.01)) + " ridge=" + str(snappedf(_ridge14, 0.01)) + " gap=" + str(snappedf(_gap14, 0.01)) + " "
			_chk("fix2-2：车顶 SOC 条坐进平顶脊（可见长 ≤ 脊长+0.3m 且条底贴脊顶）", _bar_ok14, _bar_detail14)
			_phase = 15
		return false
	if _phase == 15:
		if _frames >= 59:
			# ---- v6h-fix2-5 教室课桌椅（教室场景，hour=10，与 03 图同机位同时刻）----
			_main.call("_restore_scene_state")
			_main.hour = 10.0
			_main.call("_enter_instant", "classroom")
			var _cls15 = _main.cls_interior
			var _glb15 = _cls15.find_child("ClassroomGLB", true, false) as Node3D
			if _glb15 != null and GlbLoader.was_loaded("classroom"):
				# GLB 分支：48 桌 + 48 椅（probe_desk_legs 口径移植为断言）。
				var _nodes15: Array = []
				_collect_all(_glb15, _nodes15)
				var _desks15: Array = []
				var _chairs15: Array = []
				for _n15 in _nodes15:
					var _mi15 := _n15 as MeshInstance3D
					if _mi15 == null:
						continue
					if String(_mi15.name).begins_with("desk_"):
						_desks15.append(_mi15)
					elif String(_mi15.name).begins_with("chair_"):
						_chairs15.append(_mi15)
				_chk("fix2-5：GLB 教室 48 张课桌在场", _desks15.size() == 48, str(_desks15.size()))
				_chk("fix2-5：GLB 教室 48 把椅子在场", _chairs15.size() == 48, str(_chairs15.size()))
				# 腿：每桌/椅须有 leg_metal 面、2 个表面、腿落地（y_min≤地板+0.02）
				# 且腿顶接到桌面/椅面（桌 ≥地板+0.5m、椅 ≥地板+0.8m）。
				# 地板 0.72：内景 2026-12-10 抬升 +0.72m（总览 GLB 首层楼板顶面 y=0.71），
				# 腿落点随内景走，不再是 y=0。
				var _floor15 := 0.72
				var _leg_ok15 := true
				var _leg_bad15 := ""
				var _leg_n15 := 0
				var _groups15 := [_desks15, _chairs15]
				for _gi15 in range(2):
					var _grp15: Array = _groups15[_gi15]
					var _is_desk15 := _gi15 == 0
					for _mi15 in _grp15:
						var _mesh15 := (_mi15 as MeshInstance3D).mesh as ArrayMesh
						if _mesh15 == null or _mesh15.get_surface_count() != 2:
							_leg_ok15 = false
							_leg_bad15 += str((_mi15 as MeshInstance3D).name) + ":surf!=2 "
							continue
						var _leg_found15 := false
						for _s15 in range(2):
							var _sm15 := _mesh15.surface_get_material(_s15) as StandardMaterial3D
							if _sm15 != null and _sm15.resource_name == "leg_metal":
								_leg_found15 = true
								_leg_n15 += 1
								var _ga15: AABB = (_mi15 as MeshInstance3D).global_transform * _surf_aabb2(_mesh15, _s15)
								var _top_need15 := _floor15 + 0.5 if _is_desk15 else _floor15 + 0.8
								if _ga15.position.y > _floor15 + 0.02 or _ga15.end.y < _top_need15:
									_leg_ok15 = false
									_leg_bad15 += str((_mi15 as MeshInstance3D).name) + ":legY=" + str(_ga15) + " "
						if not _leg_found15:
							_leg_ok15 = false
							_leg_bad15 += str((_mi15 as MeshInstance3D).name) + ":无leg_metal "
				_chk("fix2-5：桌椅腿面齐全且落地接面（leg_metal " + str(_leg_n15) + "/96）", _leg_ok15 and _leg_n15 == 96, _leg_bad15)
				# 椅子须在桌后东侧：同编号椅 − 桌，dx 0.4–0.9m、|dz|≤0.35m，且不转
				# （rotation.y=0，椅面朝西对黑板；黑板在西墙 x=-4.78）。
				# 修前 chair.x = desk.x +0.44、同 z（并排成宽棕板，椅子看不见）。
				var _desk_by15 := {}
				var _chair_by15 := {}
				for _mi15 in _desks15:
					_desk_by15[String((_mi15 as MeshInstance3D).name).substr(5)] = _mi15
				for _mi15 in _chairs15:
					_chair_by15[String((_mi15 as MeshInstance3D).name).substr(6)] = _mi15
				var _lay_ok15 := true
				var _lay_bad15 := ""
				var _lay_n15 := 0
				for _k15 in _desk_by15.keys():
					if not _chair_by15.has(_k15):
						continue
					_lay_n15 += 1
					var _dd15: Vector3 = (_chair_by15[_k15] as MeshInstance3D).global_position - (_desk_by15[_k15] as MeshInstance3D).global_position
					if _dd15.x < 0.4 or _dd15.x > 0.9 or absf(_dd15.z) > 0.35 or absf((_chair_by15[_k15] as MeshInstance3D).rotation.y) > 0.01:
						_lay_ok15 = false
						if _lay_bad15.length() < 200:
							_lay_bad15 += str(_k15) + "=" + str(_dd15) + " "
				_chk("fix2-5：椅子在桌后东侧朝西（48 对，dx 0.4–0.9m、|dz|≤0.35m、不转）", _lay_ok15 and _lay_n15 == 48, "n=" + str(_lay_n15) + " " + _lay_bad15)
				# 屏内投影（纯算口径，不依赖 live rig 落稳）：教室 cam 同 03 图，
				# 至少 8 把椅子应在屏内（椅子在房间里、机位看得到它们）。
				var _cls_cam15: Dictionary = _main.scenes_data["scenes"]["classroom"]["cam"]
				var _cls_pos15 := _cam_pos_of(_cls_cam15)
				var _cls_tgt15 := Vector3(-17, 0.9, -85.7)
				var _chair_on15 := 0
				for _mi15 in _chairs15:
					if bool(_proj_pure(_cls_pos15, _cls_tgt15, (_mi15 as MeshInstance3D).global_position)[0]):
						_chair_on15 += 1
				_chk("fix2-5：教室机位下 ≥8 把椅子在屏内（椅子未被藏到帧外）", _chair_on15 >= 8, str(_chair_on15))
			elif _glb15 == null:
				# 回退分支：程序化桌椅（24 桌 24 椅，椅子本就在桌后 z+0.55）。
				var _tops15 := 0
				var _seats15 := 0
				var _clegs15 := 0
				for _ch15 in _cls15.get_children():
					var _mi15 := _ch15 as MeshInstance3D
					if _mi15 == null or not (_mi15.mesh is BoxMesh):
						continue
					var _sz15 := (_mi15.mesh as BoxMesh).size
					if _sz15.is_equal_approx(Vector3(1.1, 0.08, 0.55)):
						_tops15 += 1
					elif _sz15.is_equal_approx(Vector3(0.95, 0.07, 0.45)):
						_seats15 += 1
					elif _sz15.is_equal_approx(Vector3(0.08, 0.4, 0.4)):
						_clegs15 += 1
				_chk("fix2-5 回退：程序化课桌 24 张", _tops15 == 24, str(_tops15))
				_chk("fix2-5 回退：程序化椅子 24 把（有椅面）", _seats15 == 24, str(_seats15))
				_chk("fix2-5 回退：程序化椅腿 24 条", _clegs15 == 24, str(_clegs15))
			else:
				print("fix2-5-SKIP: classroom.glb 加载状态不明，桌椅检查跳过")
			# 配电房放到下一 phase 量：先进 dist，等 4 帧让 rig 落稳再量屏内。
			_main.call("_restore_scene_state")
			_main.hour = 15.0
			_main.call("_enter_instant", "dist")
			_phase = 16
		return false
	if _phase == 16:
		if _frames >= 63:
			# ---- v6h-fix2-3 配电房太素（配电房场景，hour=15，与 05 图同机位同时刻）----
			# 05 图机位过近（dist 3.45）：只见 3 柜 + 大片空米墙。
			# 修后二选一：拉远机位见到天花板，或屏内细节 ≥100 个（塞满细节）。
			var _rig16: Camera3D = _main.rig as Camera3D
			var _dist16 = _main.dist_interior
			var _dglb16 = _dist16.find_child("DistGLB", true, false) as Node3D
			var _det_on16 := 0
			var _det_tot16 := 0
			if _dglb16 != null:
				var _dn16: Array = []
				_collect_all(_dglb16, _dn16)
				for _n16 in _dn16:
					var _mi16 := _n16 as MeshInstance3D
					if _mi16 == null or _mi16.mesh == null:
						continue
					var _nm16 := String(_mi16.name)
					if _nm16.begins_with("Wall_") or _nm16 == "Ceiling" or _nm16.begins_with("Floor"):
						continue
					_det_tot16 += 1
					var _sp16: Vector2 = _rig16.unproject_position(_mi16.global_position)
					if _sp16.x >= 0.0 and _sp16.x <= 1280.0 and _sp16.y >= 0.0 and _sp16.y <= 720.0:
						_det_on16 += 1
				_chk("fix2-3：配电房 GLB 细节节点 ≥100 个（修前 333）", _det_tot16 >= 100, str(_det_tot16))
				_chk("fix2-3：屏内细节节点 ≥40 个（修前 63，防修后误藏细节）", _det_on16 >= 40, str(_det_on16))
			else:
				print("fix2-3-SKIP: dist.glb 未加载，细节计数跳过，CI 跑 GLB 路径")
			# 天花板北沿（局部 (0,4.5,-4.4)）须在屏内，否则机位仍贴墙拍特写。
			var _ceil_pt16: Vector3 = _dist16.global_transform * Vector3(0, 4.5, -4.4)
			var _ceil_sp16: Vector2 = _rig16.unproject_position(_ceil_pt16)
			var _ceil_on16 := _ceil_sp16.x >= 0.0 and _ceil_sp16.x <= 1280.0 and _ceil_sp16.y >= 0.0 and _ceil_sp16.y <= 720.0
			_chk("fix2-3：配电房见天花板（拉远机位）或屏内细节 ≥100（塞满细节），二选一", _ceil_on16 or _det_on16 >= 100, "ceiling=" + str(_ceil_sp16) + " detail_on=" + str(_det_on16))
			# 总览放到下一 phase 量：回总览，等 4 帧再量草/树/天气条。
			_main.call("_restore_scene_state")
			_main.call("_enter_instant", "overview")
			_phase = 17
		return false
	if _phase == 17:
		if _frames >= 67:
			# ---- v6h-fix2-4 暴雨总览 + 天气条；fix2-6 草坪；fix2-7 树 ----
			var _wx17: WeatherSystem = _main.weather
			_main.call("set_weather", "storm")
			_wx17.update_frame(9.0, 0.016)
			# 暴雨提亮下限（旧值：太阳光 0.124 / 天光 0.385；仍须 < 晴天一半，
			# 见 phase 0 冒烟检查）。雾只许减薄、不许加厚（上限旧值 0.0011）。
			_chk("fix2-4：暴雨 09:00 太阳光 ≥0.18（修前 0.124，总览须看清校园）", _wx17.sun.light_energy >= 0.18, str(_wx17.sun.light_energy))
			var _sky17: ProceduralSkyMaterial = _main.env_node.environment.sky.sky_material
			_chk("fix2-4：暴雨 09:00 天光 sky 能量 ≥0.45（修前 0.385）", _sky17.sky_energy_multiplier >= 0.45, str(_sky17.sky_energy_multiplier))
			_chk("fix2-4：暴雨 09:00 雾密度 ≤0.0011（不加厚）", _main.env_node.environment.fog_density <= 0.0011 + 0.00005, str(_main.env_node.environment.fog_density))
			# 天气条对比度：每档字色须与胶囊底 ≥4.5（07 图深灰压深底读不出）。
			# 两条路都算通过：改实色 fallback（白 0.93，沿用场景栏口径）或改浅色字。
			# 选中态按 pressed 计（白字 + 深绿 #0f766e）；玻璃底按暴雨暗景透过
			# 液态玻璃近似为深灰（亮度 0.10），取最暗情况，不放水。
			var _pill_fb17 = _main.get_node("UI/WxPill/WxGlassFallback") as PanelContainer
			var _fb_bg17 := Color(1, 1, 1, 0.93)
			var _fsb17 := _pill_fb17.get_theme_stylebox("panel") as StyleBoxFlat
			if _fsb17 != null:
				_fb_bg17 = _fsb17.bg_color
			var _glass_bg17 := Color(0.10, 0.10, 0.10)
			var _wx_ok17 := true
			var _wx_bad17 := ""
			for _key17 in ["sunny", "cloudy", "overcast", "rain", "storm"]:
				var _b17 := _main.get_node("UI/WxPill/HBox/Wx" + _key17.capitalize()) as Button
				if _b17 == null:
					_wx_ok17 = false
					_wx_bad17 += _key17 + ":无按钮 "
					continue
				var _font17: Color = _b17.get_theme_color("font_pressed_color") if _b17.button_pressed else _b17.get_theme_color("font_color")
				var _bg17: Color
				if _b17.button_pressed:
					var _psb17 := _b17.get_theme_stylebox("pressed") as StyleBoxFlat
					_bg17 = _psb17.bg_color if _psb17 != null else Color("#0f766e")
				else:
					_bg17 = _fb_bg17 if _pill_fb17.visible else _glass_bg17
				if _contrast(_font17, _bg17) < 4.5:
					_wx_ok17 = false
					_wx_bad17 += _key17 + "=" + str(snappedf(_contrast(_font17, _bg17), 0.01)) + " "
			var _wxl17 := _main.get_node("UI/WxPill/HBox/WxLabel") as Label
			var _wxl_bg17: Color = _fb_bg17 if _pill_fb17.visible else _glass_bg17
			if _wxl17 != null and _contrast(_label_color(_wxl17), _wxl_bg17) < 4.5:
				_wx_ok17 = false
				_wx_bad17 += "label=" + str(snappedf(_contrast(_label_color(_wxl17), _wxl_bg17), 0.01)) + " "
			_chk("fix2-4：天气条五档字与胶囊底对比度均 ≥4.5（修前未选中约 2.1）", _wx_ok17, _wx_bad17)
			# ---- 草坪 / 树 / 地面（总览 GLB + 草 GLB；回退分支跳过，CI 跑 GLB 路径）----
			var _ov17 = _main.get_node_or_null("Campus/OverviewGLB")
			var _ovg17 = _main.get_node_or_null("Campus/OverviewGrassGLB")
			if (_ov17 != null and GlbLoader.was_loaded("overview")) or (_ovg17 != null and GlbLoader.was_loaded("grass")):
				var _on17: Array = []
				if _ov17 != null:
					_collect_all(_ov17, _on17)
				if _ovg17 != null:
					_collect_all(_ovg17, _on17)
				# 草：总数 + 10m 格中位密度（排除楼/操场/池塘/路/广场）。
				var _grass_n17 := 0
				var _cells17 := {}
				for _n17 in _on17:
					var _mi17 := _n17 as MeshInstance3D
					if _mi17 == null:
						continue
					var _is_grass17 := String(_mi17.name).begins_with("v5_grass")
					if not _is_grass17 and _mi17.mesh != null and _mi17.mesh.resource_name == "High Grass":
						_is_grass17 = true
					if not _is_grass17:
						continue
					_grass_n17 += 1
					var _gp17 := _mi17.global_position
					var _cx17 := int((_gp17.x + 210.0) / 10.0)
					var _cz17 := int((_gp17.z + 150.0) / 10.0)
					if _cx17 < 0 or _cx17 > 41 or _cz17 < 0 or _cz17 > 29:
						continue
					var _k17 := str(_cx17) + "," + str(_cz17)
					_cells17[_k17] = int(_cells17.get(_k17, 0)) + 1
				_chk("fix2-6：草株总数 ≥12000（修前 8362）", _grass_n17 >= 12000, str(_grass_n17))
				# 中位密度：只看有草的格（与复核口径一致）；排除区用 campus.json
				# 楼/操场/池塘 + 道路带 + 中央广场。
				var _camp17: Dictionary = _main.campus.campus
				var _excl17: Array[Rect2] = []
				for _b17 in _camp17["buildings"]:
					var _bp17: Array = _b17["pos"]
					var _bs17: Array = _b17["size"]
					_excl17.append(Rect2(Vector2(float(_bp17[0]) - float(_bs17[0]) / 2.0 - 2.0, float(_bp17[1]) - float(_bs17[1]) / 2.0 - 2.0), Vector2(float(_bs17[0]) + 4.0, float(_bs17[1]) + 4.0)))
				var _pg17: Dictionary = _camp17["playground"]
				var _pp17: Array = _pg17["pos"]
				_excl17.append(Rect2(Vector2(float(_pp17[0]) - float(_pg17["rx"]) - 2.0, float(_pp17[1]) - float(_pg17["rz"]) - 2.0), Vector2(float(_pg17["rx"]) * 2.0 + 4.0, float(_pg17["rz"]) * 2.0 + 4.0)))
				var _pd17: Dictionary = _camp17["pond"]
				var _pdpos17: Array = _pd17["pos"]
				_excl17.append(Rect2(Vector2(float(_pdpos17[0]) - float(_pd17["rx"]) - 2.0, float(_pdpos17[1]) - float(_pd17["rz"]) - 2.0), Vector2(float(_pd17["rx"]) * 2.0 + 4.0, float(_pd17["rz"]) * 2.0 + 4.0)))
				_excl17.append(Rect2(Vector2(-210, 77), Vector2(420, 10)))
				_excl17.append(Rect2(Vector2(-210, -145), Vector2(420, 10)))
				_excl17.append(Rect2(Vector2(-170, -150), Vector2(10, 300)))
				_excl17.append(Rect2(Vector2(160, -150), Vector2(10, 300)))
				_excl17.append(Rect2(Vector2(-44, 37), Vector2(88, 36)))
				var _counts17: Array[int] = []
				var _tot_cells17 := 0
				for _ix17 in range(42):
					for _iz17 in range(30):
						var _cc17 := Vector2(-210.0 + _ix17 * 10.0 + 5.0, -150.0 + _iz17 * 10.0 + 5.0)
						var _ex17 := false
						for _er17 in _excl17:
							if (_er17 as Rect2).has_point(_cc17):
								_ex17 = true
								break
						if _ex17:
							continue
						_tot_cells17 += 1
						var _c17: int = int(_cells17.get(str(_ix17) + "," + str(_iz17), 0))
						if _c17 > 0:
							_counts17.append(_c17)
				_counts17.sort()
				var _med17 := 0
				if not _counts17.is_empty():
					_med17 = _counts17[_counts17.size() / 2]
				_chk("fix2-6：草坪 10m 格中位密度 ≥10 株/100㎡（修前 5）", _med17 >= 10, "median=" + str(_med17) + " cells=" + str(_counts17.size()) + "/" + str(_tot_cells17))
				# 树：总数 + 最近邻间距（中位 ≥5.0m、<3m 的 ≤25%；修前 4.16m/37%），
				# 叶材质 metallic≈0、非 ALPHA 混合、带贴图（树是绿的回归）。
				var _tree_pts17: Array[Vector2] = []
				var _leaf_bad17 := ""
				var _leaf_n17 := 0
				var _leaf_seen17 := {}
				for _n17 in _on17:
					var _mi17 := _n17 as MeshInstance3D
					if _mi17 == null:
						continue
					if String(_mi17.name).begins_with("s3t_tree"):
						_tree_pts17.append(Vector2(_mi17.global_position.x, _mi17.global_position.z))
					# 叶材质在多面网格的 1 面起（0 面是树干/树皮；GLB 实查：
					# s3t_tree2：0 面 Trunk、1 面 Leaf.003；门廊灌木：1 面
					# Leaf_Cluster_2_Summer_Mat、2 面 Leaf_Cluster_1_Mat），
					# 只查 0 面永远找不到（run 47372695608 leaf_mats=0 的根因）。
					if _mi17.mesh != null:
						for _si17 in range(_mi17.mesh.get_surface_count()):
							var _lm17 := _mi17.get_active_material(_si17) as StandardMaterial3D
							if _lm17 != null and String(_lm17.resource_name).contains("Leaf"):
								var _lid17 := _lm17.get_instance_id()
								if _leaf_seen17.has(_lid17):
									continue
								_leaf_seen17[_lid17] = true
								_leaf_n17 += 1
								if _lm17.metallic > 0.05 or _lm17.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA or _lm17.albedo_texture == null:
									_leaf_bad17 += str(_lm17.resource_name) + " metal=" + str(_lm17.metallic) + " transp=" + str(_lm17.transparency) + " tex=" + str(_lm17.albedo_texture != null) + " "
				_chk("fix2-7：树节点 ≥400 棵（修前 511）", _tree_pts17.size() >= 400, str(_tree_pts17.size()))
				var _nn17: Array[float] = []
				var _close17 := 0
				for _i17 in range(_tree_pts17.size()):
					var _best17 := 1e9
					for _j17 in range(_tree_pts17.size()):
						if _i17 == _j17:
							continue
						var _d17: float = _tree_pts17[_i17].distance_squared_to(_tree_pts17[_j17])
						_best17 = minf(_best17, _d17)
					var _nn17v := sqrt(_best17)
					_nn17.append(_nn17v)
					if _nn17v < 3.0:
						_close17 += 1
				_nn17.sort()
				var _nn_med17 := 0.0
				if not _nn17.is_empty():
					_nn_med17 = _nn17[_nn17.size() / 2]
				var _close_frac17: float = float(_close17) / maxf(1.0, float(_tree_pts17.size()))
				_chk("fix2-7：树中位间距 ≥5.0m（修前 4.16m，冠重叠成团）", _nn_med17 >= 5.0, "median=" + str(snappedf(_nn_med17, 0.01)))
				_chk("fix2-7：间距 <3m 的树 ≤25%（修前 37%）", _close_frac17 <= 0.25, str(snappedf(_close_frac17, 0.01)))
				_chk("fix2-7：叶材质 metallic≈0、非 ALPHA 混合、带贴图（树是绿的回归）", _leaf_n17 >= 1 and _leaf_bad17 == "", "leaf_mats=" + str(_leaf_n17) + " " + _leaf_bad17)
				# 地面绿不惨白回归：S3_Ground 颜色在 grass_noise_512 贴图里，
				# albedo_color 恒白 (1,1,1)，拿它判 G>R 永远失败（run 47372695608
				# 的根因）；改采贴图像素 8×8 均色判 G>R。
				var _gnd_found17 := false
				var _gnd_ok17 := true
				var _gnd_detail17 := ""
				var _gnd_seen17 := {}
				for _n17 in _on17:
					var _mi17 := _n17 as MeshInstance3D
					if _mi17 == null:
						continue
					var _gm17 := _mi17.get_active_material(0) as StandardMaterial3D
					if _gm17 != null and String(_gm17.resource_name).contains("Ground"):
						var _gid17 := _gm17.get_instance_id()
						if _gnd_seen17.has(_gid17):
							continue
						_gnd_seen17[_gid17] = true
						_gnd_found17 = true
						if _gm17.albedo_texture == null:
							_gnd_ok17 = false
							_gnd_detail17 += str(_gm17.resource_name) + "=无贴图 "
							continue
						var _gimg17 := _gm17.albedo_texture.get_image()
						if _gimg17 == null or _gimg17.get_width() <= 0 or _gimg17.get_height() <= 0:
							_gnd_ok17 = false
							_gnd_detail17 += str(_gm17.resource_name) + "=贴图无像素 "
							continue
						var _gr17 := 0.0
						var _gg17 := 0.0
						var _gn17 := 0
						for _gy17 in range(8):
							for _gx17 in range(8):
								var _gp17: Color = _gimg17.get_pixel(int((_gx17 + 0.5) * _gimg17.get_width() / 8.0), int((_gy17 + 0.5) * _gimg17.get_height() / 8.0))
								_gr17 += _gp17.r
								_gg17 += _gp17.g
								_gn17 += 1
						var _gmr17: float = _gr17 / maxf(1.0, float(_gn17))
						var _gmg17: float = _gg17 / maxf(1.0, float(_gn17))
						if _gmg17 <= _gmr17:
							_gnd_ok17 = false
							_gnd_detail17 += str(_gm17.resource_name) + "=贴图均色 R" + str(snappedf(_gmr17, 0.01)) + " G" + str(snappedf(_gmg17, 0.01)) + " "
				_chk("fix2 回归：总览地面贴图均色 G>R（绿地不惨白）", _gnd_found17 and _gnd_ok17, _gnd_detail17)
				# ---- 烘焙接线防线（2026-12-05 噪点修复线）：接线集合必须与门算集合一致，
				# 且贴图必须按面分流（建筑面=建筑烤图，地面=地面烤图），树/草/灌木/背景
				# 一律未接线。面数/材质数不写死绝对值：旧烤 GLB 的 UV2 全塌（225 个带
				# UV2 的图元里唯一过门的 S3_GroundFar 是背景平面），门算建筑 0 面/地面
				# 0 面才是旧烤上的正确结果；新烤 GLB 落地前任何绝对数都是猜的。CI 日志
				# 里打印实测数（expect/got/dup_mats），待新烤 GLB 上线、第一轮 CI 跑出
				# 新数后，再把面数/材质数钉成绝对断言。
				# 口径与 campus_builder.gd 的 _uv_stats/_uv_passes_gate/_bake_excluded
				# /_bake_is_ground 同一份静态函数，探针与接线不可能漂移。
				var _bake_exp_build17 := 0 # 门算应接建筑面
				var _bake_exp_ground17 := 0 # 门算应接地面面
				var _bake_got_build17 := 0 # 实际接建筑烤图的面
				var _bake_got_ground17 := 0 # 实际接地面烤图的面
				var _bake_dups17 := {} # 实际接线 dup 材质 instance_id 集合
				var _bake_bad17 := ""
				var _ground_tex17: Texture2D = null
				if ResourceLoader.exists("res://assets/models/scenes/campus_ground_2048.jpg"):
					_ground_tex17 = load("res://assets/models/scenes/campus_ground_2048.jpg") as Texture2D
				var _build_tex17 := load("res://assets/models/scenes/campus_light_2048.jpg") as Texture2D
				for _n17 in _on17:
					var _mi17 := _n17 as MeshInstance3D
					if _mi17 == null or _mi17.mesh == null:
						continue
					for _si17 in range(_mi17.mesh.get_surface_count()):
						var _arrs17: Array = _mi17.mesh.surface_get_arrays(_si17)
						var _mat17 := _mi17.get_active_material(_si17) as StandardMaterial3D
						var _matname17 := _mat17.resource_name if _mat17 != null else ""
						if CampusBuilder._bake_excluded(_mi17.name, _matname17):
							if _mat17 != null and _mat17.detail_enabled and _mat17.detail_albedo != null and (_mat17.detail_albedo == _build_tex17 or _mat17.detail_albedo == _ground_tex17):
								_bake_bad17 += str(_mi17.name) + "/" + str(_si17) + "=excluded-but-wired "
							continue
						var _is_ground17 := CampusBuilder._bake_is_ground(_mi17.name)
						# 地面只有一层 UV（平面 0–1），门按 TEXCOORD_0 算且不查活三角占比；
						# 建筑按 TEXCOORD_1。口径与接线同一份静态函数。
						var _st17 := CampusBuilder._uv_stats(_arrs17, Mesh.ARRAY_TEX_UV if _is_ground17 else Mesh.ARRAY_TEX_UV2)
						if not bool(_st17["has_uv"]):
							continue
						var _should17 := false
						if _is_ground17:
							_should17 = _ground_tex17 != null and CampusBuilder._uv_passes_gate(_st17, false)
						else:
							_should17 = CampusBuilder._uv_passes_gate(_st17)
						if _should17:
							if _is_ground17:
								_bake_exp_ground17 += 1
							else:
								_bake_exp_build17 += 1
						# 接线态：建筑图必走 UV2，地面图必走 UV1（地面只有一层 UV）；层错即 bad。
						var _wired17 := _mat17 != null and _mat17.detail_enabled and _mat17.detail_albedo != null and _mat17.detail_blend_mode == BaseMaterial3D.BLEND_MODE_MUL and _mat17.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED and ((_mat17.detail_albedo == _build_tex17 and _mat17.detail_uv_layer == BaseMaterial3D.DETAIL_UV_2) or (_mat17.detail_albedo == _ground_tex17 and _mat17.detail_uv_layer == BaseMaterial3D.DETAIL_UV_1))
						if _wired17:
							_bake_dups17[_mat17.get_instance_id()] = true
							if _mat17.detail_albedo == _build_tex17:
								_bake_got_build17 += 1
								if _is_ground17:
									_bake_bad17 += str(_mi17.name) + "/" + str(_si17) + "=ground-on-building-tex "
							else:
								_bake_got_ground17 += 1
								if not _is_ground17:
									_bake_bad17 += str(_mi17.name) + "/" + str(_si17) + "=building-on-ground-tex "
						if _should17 and not _wired17:
							_bake_bad17 += str(_mi17.name) + "/" + str(_si17) + "=should-wire-missing "
						if _wired17 and not _should17:
							_bake_bad17 += str(_mi17.name) + "/" + str(_si17) + "=wired-but-gate-fails "
				_chk("烘焙接线防线：接线集合=门算集合（建筑/地面贴图分流，树草灌木背景零接线）", _bake_bad17 == "" and _bake_got_build17 == _bake_exp_build17 and _bake_got_ground17 == _bake_exp_ground17, "expect_build=" + str(_bake_exp_build17) + " got_build=" + str(_bake_got_build17) + " expect_ground=" + str(_bake_exp_ground17) + " got_ground=" + str(_bake_got_ground17) + " dup_mats=" + str(_bake_dups17.size()) + " bad=[" + _bake_bad17 + "]")
			else:
				print("fix2-6/7-SKIP: overview-v6h.glb 未加载，草/树/地面检查跳过，CI 跑 GLB 路径")
			_phase = 18
		return false

	if _phase == 18:
		# ---- 地下电缆（2026-12-06 恢复线）：开关、显隐、淡化、点击信息卡、流光点、孤岛 ----
		var _ug = _main.underground
		_chk("地下模式：地下节点与走向小图存在", _ug != null and _main.get_node_or_null("UI/CableMap") != null, "underground=" + str(_ug))
		_chk("地下模式：顶栏有“地下模式”开关按钮", _main.get_node_or_null("UI/TopBar/HBox/BtnUnderground") != null, "")
		_main.call("set_underground", true, true)
		var _cmap = _main.get_node_or_null("UI/CableMap")
		_chk("地下模式：开后地下组可见、走向小图可见", _main.underground_on and _ug.call("under_visible") and _cmap != null and _cmap.visible, "on=" + str(_main.underground_on))
		_chk("地下模式：地表淡化生效（fade=1、地面 slab 隐藏）", _main.campus.get_surface_fade() > 0.9 and _main.campus.ground_hidden(), "fade=" + str(_main.campus.get_surface_fade()))
		# 流光点：12:00 光伏满发，点应可见且随时间移动。
		_main.hour = 12.0
		var _st12: Dictionary = _main.sim.state_at(12.0)
		_ug.call("update_frame", _st12, 0.0, 0.0)
		var _dp0: Vector3 = _ug.call("line_dot_position", 0, 0)
		var _dv0: bool = _ug.call("line_dot_visible", 0, 0)
		_ug.call("update_frame", _st12, 1.0, 1.0)
		var _dp1: Vector3 = _ug.call("line_dot_position", 0, 0)
		_chk("地下模式：12:00 光伏流光点可见", _dv0, "pv=" + str(_st12.get("pv", 0.0)))
		_chk("地下模式：流光点随功率移动（1 秒位移 >0.5m）", _dp0.distance_to(_dp1) > 0.5, "d=" + str(_dp0.distance_to(_dp1)))
		# 孤岛：线路 ③ 流光点藏、信息卡写中断；恢复后回来。
		_ug.island = true
		_ug.call("update_frame", _st12, 2.0, 1.0)
		var _info3: Dictionary = _ug.call("get_line_info", 2, _st12)
		_chk("地下模式：孤岛时线路 ③ 流光点隐藏、信息写中断", not bool(_ug.call("line_dot_visible", 2, 0)) and String(_info3.get("pow_text", "")).contains("中断"), "pow_text=" + String(_info3.get("pow_text", "")))
		_ug.island = false
		# 信息卡：点储能井盖（线路 ②）出卡，标题含“储能柜”；关闭后面板隐藏。
		_main.call("show_line_card", 1)
		var _card_title := (_main.get_node("UI/ScenePanel/SPMain/SPScroll/VBox/SPTitleRow/SPTitle") as Label).text
		_chk("地下模式：信息卡打开（面板可见、标题含储能柜）", _main.get_node("UI/ScenePanel").visible and _card_title.contains("储能柜"), _card_title)
		_main.call("_hide_line_card")
		_chk("地下模式：信息卡关闭后面板隐藏", not _main.get_node("UI/ScenePanel").visible, "")
		# 关地下：地下组藏、淡化归零、地面 slab 回来。
		_main.call("set_underground", false, true)
		_chk("地下模式：关后地下组隐藏、淡化归零、地面 slab 恢复", not _main.underground_on and not _ug.call("under_visible") and _main.campus.get_surface_fade() < 0.01 and not _main.campus.ground_hidden(), "fade=" + str(_main.campus.get_surface_fade()))
		# 进场景自动退出地下模式。
		_main.call("set_underground", true, true)
		_main.call("enter_scene", "storage")
		_chk("地下模式：进场景后自动退出地下模式", not _main.underground_on and not _ug.call("under_visible"), "on=" + str(_main.underground_on))
		_phase = 19
		return false

	if _phase == 19:
		# ---- 画质四档 + 草 MultiMesh（2026-12-06 瘦身线，2026-12-07 性能线加核显档）----
		var _qs19 = preload("res://scripts/quality_settings.gd")
		var _vp19 := _main.get_viewport()
		var _sun19 := _main.get_node("Sun") as DirectionalLight3D
		# 四档切换：逐档应用并断言 viewport/太阳/分辨率/各向异性/阴影开关设置值。
		# 均衡档须保持 PSSM 4 分割 + 420m（phase 0 有锁死的太阳断言）。
		# 核显档：MSAA 关、各向异性关、PSSM 2 分割（阴影已关，值仅占位）、阴影距离 0、
		# 分辨率 0.5、太阳阴影关。
		var _tiers19 := {
			"high": [3, 4, 2, 420.0, 1.0, true],
			"balanced": [2, 3, 2, 420.0, 1.0, true],
			"smooth": [1, 2, 1, 200.0, 0.75, true],
			"igpu": [0, 0, 1, 0.0, 0.5, false],
		}
		for _tier19 in ["high", "balanced", "smooth", "igpu"]:
			_qs19.apply_tier(_vp19, _sun19, _tier19)
			var _exp19: Array = _tiers19[_tier19]
			_chk("画质 " + _tier19 + "：MSAA=" + str(_exp19[0]), _vp19.msaa_3d == int(_exp19[0]), str(_vp19.msaa_3d))
			_chk("画质 " + _tier19 + "：各向异性=" + str(_exp19[1]), int(ProjectSettings.get_setting("rendering/textures/default_filters/anisotropic_filtering_level")) == int(_exp19[1]), str(ProjectSettings.get_setting("rendering/textures/default_filters/anisotropic_filtering_level")))
			_chk("画质 " + _tier19 + "：PSSM=" + str(_exp19[2]), _sun19.directional_shadow_mode == int(_exp19[2]), str(_sun19.directional_shadow_mode))
			_chk("画质 " + _tier19 + "：阴影距离=" + str(_exp19[3]), absf(_sun19.directional_shadow_max_distance - float(_exp19[3])) < 0.01, str(_sun19.directional_shadow_max_distance))
			_chk("画质 " + _tier19 + "：分辨率缩放=" + str(_exp19[4]), absf(_vp19.scaling_3d_scale - float(_exp19[4])) < 0.01, str(_vp19.scaling_3d_scale))
			_chk("画质 " + _tier19 + "：太阳阴影开关=" + str(_exp19[5]), _sun19.shadow_enabled == bool(_exp19[5]), str(_sun19.shadow_enabled))
		# 切回默认均衡档。
		_qs19.apply_tier(_vp19, _sun19, "balanced")
		_chk("画质：恢复均衡档后 MSAA=4x", _vp19.msaa_3d == 2, str(_vp19.msaa_3d))
		_chk("画质：恢复均衡档后太阳阴影开", _sun19.shadow_enabled, str(_sun19.shadow_enabled))
		# 草 MultiMesh：本体存在、实例数=原草数 − B5 滤掉数（≥12000，一棵不许少；
		# B5 故意滤掉停车场沥青面上的草，mm = orig − grass_b5_filtered，
		# 不是转换丢草）、原节点全部隐藏且阴影关、本体阴影关。
		var _grass_root19 := _main.get_node_or_null("Campus/OverviewGrassGLB")
		var _mmi19 := _main.get_node_or_null("Campus/OverviewGrassGLB/OverviewGrassMultiMesh") as MultiMeshInstance3D
		var _grass_n19 := 0
		var _grass_hidden19 := true
		var _grass_shadow_off19 := true
		if _grass_root19 != null:
			var _all19: Array = []
			_collect_all(_grass_root19, _all19)
			for _n19 in _all19:
				var _mi19 := _n19 as MeshInstance3D
				if _mi19 == null:
					continue
				var _is_g19 := String(_mi19.name).begins_with("v5_grass")
				if not _is_g19 and _mi19.mesh != null and _mi19.mesh.resource_name == "High Grass":
					_is_g19 = true
				if not _is_g19:
					continue
				_grass_n19 += 1
				if _mi19.visible:
					_grass_hidden19 = false
				if _mi19.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
					_grass_shadow_off19 = false
		var _mm_n19 := -1
		if _mmi19 != null and _mmi19.multimesh != null:
			_mm_n19 = _mmi19.multimesh.instance_count
		_chk("草 MultiMesh：本体存在", _mmi19 != null, str(_mmi19))
		_chk("草 MultiMesh：实例数=原草数 − B5 滤掉数（≥12000）", _mm_n19 == _grass_n19 - int(_main.campus.grass_b5_filtered) and _grass_n19 >= 12000, "mm=" + str(_mm_n19) + " orig=" + str(_grass_n19) + " b5_filtered=" + str(_main.campus.grass_b5_filtered))
		_chk("草 MultiMesh：原草节点全部隐藏", _grass_hidden19, "")
		_chk("草 MultiMesh：原草节点阴影全关", _grass_shadow_off19, "")
		_chk("草 MultiMesh：本体阴影关", _mmi19 != null and _mmi19.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "")
		# 画质切换控件：顶栏有 BtnQuality，且能同步到指定档位。
		var _qb19 := _main.get_node_or_null("UI/TopBar/HBox/BtnQuality") as OptionButton
		_chk("画质：顶栏有画质切换按钮", _qb19 != null, "")
		if _qb19 != null:
			_main.ui.set_quality_tier("smooth")
			_chk("画质：按钮同步到流畅档", _qb19.selected == 2, str(_qb19.selected))
			_main.ui.set_quality_tier("igpu")
			_chk("画质：按钮同步到核显档", _qb19.selected == 3, str(_qb19.selected))
			_main.ui.set_quality_tier("balanced")
			_chk("画质：按钮同步回均衡档", _qb19.selected == 1, str(_qb19.selected))
		# 核显档的场景级设置（2026-12-07 性能线）：草密度减半、雾关；切回均衡档恢复。
		# 草 GLB 未加载时 _mmi19 为空，跳过这两组（与上方草本体断言的口径一致）。
		if _mmi19 != null and _mmi19.multimesh != null:
			var _env19 := _main.get_node("WorldEnvironment").environment as Environment
			_qs19.apply_scene_tier("igpu", _mmi19, _env19)
			_chk("核显档：草可见数减半", _mmi19.multimesh.visible_instance_count == int(_mmi19.multimesh.instance_count * 0.5), str(_mmi19.multimesh.visible_instance_count))
			_chk("核显档：雾关", _env19 != null and not _env19.fog_enabled, str(_env19.fog_enabled if _env19 != null else "no-env"))
			_qs19.apply_scene_tier("balanced", _mmi19, _env19)
			_chk("均衡档：草可见数恢复全部", _mmi19.multimesh.visible_instance_count == -1, str(_mmi19.multimesh.visible_instance_count))
			_chk("均衡档：雾开", _env19 != null and _env19.fog_enabled, str(_env19.fog_enabled if _env19 != null else "no-env"))
		print("VERIFY-SUMMARY: PASS=", _passes, " FAIL=", _fails)
		quit(1 if _fails > 0 else 0)
		return false

	var _panel = _main.get_node("UI/ScenePanel")
	if not _panel.has_method("set_live"):
		print("VERIFY-FAIL: ScenePanel script did not attach (class cache stale?)")
		quit(2)
		return true
	# ---- 顶栏 / 天气 / 提示 ----
	var title := _main.get_node("UI/TopBar/HBox/TitleLabel") as Label
	_chk("TitleLabel 深色 #0f172a", _col(_label_color(title)) == "#0f172a", _col(_label_color(title)))
	var clock := _main.get_node("UI/TopBar/HBox/ClockLabel") as Label
	_chk("ClockLabel 深色 #1e293b", _col(_label_color(clock)) == "#1e293b", _col(_label_color(clock)))
	var tl := _main.get_node("UI/TopBar/HBox/TimeLabel") as Label
	_chk("TimeLabel 深色 #1e293b", _col(_label_color(tl)) == "#1e293b", _col(_label_color(tl)))
	var wx := _main.get_node("UI/WxPill/HBox/WxLabel") as Label
	_chk("WxLabel 白字 #ffffff（深色描边 #0f172a，31c11072 改白字描边）", _col(_label_color(wx)) == "#ffffff", _col(_label_color(wx)))
	var hint := _main.get_node("UI/HintLabel") as Label
	_chk("HintLabel 深色 #1e293b", _col(_label_color(hint)) == "#1e293b", _col(_label_color(hint)))
	_chk("HintLabel 有白描边", hint.get_theme_color("font_outline_color").a > 0.5 and hint.get_theme_constant("outline_size") >= 4, "outline=" + str(hint.get_theme_constant("outline_size")))
	# ---- 面板标题 ----
	var sp_title := _main.get_node("UI/ScenePanel/SPMain/SPScroll/VBox/SPTitleRow/SPTitle") as Label
	_chk("SPTitle 深色 #0f172a", _col(_label_color(sp_title)) == "#0f172a", _col(_label_color(sp_title)))
	var abc_title := _main.get_node("UI/ABCPanel/VBox/ABCTitle") as Label
	_chk("ABCTitle 深色 #0f172a", _col(_label_color(abc_title)) == "#0f172a", _col(_label_color(abc_title)))
	var abc_note := _main.get_node("UI/ABCPanel/VBox/ABCNote") as Label
	_chk("ABCNote 深色 #475569", _col(_label_color(abc_note)) == "#475569", _col(_label_color(abc_note)))
	_chk("ABCNote 18px（改版放大）", abc_note.get_theme_font_size("font_size") == 18, str(abc_note.get_theme_font_size("font_size")))
	# ---- 场景面板数值列（调 set_live 生成一行再查） ----
	var panel = _main.get_node("UI/ScenePanel")
	panel.call("set_live", [["储能 SOC", "56% · 215 kWh"]], [])
	var live_box = _main.get_node("UI/ScenePanel/SPMain/SPScroll/VBox/SPLive")
	var row = live_box.get_child(0)
	var vlab := row.get_child(1) as Label
	_chk("面板数值列深色 #1e293b", _col(_label_color(vlab)) == "#1e293b", _col(_label_color(vlab)))
	_chk("面板数值列 18px（改版放大）", vlab.get_theme_font_size("font_size") == 18, str(vlab.get_theme_font_size("font_size")))
	# ---- 3D labels: large font + small pixel_size (fixed_size = as if 1m away) ----
	# screen px = font_size * pixel_size * vp_h / (2*tan(fov/2)); 64 * 0.0003615
	# ~= 16px at 720p/55deg. Old 16 * 0.012 rendered ~133px with a ~33px outline.
	var labels = _main.get_node("Labels")
	var found := false
	for d in labels.defs:
		var l = d["label"] as Label3D
		if l != null and l.text == "好学":
			found = true
			_chk("Label3D 好学 fixed_size", l.fixed_size == true, "fixed=" + str(l.fixed_size))
			_chk("Label3D font_size 64 (crisp glyphs)", l.font_size == 64, "size=" + str(l.font_size))
			_chk("Label3D pixel_size ~0.00036 (16px @720p)", l.pixel_size > 0.0002 and l.pixel_size < 0.0006, "px=" + str(l.pixel_size))
			_chk("Label3D outline 16 (scales with font)", l.outline_size == 16, "outline=" + str(l.outline_size))
			_chk("Label3D 好学有中文字体", l.font != null and l.font.has_char(0x4e00), "font=" + str(l.font != null))
	if not found:
		_chk("Label3D 好学存在", false, "defs 里没找到")
	# ---- Interior cameras must sit inside the room (old ones were outside/above) ----
	var sc = _main.scenes_data["scenes"]
	var dcam = sc["dist"]["cam"]
	_chk("dist cam inside room (dist<=8, target y<2.5)", float(dcam["dist"]) <= 8.0 and float(dcam["target"][1]) < 2.5, str(dcam))
	var ccam = sc["classroom"]["cam"]
	_chk("classroom cam inside room (dist<=8, target y<2.5)", float(ccam["dist"]) <= 8.0 and float(ccam["target"][1]) < 2.5, str(ccam))
	var wsys2 = _main.get_node("Weather")
	# F4（2026-11-24）：雾 0.0005→0.0002——晴天总览地面偏淡，雾色偏蓝是其中一份。
	_chk("fog density 0.0002 (F4: less blue haze)", absf(wsys2.env.environment.fog_density - 0.0002) < 0.00001, str(wsys2.env.environment.fog_density))
	# R2-T7：色调映射保持 LINEAR。ACES 已探针证伪：GL Compatibility 下 ACES
	# 全帧提亮（天空 (112,176,186)→(164,217,223)、草地 G 176→225），冲破
	# F4 的 SPEC 锚点。tonemap_mode 0 = LINEAR。
	_chk("R2-T7：色调映射 LINEAR（ACES 探针证伪，全帧提亮破 SPEC）", wsys2.env.environment.tonemap_mode == Environment.TONE_MAPPER_LINEAR, str(wsys2.env.environment.tonemap_mode))
	var sun2 = _main.get_node("Sun") as DirectionalLight3D
	# 阴影必须开启（Forward+，2026-12-05 画质轮）：渲染器已由 gl_compatibility
	# 改为 forward_plus（project.godot），太阳阴影开、PSSM 4 分割、420m 全覆盖
	#（scenes/main.tscn）。Forward+ 的阴影路径不洗白地面，F4 的旧锁失效。
	# --- F4 探针数据（2026-11-24），已过期、仅限 GL Compatibility，作历史记录保留 ---
	# 当时探针证实：太阳开阴影时地面被洗白。最小对照（平色地面 #4F9D43、
	# 同一环境/太阳/机位）：阴影关 (75,156,87) 近反照率，阴影开 (99,226,121)，
	# G 直顶 226；草地 #69B45D：阴影关 (95,177,111) 近 SPEC #69B45E，阴影开
	# (128,255,156)。bias/ortho/maxdist/blur 全测过均无变化，
	# shadow_normal_bias=0 也只到 (78,191,105)。该结论只在 Compatibility
	# 的阴影路径下成立；Forward+ 下开阴影不再洗白，旧锁“阴影必须保持关闭”作废。
	_chk("sun shadows on (Forward+: real shadows, PSSM 4 splits, 420m)", sun2 != null and sun2.shadow_enabled and sun2.directional_shadow_mode == DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS and absf(sun2.directional_shadow_max_distance - 420.0) < 0.01, "shadow=" + str(sun2.shadow_enabled if sun2 != null else "no-sun") + " mode=" + str(sun2.directional_shadow_mode if sun2 != null else -1) + " maxdist=" + str(sun2.directional_shadow_max_distance if sun2 != null else -1.0))
	# ---- 运行方式对照表保供列 ----
	var ui = _main.get_node("UI")
	var grid = _main.get_node("UI/ABCPanel/VBox/ABCGrid") as GridContainer
	# 网格按行排列：表头 7 个，现状/本研究各 7 个。保供列是每行第 7 个（索引 13、20）
	var cells := grid.get_children()
	_chk("对照网格 21 个格（7 表头 + 14 数据）", cells.size() == 21, "size=" + str(cells.size()))
	if cells.size() == 21:
		var base_bk := cells[13] as Label
		var study_bk := cells[20] as Label
		_chk("现状 保供 7.91h 达标（绿）", base_bk.text.find("7.91h") >= 0 and _col(_label_color(base_bk)) == "#047857", base_bk.text + " " + _col(_label_color(base_bk)))
		_chk("本研究 保供 4.40h 达标（绿）", study_bk.text.find("4.40h") >= 0 and _col(_label_color(study_bk)) == "#047857", study_bk.text + " " + _col(_label_color(study_bk)))
		var study_name := cells[14] as Label
		_chk("本研究行名绿色 #047857（bold 不覆盖）", _col(_label_color(study_name)) == "#047857", _col(_label_color(study_name)))
		# ---- 对照表模糊化（1129 改版：kWh/元/kg/kW 到十位，底层 JSON 保持精确）----
		var base_grid := cells[8] as Label
		var base_cost := cells[9] as Label
		var base_co2 := cells[10] as Label
		var base_peak := cells[11] as Label
		var study_grid := cells[15] as Label
		var study_cost := cells[16] as Label
		var study_co2 := cells[17] as Label
		var study_peak := cells[18] as Label
		_chk("对照表外购模糊到十位（2,480 / 2,390）", base_grid.text == "2,480" and study_grid.text == "2,390", base_grid.text + " / " + study_grid.text)
		_chk("对照表电费模糊到十位（1,120 / 1,070）", base_cost.text == "1,120" and study_cost.text == "1,070", base_cost.text + " / " + study_cost.text)
		_chk("对照表碳模糊到十位（1,440 / 1,390）", base_co2.text == "1,440" and study_co2.text == "1,390", base_co2.text + " / " + study_co2.text)
		_chk("对照表峰值模糊到十位（330 / 270）", base_peak.text == "330" and study_peak.text == "270", base_peak.text + " / " + study_peak.text)
		_chk("注释模糊到十位（90 kWh / 50 元）且年总量与调度分开（30.7 万元 / 320.5 吨 / 12,255 元 / 12.8 吨）", abc_note.text.find("90 kWh") >= 0 and abc_note.text.find("50 元") >= 0 and abc_note.text.find("含光伏自用") >= 0 and abc_note.text.find("30.7 万元") >= 0 and abc_note.text.find("320.5 吨") >= 0 and abc_note.text.find("协同调度年净收益 12,255 元") >= 0 and abc_note.text.find("12.8 吨") >= 0, abc_note.text)
		_chk("注释无精确旧数（51.14 / 1618.92）", abc_note.text.find("51.14") < 0 and abc_note.text.find("1618.92") < 0, abc_note.text)
		# ---- strategies.json 数字口径（F 套，2026-12-09 新 PDF）----
		_chk("本研究碳排 1392.22（F 套）", absf(float(_main.strat_data["strategies"]["study"]["co2_kg_day"]) - 1392.22) < 0.001, str(_main.strat_data["strategies"]["study"]["co2_kg_day"]))
		_chk("日减碳 -51.16（F 套）", absf(float(_main.strat_data["delta_vs_base"]["co2_kg_day"]) + 51.16) < 0.001, str(_main.strat_data["delta_vs_base"]["co2_kg_day"]))
		_chk("协同调度年减碳 12.8 吨（F 套）", absf(float(_main.strat_data["annual"]["save_co2_t"]) - 12.8) < 0.01, str(_main.strat_data["annual"]["save_co2_t"]))
	_chk("含光伏自用年省电费 30.7 万元（2026-12-18 用户确认）", absf(float(_main.strat_data["annual"]["total_with_pv_self_save_yuan_year"]) - 307000.0) < 0.01, str(_main.strat_data["annual"]["total_with_pv_self_save_yuan_year"]))
	_chk("含光伏自用年减碳 320.5 吨（2026-12-18 用户确认）", absf(float(_main.strat_data["annual"]["total_with_pv_self_save_co2_t"]) - 320.5) < 0.01, str(_main.strat_data["annual"]["total_with_pv_self_save_co2_t"]))
	_chk("协同调度年净收益仍为 12,255 元（约 1.2 万元）", absf(float(_main.strat_data["annual"]["net_yuan_year"]) - 12255.0) < 0.01, str(_main.strat_data["annual"]["net_yuan_year"]))
	# ---- 字体子集覆盖（2026-12-18 Mac 验收帧发现备/研/万/其豆腐块）----
	var _font := load("res://assets/fonts/NotoSansSC-Regular.ttf") as Font
	var _missing := ""
	for _ch in "备研万其现状本研究含光伏自用协同调度年省电费减碳净收益":
		if _font == null or not _font.has_char(_ch.unicode_at(0)):
			_missing += _ch
	_chk("字体子集含对照表全部关键字（备/研/万/其等）", _missing == "", "missing=" + _missing)
	# ---- 图表放大缩小（2026-12-18 用户要求每个图表都支持）----
	var _sp_chart = _main.get_node("UI/ScenePanel")
	var _zb = _sp_chart.chart_zoom_button()
	_chk("图表放大按钮存在（SPChartZoomBtn）", _zb != null and _zb.text in ["放大图表", "缩小图表"], _zb.text if _zb != null else "null")
	_sp_chart.set_chart_large(true)
	_chk("点放大图表后图表变大（640×360）", _sp_chart.is_chart_large() and _sp_chart.chart.custom_minimum_size == Vector2(640, 360), str(_sp_chart.chart.custom_minimum_size))
	_sp_chart.chart.reset_view()
	var _v0: Vector2 = _sp_chart.chart.view_range()
	_sp_chart.chart.zoom_at(12.0, 0.3)
	var _v1: Vector2 = _sp_chart.chart.view_range()
	_chk("滚轮缩放后横轴时间范围变窄", (_v1.y - _v1.x) < (_v0.y - _v0.x) * 0.5, str(_v0) + " -> " + str(_v1))
	_sp_chart.chart.pan_by_hours(1.0)
	var _v2: Vector2 = _sp_chart.chart.view_range()
	_chk("拖动平移后范围移动且跨度不变", absf((_v2.y - _v2.x) - (_v1.y - _v1.x)) < 0.01 and absf(_v2.x - _v1.x) > 0.5, str(_v1) + " -> " + str(_v2))
	_sp_chart.chart.reset_view()
	var _v3: Vector2 = _sp_chart.chart.view_range()
	_chk("双击重置恢复全天范围", absf(_v3.x - _v0.x) < 0.01 and absf(_v3.y - _v0.y) < 0.01, str(_v3))
	_sp_chart.set_chart_large(false)
	_chk("点缩小图表后恢复（360×180）", not _sp_chart.is_chart_large() and _sp_chart.chart.custom_minimum_size == Vector2(360, 180), str(_sp_chart.chart.custom_minimum_size))
	# ---- 模拟调速（2026-12-19 用户上台前要求）：五档按钮/默认 1×/倍率实测 ----
	var _spd_ok := true
	var _spd_detail := ""
	for _tier in [0.5, 1.0, 2.0, 4.0, 8.0]:
		var _sb = ui.speed_button(_tier)
		if _sb == null or not _sb.visible:
			_spd_ok = false
			_spd_detail += str(_tier) + "缺 "
		else:
			_spd_detail += _sb.text + " "
	_chk("调速五档按钮存在（0.5×/1×/2×/4×/8×）", _spd_ok, _spd_detail)
	_chk("调速默认 1× 且高亮", absf(float(_main.sim_speed) - 1.0) < 0.001 and ui.speed_button(1.0).button_pressed, "sim_speed=" + str(_main.sim_speed))
	var _hour_save: float = _main.hour
	var _playing_save: bool = _main.playing
	_main.hour = 9.0
	_main.playing = true
	ui.set_speed(1.0)
	_main.advance_sim(2.0)
	var _adv1: float = _main.hour - 9.0
	_main.hour = 9.0
	ui.set_speed(4.0)
	_chk("切 4× 后 main 倍率与高亮同步", absf(float(_main.sim_speed) - 4.0) < 0.001 and ui.speed_button(4.0).button_pressed and not ui.speed_button(1.0).button_pressed, "sim_speed=" + str(_main.sim_speed))
	_main.advance_sim(2.0)
	var _adv4: float = _main.hour - 9.0
	_chk("4× 推进约为 1× 的 4 倍", _adv1 > 0.99 and absf(_adv4 - _adv1 * 4.0) < 0.001, "1x推进=" + str(_adv1) + "h 4x推进=" + str(_adv4) + "h")
	_main.playing = false
	_main.hour = 9.0
	_main.advance_sim(2.0)
	_chk("暂停切档不推进", absf(float(_main.hour) - 9.0) < 0.001, "hour=" + str(_main.hour))
	ui.set_speed(1.0)
	_main.hour = 9.0
	_main.playing = true
	_main.advance_sim(2.0)
	_chk("切回 1× 恢复原速率（2 秒 1 小时）", absf(float(_main.hour) - 10.0) < 0.001, "hour=" + str(_main.hour))
	_main.hour = _hour_save
	_main.playing = _playing_save
	ui.set_speed(1.0)
	# ---- 图表舒适带绿（源码级：只查“24–28℃ 舒适带”那行文字色；SOC 线/图例色块用 #059669 是合法的，
	#      它们不是文字，B 报告也认可“色块 + 深色字”模式） ----
	var charts_src := FileAccess.get_file_as_string("res://scripts/charts.gd")
	var band_idx := charts_src.find("24–28℃ 舒适带")
	var band_line := charts_src.substr(band_idx, 120) if band_idx >= 0 else ""
	_chk("charts.gd 舒适带文字用 #047857", band_idx >= 0 and band_line.find("047857") >= 0, band_line.left(80))
	# ---- P2-4 按钮样式统一（UITokens 一套 token） ----
	var play_btn := _main.get_node("UI/TopBar/HBox/PlayButton") as Button
	var play_normal := play_btn.get_theme_stylebox("normal") as StyleBoxFlat
	_chk("实色按钮 normal 白底", play_normal != null and _col(play_normal.bg_color) == "#ffffff", _col(play_normal.bg_color) if play_normal != null else "null")
	_chk("实色按钮字色 #1e293b", _col(play_btn.get_theme_color("font_color")) == "#1e293b", _col(play_btn.get_theme_color("font_color")))
	var play_focus := play_btn.get_theme_stylebox("focus") as StyleBoxFlat
	_chk("实色按钮焦点环 ≥2px（P3-6）", play_focus != null and play_focus.border_width_left >= 2, str(play_focus.border_width_left) if play_focus != null else "null")
	var abc_tgl := _main.get_node("UI/TopBar/HBox/ABCToggle") as Button
	var abc_normal := abc_tgl.get_theme_stylebox("normal") as StyleBoxFlat
	_chk("ABCToggle 同款实色按钮", abc_normal != null and _col(abc_normal.bg_color) == "#ffffff", _col(abc_normal.bg_color) if abc_normal != null else "null")
	var scene_btn := _main.get_node("UI/SceneBar/HBox/BtnOverview") as Button
	_chk("玻璃按钮 normal 仍透明", scene_btn.get_theme_stylebox("normal") is StyleBoxEmpty, str(scene_btn.get_theme_stylebox("normal")))
	var glass_focus := scene_btn.get_theme_stylebox("focus") as StyleBoxFlat
	_chk("玻璃按钮焦点环 ≥2px（P3-6）", glass_focus != null and glass_focus.border_width_left >= 2, str(glass_focus.border_width_left) if glass_focus != null else "null")
	# ---- P2-1 窄屏分支（390px） ----
	ui.call("_apply_narrow_layout", 390.0)
	var mode_chip := _main.get_node("UI/TopBar/HBox/ModeChip") as Label
	_chk("390px 模式芯片隐藏", not mode_chip.visible, str(mode_chip.visible))
	var tslider := _main.get_node("UI/TopBar/HBox/TimeSlider") as HSlider
	_chk("390px 时间滑杆隐藏", not tslider.visible, str(tslider.visible))
	_chk("390px 场景按钮字 13px", scene_btn.get_theme_font_size("font_size") == 13, str(scene_btn.get_theme_font_size("font_size")))
	var abc_panel := _main.get_node("UI/ABCPanel") as PanelContainer
	_chk("390px ABC 面板满宽", abc_panel.offset_left == -366.0, str(abc_panel.offset_left))
	_chk("390px ABC 表格字 16px（改版放大，窄屏降一档）", (grid.get_child(0) as Label).get_theme_font_size("font_size") == 16, str((grid.get_child(0) as Label).get_theme_font_size("font_size")))
	ui.call("_apply_narrow_layout", 1280.0)
	_chk("1280px 恢复：模式芯片可见", mode_chip.visible, str(mode_chip.visible))
	_chk("1280px 恢复：滑杆可见", tslider.visible, str(tslider.visible))
	_chk("1280px 恢复：场景按钮字 16px", scene_btn.get_theme_font_size("font_size") == 16, str(scene_btn.get_theme_font_size("font_size")))
	_chk("1280px 恢复：ABC 面板 680px（改版加宽）", abc_panel.offset_left == -692.0, str(abc_panel.offset_left))
	# ---- ABC/场景面板重叠（两者同开时场景面板下移） ----
	var sp_panel := _main.get_node("UI/ScenePanel") as PanelContainer
	abc_panel.visible = true
	sp_panel.visible = true
	ui.call("layout_panels")
	_chk("双开：场景面板顶 = ABC 底 + 12", sp_panel.offset_top == 452.0, str(sp_panel.offset_top))
	_chk("双开：场景面板底贴场景栏上方（-76：16 图回归，-84 时“车辆 1”行被底缘切一半）", sp_panel.anchor_bottom == 1.0 and sp_panel.offset_bottom == -76.0, str(sp_panel.offset_bottom))
	abc_panel.visible = false
	ui.call("layout_panels")
	_chk("单开：场景面板恢复顶 60", sp_panel.offset_top == 60.0, str(sp_panel.offset_top))
	sp_panel.visible = false
	# ---- 总览偏淡修复（天空/地面加深） ----
	var wsys = _main.get_node("Weather")
	var sky_mat = wsys._sky.sky_material as ProceduralSkyMaterial
	_chk("白天天顶色加深 #63a9b4 (F4 B: 顶色 B 230->180)", _col(sky_mat.sky_top_color) == "#63a9b4", _col(sky_mat.sky_top_color))
	var ground_mi := _main.get_node("Campus").get_child(0) as MeshInstance3D
	_chk("地面绿加深 #4f9d43", ground_mi != null and _col((ground_mi.material_override as StandardMaterial3D).albedo_color) == "#4f9d43", _col((ground_mi.material_override as StandardMaterial3D).albedo_color) if ground_mi != null else "null")
	# ---- P3-4 减弱动效：停闪电、云漂移与树摆 ----
	_main.call("_set_reduced_motion", true)
	_chk("减弱模式已贯通 weather", wsys.reduced_motion == true, str(wsys.reduced_motion))
	wsys.call("set_weather", "storm")
	var cx0: float = (wsys.clouds[0] as MeshInstance3D).position.x
	wsys.call("update_frame", 12.0, 1.0)
	wsys.call("update_frame", 12.0, 1.0)
	_chk("减弱模式云不漂移", (wsys.clouds[0] as MeshInstance3D).position.x == cx0, str((wsys.clouds[0] as MeshInstance3D).position.x - cx0))
	_chk("减弱模式暴雨不闪电", wsys.flash_light.light_energy == 0.0, str(wsys.flash_light.light_energy))
	var canopy0 = _main.campus.tree_canopies[0] as Node3D
	_main._t += 1.0
	_main.call("_update_visuals", _main.sim.state_at(9.0), 0.016)
	var rot_a: float = canopy0.rotation.z
	_main._t += 1.0
	_main.call("_update_visuals", _main.sim.state_at(9.0), 0.016)
	_chk("减弱模式树不摆", canopy0.rotation.z == rot_a, str(canopy0.rotation.z - rot_a))
	_main.call("_set_reduced_motion", false)
	wsys.call("set_weather", "sunny")
	# ---- R2-T12 云返工：实拍云片贴图 + 五档云量/贴图联动 ----
	_chk("云贴图已加载（puff/storm 非空）", wsys.puff_tex != null and wsys.storm_tex != null, "")
	_chk("云组 7 组 + 小云片 14 张", wsys.clouds.size() == 7 and wsys.cloud_sats.size() == 14, str(wsys.clouds.size()) + "/" + str(wsys.cloud_sats.size()))
	_chk("云用 billboard 贴图（主云片为 QuadMesh + BILLBOARD）", (wsys.clouds[0] as MeshInstance3D).mesh is QuadMesh and (wsys.cloud_mats[0] as StandardMaterial3D).billboard_mode == BaseMaterial3D.BILLBOARD_ENABLED, "")
	_chk("云材质挂 puff 贴图（晴天）", (wsys.cloud_mats[0] as StandardMaterial3D).albedo_texture == wsys.puff_tex, "")
	var _vis_groups := func() -> int:
		var _n := 0
		for _c in wsys.clouds:
			if (_c as MeshInstance3D).visible:
				_n += 1
		return _n
	_chk("晴天云量 1 组（cloud_cover 0.08）", _vis_groups.call() == 1, str(_vis_groups.call()))
	wsys.call("set_weather", "cloudy")
	_chk("多云云量 3 组（cloud_cover 0.45）", _vis_groups.call() == 3, str(_vis_groups.call()))
	wsys.call("set_weather", "overcast")
	_chk("阴天云量 5 组（cloud_cover 0.75）", _vis_groups.call() == 5, str(_vis_groups.call()))
	wsys.call("set_weather", "rain")
	_chk("雨天云量 6 组 + 换 storm 贴图（cloud_cover 0.92）", _vis_groups.call() == 6 and (wsys.cloud_mats[0] as StandardMaterial3D).albedo_texture == wsys.storm_tex, str(_vis_groups.call()))
	wsys.call("set_weather", "storm")
	_chk("暴雨云量 7 组 + storm 贴图（cloud_cover 1.0）", _vis_groups.call() == 7 and (wsys.cloud_mats[0] as StandardMaterial3D).albedo_texture == wsys.storm_tex, str(_vis_groups.call()))
	_chk("暴雨云团放大 1.25×（主云片 scale）", absf((wsys.clouds[0] as MeshInstance3D).scale.x - 1.25) < 0.01, str((wsys.clouds[0] as MeshInstance3D).scale))
	wsys.call("set_weather", "sunny")
	_chk("回晴天：云量恢复 1 组 + puff 贴图", _vis_groups.call() == 1 and (wsys.cloud_mats[0] as StandardMaterial3D).albedo_texture == wsys.puff_tex, str(_vis_groups.call()))
	# ---- P3-2 colors.csv 落到工程内 ----
	_chk("data/colors.csv 存在", FileAccess.file_exists("res://data/colors.csv"), "")
	var csv_txt := FileAccess.get_file_as_string("res://data/colors.csv")
	_chk("colors.csv 有 SaaS 行", csv_txt.find("SaaS (General)") >= 0, csv_txt.left(60))
	# ---- P3-7 → 字形：界面文字不再用箭头字形 ----
	var main_src := FileAccess.get_file_as_string("res://scripts/main.gd")
	_chk("界面文字无 DC→AC 箭头", main_src.find("DC→AC") < 0, "")
	_chk("逆变器状态改文字 DC 转 AC", main_src.find("DC 转 AC") >= 0, "")
	# ---- 本轮三处修复：储能风扇高度 / 雨天阳光光尘 / 雨天 V2G 弧线 ----
	# 风扇已按 v6h-fix2-1 平放（storage_interior.gd）：hub 为 r0.20、高 0.10
	# 的平放小圆盘，中心 (1.95, 2.605, 0)；叶片为 (0.34, 0.03, 0.10) 平放盒，
	# 中心 (1.95, 2.675, 0)。旧竖盘口径（中心 y 3.105、hub r0.55、X 2.4、
	# Z 0.32 / 叶片 Z 0.40）已随 fix2-1 作废，断言按平放口径重写。
	var sto = _main.sto_interior
	# ---- GLB 对齐修补：风扇 X / 流光点 / 检修灯带（storage.glb 实测）----
	var sto_hub: MeshInstance3D = null
	var sto_strip: MeshInstance3D = null
	if sto != null:
		for ch in sto.get_children():
			if ch is MeshInstance3D:
				var mi := ch as MeshInstance3D
				if mi.mesh is CylinderMesh and absf((mi.mesh as CylinderMesh).top_radius - 0.2) < 0.001:
					sto_hub = mi
				if mi.mesh is BoxMesh and (mi.mesh as BoxMesh).size.is_equal_approx(Vector3(8.0, 0.08, 0.3)):
					sto_strip = mi
	_chk("储能风扇叶片中心 y=2.675（平放：盘顶 2.655+0.015+0.005）", sto != null and absf(sto.fan.position.y - 2.675) < 0.001, str(sto.fan.position.y) if sto != null else "null")
	_chk("储能风扇盘底 2.555m（hub 中心 2.605−高 0.10/2，柜顶 2.55+0.005）", sto_hub != null and absf((sto_hub.position.y - 0.05) - 2.555) < 0.001, str(sto_hub.position.y - 0.05) if sto_hub != null else "null")
	_chk("风扇盘中心 X=1.95（平放小盘，避让 GLB 自带风扇 X 2.2–2.6）", sto_hub != null and absf(sto_hub.position.x - 1.95) < 0.001, str(sto_hub.position.x) if sto_hub != null else "null")
	_chk("风扇盘东缘 2.15 在 GLB 壳东墙 4.3 内", sto_hub != null and sto_hub.position.x + 0.2 < 4.3, str(sto_hub.position.x + 0.2) if sto_hub != null else "null")
	_chk("风扇盘 Z=0.0（X 向与 GLB PCS 风扇留隙：盘 X 1.75–2.15）", sto_hub != null and absf(sto_hub.position.z) < 0.001, str(sto_hub.position.z) if sto_hub != null else "null")
	_chk("风扇叶片 Z=0.0（平放盘面内，扫掠半径 0.177<0.20）", sto != null and absf(sto.fan.position.z) < 0.001, str(sto.fan.position.z) if sto != null else "null")
	var dot_xs := {}
	var dot_ok: bool = sto != null and sto.flow_dots.size() == 9
	if dot_ok:
		for d in sto.flow_dots:
			var dd := d as MeshInstance3D
			dot_xs[snappedf(dd.position.x, 0.01)] = true
			if absf(dd.position.z - 0.58) >= 0.001:
				dot_ok = false
	_chk("流光点 9 个、X 列 −2.4/−0.8/0.8（3 台电池柜中心）", dot_ok and dot_xs.has(-2.4) and dot_xs.has(-0.8) and dot_xs.has(0.8), str(dot_xs.keys()))
	_chk("流光点 Z=0.58（球后缘 0.50 恰贴柜前脸，格栅相交 ≤0.014）", dot_ok, "")
	_chk("流光点半径 r=0.08（近拍直径约 23px，不再是 40px 大圆点）", sto != null and sto.flow_dots.size() > 0 and absf(((sto.flow_dots[0] as MeshInstance3D).mesh as SphereMesh).radius - 0.08) < 0.001, "")
	var dot_ys := [0.3, 1.335, 2.37]
	var dot_rows_ok: bool = sto != null and sto.flow_dots.size() == 9
	if dot_rows_ok:
		for k in range(9):
			if absf((sto.flow_dots[k] as MeshInstance3D).position.y - dot_ys[k / 3]) >= 0.001:
				dot_rows_ok = false
	_chk("流光点静态行 Y 0.3/1.335/2.37", dot_rows_ok, "")
	if sto != null:
		sto.call("update_frame", 100.0, 5.0, 0.016)
		var dot_range_ok := true
		for d in sto.flow_dots:
			var yy := (d as MeshInstance3D).position.y
			if yy < 0.3 - 0.001 or yy > 2.37 + 0.001:
				dot_range_ok = false
		_chk("流光点动画行程 Y 0.3–2.37（球顶缘 2.45，柜顶下留 0.10m）", dot_range_ok, "")
		# 顶端越界扫查（run 45297927902 的 10 号特写：行程顶端球顶 2.64 越过柜顶
		# 2.55，右上点浮在屋顶线上；01cce8dc 修到 2.47 后球顶缘 2.55 恰贴柜顶线，
		# #101/#102 近拍仍见个别点顶端贴线）：多 t 扫一遍行程，球顶缘 ≤2.50
		#（柜顶 −0.05m）、球底缘 ≥0.14。
		var _dot_r := 0.08
		if sto.flow_dots.size() > 0:
			_dot_r = ((sto.flow_dots[0] as MeshInstance3D).mesh as SphereMesh).radius
		var _dot_edge_ok := true
		var _dot_max_top := 0.0
		var _t := 0.0
		while _t <= 6.0:
			sto.call("update_frame", 100.0, _t, 0.016)
			for d in sto.flow_dots:
				var yy2 := (d as MeshInstance3D).position.y
				_dot_max_top = maxf(_dot_max_top, yy2 + _dot_r)
				if yy2 + _dot_r > 2.501 or yy2 - _dot_r < 0.14:
					_dot_edge_ok = false
			_t += 0.25
		_chk("流光点球顶缘 ≤2.50 / 球底缘 ≥0.14（行程全程柜顶下留 ≥0.05m、不沉踢脚）", _dot_edge_ok, "")
		_chk("流光点行程顶端球顶缘 2.45 ≤ 柜顶 2.55−0.05（留 0.10m 余量）", _dot_max_top <= 2.501, str(_dot_max_top))
		# 采样扫查到不了 u≈1 的真顶端（上轮反向验证：旧 2.17 下采样仍全过），
		# 行程顶端以源码跨度为准：0.3+u*2.07 → 顶 2.37，球顶缘 2.45。
		var _sto_src := FileAccess.get_file_as_string("res://scripts/storage_interior.gd")
		_chk("流光点动画跨度源码 u*2.07（行程顶 2.37，球顶缘 2.45）", _sto_src.find("u * 2.07") >= 0 and _sto_src.find("u * 2.17") < 0, "")
	_chk("检修灯带中心 y=5.415（底面 5.375 恰贴 GLB 屋顶顶）", sto_strip != null and absf(sto_strip.position.y - 5.415) < 0.001, str(sto_strip.position.y) if sto_strip != null else "null")
	_chk("检修灯带底面 5.375 不埋入屋顶", sto_strip != null and absf((sto_strip.position.y - 0.04) - 5.375) < 0.001, str(sto_strip.position.y - 0.04) if sto_strip != null else "null")
	var pv = _main.pv_detail
	# 阳光粒子化：旧 4 面斜板 ray_planes 与 8 个黄球 flow_dots 已删，改为
	# 两层 GPUParticles3D 阳光光尘（主层 sun_dust + 稀疏大颗粒层 sun_dust_far，
	# 门控相同：pv_kw > 2.0 且 pv_factor > 0.30 时发射，visible 本身不切换）。
	# _make_dust_layer 未给节点改名，按名取不到，故直接读脚本变量；读不到
	# 时回退到 pv_detail 下的 GPUParticles3D 子节点（按添加顺序：主层在先）。
	var pv_dust: GPUParticles3D = pv.get("sun_dust") as GPUParticles3D
	var pv_dust_far: GPUParticles3D = pv.get("sun_dust_far") as GPUParticles3D
	if pv_dust == null or pv_dust_far == null:
		var _found: Array[GPUParticles3D] = []
		for c in pv.get_children():
			if c is GPUParticles3D:
				_found.append(c)
		if pv_dust == null and _found.size() > 0:
			pv_dust = _found[0]
		if pv_dust_far == null and _found.size() > 1:
			pv_dust_far = _found[1]
	pv.call("update_frame", 100.0, 0.30, 0.0)
	_chk("雨天 pv_factor=0.30 阳光光尘不发射", pv_dust != null and pv_dust_far != null and (not pv_dust.emitting or not pv_dust.visible) and (not pv_dust_far.emitting or not pv_dust_far.visible), str(pv_dust.emitting) + "/" + str(pv_dust_far.emitting) if pv_dust != null and pv_dust_far != null else "粒子节点未找到")
	pv.call("update_frame", 100.0, 0.45, 0.0)
	_chk("阴天 pv_factor=0.45 阳光光尘发射", pv_dust != null and pv_dust_far != null and pv_dust.emitting and pv_dust.visible and pv_dust_far.emitting and pv_dust_far.visible, str(pv_dust.emitting) + "/" + str(pv_dust_far.emitting) if pv_dust != null and pv_dust_far != null else "粒子节点未找到")
	pv.call("update_frame", 100.0, 0.15, 0.0)
	_chk("暴雨 pv_factor=0.15 阳光光尘不发射", pv_dust != null and pv_dust_far != null and (not pv_dust.emitting or not pv_dust.visible) and (not pv_dust_far.emitting or not pv_dust_far.visible), str(pv_dust.emitting) + "/" + str(pv_dust_far.emitting) if pv_dust != null and pv_dust_far != null else "粒子节点未找到")
	var chg = _main.chg_detail
	chg.call("update_frame", 10.0, 12.0, 0.0, 0.30)
	# run 45297927902 修补：弧线不再随雨天隐藏（旧断言“隐藏”已翻转；阳光光尘
	# 雨天不发射仍在上面三行，不动）。
	_chk("雨天 V2G 弧线流光点显示（不再随雨天隐藏）", (chg.arc_dots[0] as MeshInstance3D).visible, str((chg.arc_dots[0] as MeshInstance3D).visible))
	_chk("雨天 V2G 弧线基线显示（不再随雨天隐藏）", (chg.arc_segs[0] as MeshInstance3D).visible, str((chg.arc_segs[0] as MeshInstance3D).visible))
	chg.call("update_frame", 10.0, 12.0, 0.0, 0.45)
	_chk("阴天 V2G 弧线流光点显示", (chg.arc_dots[0] as MeshInstance3D).visible, str((chg.arc_dots[0] as MeshInstance3D).visible))
	_chk("阴天 V2G 弧线基线显示", (chg.arc_segs[0] as MeshInstance3D).visible, str((chg.arc_segs[0] as MeshInstance3D).visible))
	chg.call("update_frame", 10.0, 12.0, 0.0, 0.15)
	_chk("暴雨 V2G 弧线显示（不再随暴雨隐藏）", (chg.arc_dots[0] as MeshInstance3D).visible, str((chg.arc_dots[0] as MeshInstance3D).visible))
	chg.call("update_frame", 10.0, 12.0, 0.0, 1.0)
	_chk("晴天 12:00 V2G 弧线流光点显示（雨天对照的阳性对照）", (chg.arc_dots[0] as MeshInstance3D).visible, str((chg.arc_dots[0] as MeshInstance3D).visible))
	_chk("晴天 12:00 V2G 弧线基线显示", (chg.arc_segs[0] as MeshInstance3D).visible, str((chg.arc_segs[0] as MeshInstance3D).visible))
	# ---- 覆盖补拍：储能充放电时段流光点（1129 改版重写）----
	# 报告规则（1129 第三轮包 + 96 点 CSV）：初始 SOC 即保留线 0.5561，
	# 不谷充，充电只用午间光伏富余（CSV：充电 11:45–12:45），
	# 放电须等到当日出现过光伏富余充电之后、只在峰段（CSV：放电 18:00–20:30）。
	# 引擎实测（晴天，load_pk 338，2026-12-05 晚峰门控后）：充电 09:45–11:15（光伏富余起）、
	# 放电 18:00–18:45（晚峰，100kW 满功率约 53 分钟放完 87.8 kWh）；08:00 待机（batt=0，不放电）、
	# 12:00 满电待机（SOC 1.0）、18:00 放电 +100kW。旧版 08:00–08:30
	# 放电窗口（SOC 0.90→0.5561）与谷段充电 −80kW 均已废弃。
	var _batt8: float = float((_main.sim.state_at(8.0) as Dictionary)["batt"])
	var _batt12: float = float((_main.sim.state_at(12.0) as Dictionary)["batt"])
	var _batt18: float = float((_main.sim.state_at(18.0) as Dictionary)["batt"])
	_chk("08:00 储能不放电（上午峰段：放电须等光伏富余充电后，batt≤0）", _batt8 <= 1.0, str(_batt8))
	_chk("12:00 储能满电待机 batt=0（SOC 100%，午间富余已充满）", absf(_batt12) <= 1.0, str(_batt12))
	_chk("18:00 储能放电 batt=+100kW（傍晚峰段，流光点近拍时刻）", _batt18 > 1.0, str(_batt18))
	if sto != null:
		sto.call("update_frame", _batt18, 5.0, 0.016)
		_chk("放电时流光点可见（贴柜面）", (sto.flow_dots[0] as MeshInstance3D).visible, str((sto.flow_dots[0] as MeshInstance3D).visible))
		sto.call("update_frame", _batt12, 5.0, 0.016)
		_chk("满电待机时流光点隐藏（12:00，batt=0，既不充也不放）", not (sto.flow_dots[0] as MeshInstance3D).visible, str((sto.flow_dots[0] as MeshInstance3D).visible))
	# ---- 仿真规则（1129 改版：初始 SOC / 谷充 / 碳因子 / SOC 区间）----
	var _plan: Dictionary = _main.sim.plan
	var _soc_a: Array = _plan["soc"]
	var _batt_a: Array = _plan["batt"]
	var _grid_a: Array = _plan["grid"]
	_chk("初始 SOC 0.5561（保留线，旧 0.90 已废弃）", absf(float(_soc_a[0]) - 0.5561) < 0.001, str(_soc_a[0]))
	var _soc_lo := 1.0
	var _soc_hi := 0.0
	for _s in _soc_a:
		_soc_lo = minf(_soc_lo, float(_s))
		_soc_hi = maxf(_soc_hi, float(_s))
	_chk("SOC 区间 0.5561–1.0（旧 0.10–0.95 已废弃）", _soc_lo >= 0.5561 - 0.001 and _soc_hi <= 1.0 + 0.001, str(_soc_lo) + " / " + str(_soc_hi))
	var _valley_chg := false
	for _i in range(96):
		var _h: float = float(_i) * 0.25
		if (_h >= 21.0 or _h < 8.0) and float(_batt_a[_i]) < -0.01:
			_valley_chg = true
	_chk("谷段无充电（不谷充，旧谷段充电分支已删）", not _valley_chg, "")
	var _first_ch := -1
	var _first_dis := -1
	for _i in range(96):
		if _first_ch < 0 and float(_batt_a[_i]) < -0.01:
			_first_ch = _i
		if _first_dis < 0 and float(_batt_a[_i]) > 0.01:
			_first_dis = _i
	_chk("放电只在光伏富余充电之后（首放电晚于首充电）", _first_ch >= 0 and _first_dis > _first_ch, str(_first_ch) + " / " + str(_first_dis))
	var _grid_tot := 0.0
	for _g in _grid_a:
		_grid_tot += float(_g) * 0.25
	_chk("碳排按年均因子 0.5827 折算（不用逐时碳因子累积）", absf(float(_plan["co2"]) - _grid_tot * 0.5827) < 0.01, str(_plan["co2"]) + " vs " + str(_grid_tot * 0.5827))
	# ---- 过场遮罩（1129 改版：TransitionVeil 常驻 alpha 0、不挡点击）----
	var _veil := _main.get_node("UI/TransitionVeil") as ColorRect
	_chk("过场遮罩在场、初始透明", _veil != null and absf(_veil.color.a) < 0.001, str(_veil.color.a) if _veil != null else "null")
	_chk("过场遮罩不挡点击（mouse_filter 忽略）", _veil != null and _veil.mouse_filter == Control.MOUSE_FILTER_IGNORE, str(_veil.mouse_filter) if _veil != null else "null")
	# ---- V2G 弧线场景门控（run 45232401156 的 02-storage 斜穿细线）----
	# 那束橙色细线 + 黄球不是阳光光尘：阳光光尘在 pv_detail 里、储能场景
	# pv_detail.visible=false，且光尘是 GPUParticles3D 粒子（01-pv 的阳光粒子）；
	# 储能图里是 0.12m 细基线 + r0.22 #fb923c 流光点、从 (44,2,76) 到
	# (64,3,−30)，正是 charge_detail 的弧线。弧线只留总览与充电区。
	#（用 state_at(_main.hour) 调 _update_visuals：它会顺带按 SOC 重算机架条
	# 位置，后面的 SOC 条检查按同一 hour 的 SOC 算期望值，用 12:00 会污染。）
	_main.active_scene = "storage"
	_main.call("_update_visuals", _main.sim.state_at(_main.hour), 0.016)
	_chk("V2G 弧线：储能场景不画（不再斜穿柜体）", not _main.chg_detail.visible, str(_main.chg_detail.visible))
	_main.active_scene = "charge"
	_main.call("_update_visuals", _main.sim.state_at(_main.hour), 0.016)
	_chk("V2G 弧线：充电区场景仍画", _main.chg_detail.visible, str(_main.chg_detail.visible))
	_main.active_scene = ""
	_main.call("_update_visuals", _main.sim.state_at(_main.hour), 0.016)
	_chk("V2G 弧线：总览仍画（跨校园能量流的原设计意图）", _main.chg_detail.visible, str(_main.chg_detail.visible))
	# ---- 雨天 V2G 弧线（run 45297927902 修补：旧门控 `pv_factor > 0.30` 把弧线
	# 连同阳光光尘一起藏了，11-charge-rain 放电 54kW 却无线无点）----
	# 直接调 update_frame（绕开场景门控，只验弧线自身的天气门控；段/点的 visible
	# 是自身标志，与父节点 chg_detail.visible 无关）。
	# 12:00 放电 54kW：雨天 0.30 / 暴雨 0.15 / 晴天 1.00 都应显示；
	# 18:00 无放电 0kW：时段门控仍藏（04-charge 行为不变）。
	_main.chg_detail.update_frame(54.0, 12.0, 1.0, 0.30)
	_chk("V2G 弧线：雨天 12:00 放电 54kW 仍显示（基线）", _main.chg_detail.arc_segs[0].visible, str(_main.chg_detail.arc_segs[0].visible))
	_chk("V2G 弧线：雨天 12:00 放电 54kW 流光点仍显示", _main.chg_detail.arc_dots[0].visible, str(_main.chg_detail.arc_dots[0].visible))
	_main.chg_detail.update_frame(54.0, 12.0, 1.0, 0.15)
	_chk("V2G 弧线：暴雨 12:00 放电 54kW 仍显示", _main.chg_detail.arc_segs[0].visible, str(_main.chg_detail.arc_segs[0].visible))
	_main.chg_detail.update_frame(54.0, 12.0, 1.0, 1.0)
	_chk("V2G 弧线：晴天 12:00 放电 54kW 显示（对照）", _main.chg_detail.arc_segs[0].visible, str(_main.chg_detail.arc_segs[0].visible))
	_main.chg_detail.update_frame(0.0, 18.0, 1.0, 1.0)
	_chk("V2G 弧线：18:00 无放电仍隐藏（时段门控未动）", not _main.chg_detail.arc_segs[0].visible, str(_main.chg_detail.arc_segs[0].visible))
	# 恢复：按当前场景重算一遍，免得直接调用的态污染后续检查。
	_main.call("_update_visuals", _main.sim.state_at(_main.hour), 0.016)
	# ---- 小雨雨丝可见性（2026-11-24 修补，run #91 遗留：06/11 雨丝未见）----
	# 真根因是 visibility_aabb：默认 8m 立方，细节机位看不到节点原点
	# (0,45,0) 时整个粒子系统被视锥裁剪（run #97：参数已进包且 verify 全过，
	# 06/11 仍零雨丝）。密度是次要因素：雨天 820 粒也偏稀，一并提到 1800 粒。
	var _wx: WeatherSystem = _main.weather
	# 真根因（run #97 证实）：默认 visibility_aabb 只有 8m 立方，细节机位
	# 看不到节点原点 (0,45,0) 时整个粒子系统被视锥裁剪；必须覆盖发射盒
	# 340×260m + 下落约 50m（局部坐标 x ±170、z ±130、y +1 至 −50）。
	var _va: AABB = _wx.rain.visibility_aabb
	_chk("雨丝：visibility_aabb 覆盖发射盒宽 340m（不被视锥裁剪）", _va.size.x >= 340.0 and _va.position.x <= -170.0 and _va.end.x >= 170.0, str(_va))
	_chk("雨丝：visibility_aabb 覆盖发射盒深 260m + 下落至 y−50", _va.size.z >= 260.0 and _va.position.z <= -130.0 and _va.end.z >= 130.0 and _va.position.y <= -50.0 and _va.end.y >= 1.0, str(_va))
	_main.call("set_weather", "rain")
	_chk("雨丝：雨天 emitting=true（雨确在下）", _wx.rain.emitting, str(_wx.rain.emitting))
	_chk("雨丝：雨天 1800 粒（修前 820，细节机位帧内约 31 条）", _wx.rain.amount == 1800, str(_wx.rain.amount))
	_chk("雨丝：雨天丝 0.15×1.9m（修前 0.12×1.6，加粗加长）", _wx.rain_quad.size.is_equal_approx(Vector2(0.15, 1.9)), str(_wx.rain_quad.size))
	var _rc: Color = _wx.rain_dm.albedo_color
	_chk("雨丝：雨天 alpha 0.85（修前 0.7）", absf(_rc.a - 0.85) < 0.001, str(_rc.a))
	_chk("雨丝：雨天颜色压深蓝灰 #b2cceb（亮背景下有对比，修前近白）", _col(_rc) == "#b2cceb", _col(_rc))
	_main.call("set_weather", "storm")
	_chk("雨丝：暴雨 2200 粒 > 雨天 1800（强度顺序不变，窄幅修复 #4a：2800→2200）", _wx.rain.amount == 2200, str(_wx.rain.amount))
	_chk("雨丝：暴雨丝仍 0.12×1.6m（暴雨原样未动）", _wx.rain_quad.size.is_equal_approx(Vector2(0.12, 1.6)), str(_wx.rain_quad.size))
	_chk("雨丝：暴雨颜色仍近白 #dbf0ff（原样未动）", _col(_wx.rain_dm.albedo_color) == "#dbf0ff", _col(_wx.rain_dm.albedo_color))
	_main.call("set_weather", "sunny")
	_chk("雨丝：晴天 emitting=false（晴天无雨，回归）", not _wx.rain.emitting, str(_wx.rain.emitting))
	_chk("雨丝：五档数值未动（雨 pv 0.30 / 暴雨 0.15）", absf(float((_wx.presets["rain"] as Dictionary)["pv_factor"]) - 0.30) < 0.001 and absf(float((_wx.presets["storm"] as Dictionary)["pv_factor"]) - 0.15) < 0.001, "rain=" + str((_wx.presets["rain"] as Dictionary)["pv_factor"]) + " storm=" + str((_wx.presets["storm"] as Dictionary)["pv_factor"]))
	# ---- 天气加载冒烟（run #97 回归：demo-godot 副本同名类冲突致导出包天气
	# 系统根本没加载，全帧洗白，verify 235 全绿未拦住）----
	# 太阳光能量是最强信号：09:00 晴天约 0.95（R2-T7：0.83→0.95，直射抬、
	# 天光压），暴雨约 0.12（wx_dim×lf 双压暗）；若天气系统未加载/未调光，
	# 两者会相等。晴天须亮（>0.5），暴雨须不到晴天一半。
	_main.call("set_weather", "sunny")
	_wx.update_frame(9.0, 0.016)
	var _sun_e: float = _wx.sun.light_energy
	_main.call("set_weather", "storm")
	_wx.update_frame(9.0, 0.016)
	var _sto_e: float = _wx.sun.light_energy
	_chk("天气冒烟：晴天 09:00 太阳光 >0.5（调光在工作）", _sun_e > 0.5, str(_sun_e))
	_chk("天气冒烟：暴雨 09:00 太阳光 < 晴天一半（天气压暗生效，非洗白）", _sto_e < _sun_e * 0.5, "storm=" + str(_sto_e) + " sunny=" + str(_sun_e))
	# ---- R2-T7 灯光自然化（2026-11-24，用户：灯光太假）----
	# 天光能量之前恒 1.0 全天气不变、雾恒 0.0002 恒蓝白，五档只剩太阳在变；
	# 探针：阴天与雨天草地 G 同为 117。现 sky/ground energy 与雾密度/雾色
	# 都随天气走（晴天正午地面总光照保持 F4 标定，草地 SPEC #69B45E 不动）。
	# 口径与上面太阳光检查一致：set_weather 后立即 update_frame(9.0)。
	var _sky_r2t7: ProceduralSkyMaterial = _main.env_node.environment.sky.sky_material
	_main.call("set_weather", "sunny")
	_wx.update_frame(9.0, 0.016)
	_chk("R2-T7：晴天 09:00 太阳光 ≈0.95（修前 0.83）", absf(_sun_e - 0.95) < 0.03, str(_sun_e))
	_chk("R2-T7：晴天 09:00 天光 sky 能量 ≈0.85（修前恒 1.0，漫射淹没直射）", absf(_sky_r2t7.sky_energy_multiplier - 0.85) < 0.03, str(_sky_r2t7.sky_energy_multiplier))
	_chk("R2-T7：晴天 09:00 地面反弹 ground 能量 ≈0.65（修前恒 1.0）", absf(_sky_r2t7.ground_energy_multiplier - 0.65) < 0.03, str(_sky_r2t7.ground_energy_multiplier))
	_main.call("set_weather", "storm")
	_wx.update_frame(9.0, 0.016)
	# v6h-fix2 暴雨提亮：等值放宽为区间 [旧值, 上限]（下限仍为旧值 0.385，
	# 太阳光仍须 < 晴天一半，见上方冒烟检查；提亮后新值由 phase 17 下限锁）。
	_chk("R2-T7：暴雨 09:00 天光 sky 能量 ≥0.385（旧值，下限；提亮可上浮至 0.85）", _sky_r2t7.sky_energy_multiplier >= 0.385 - 0.03 and _sky_r2t7.sky_energy_multiplier <= 0.85, str(_sky_r2t7.sky_energy_multiplier))
	_chk("R2-T7：暴雨 09:00 雾密度 ≤0.0011（旧值，上限；提亮可减薄至 0.0002）", _main.env_node.environment.fog_density >= 0.0002 and _main.env_node.environment.fog_density <= 0.0011 + 0.00005, str(_main.env_node.environment.fog_density))
	_main.call("set_weather", "rain")
	_wx.update_frame(9.0, 0.016)
	_chk("R2-T7：雨天 09:00 雾密度 0.0008（五档雾厚递进）", absf(_main.env_node.environment.fog_density - 0.0008) < 0.00005, str(_main.env_node.environment.fog_density))
	_chk("R2-T7：雨天 09:00 天光 < 晴天（档位拉开，修前恒 1.0）", _sky_r2t7.sky_energy_multiplier < 0.85, str(_sky_r2t7.sky_energy_multiplier))
	_main.call("set_weather", "sunny")
	_wx.update_frame(9.0, 0.016)
	# ---- 天气冒烟补项（本轮新增，与上面两项太阳光检查互补）----
	# A：节点/setup 断言——#97 里脚本加载失败时 setup() 不跑，main.tscn 的
	# Environment_main 本就没有 sky（background_mode=1 纯色），sky 没挂即 setup 没跑。
	_chk("天气冒烟：Weather 节点在场且 setup 已跑（sky 已挂、雨粒子在场）", _main.weather != null and _main.env_node.environment.sky != null and _wx.rain != null, "weather=" + str(_main.weather != null) + " sky=" + str(_main.env_node.environment.sky != null) + " rain=" + str(_wx.rain != null))
	# B：重名类扫描——#97 的真根因：demo-godot/ 副本与根副本同名类冲突，
	# 导出包天气系统根本没加载；daaad2b7 已去掉副本类名，本项锁死“全仓仅一处”，
	# 后人再推带类名的副本时 verify 直接 FAIL。
	# 泛化（审计 40872866 建议 3）：WeatherSystem 单项保留，另加通用扫描——
	# 一次扫描共用：任一 class_name 出现 ≥2 即 FAIL，不只天气类。
	# 当前全仓 19 个全局类名全部唯一（total=19，dup 为空）。
	var _cn_counts := {}
	_scan_class_names("res://", _cn_counts)
	var _wx_n := int(_cn_counts.get("WeatherSystem", 0))
	_chk("天气冒烟：class_name WeatherSystem 全仓仅一处（无重名类冲突）", _wx_n == 1, "count=" + str(_wx_n))
	var _cn_dup: Array[String] = []
	for _k in _cn_counts.keys():
		if int(_cn_counts[_k]) >= 2:
			_cn_dup.append(String(_k) + "×" + str(_cn_counts[_k]))
	_cn_dup.sort()
	_chk("全局类名无重复：全仓 class_name 各仅一处（任一重名即 #97 式冲突）", _cn_dup.is_empty(), "total=" + str(_cn_counts.size()) + " dup=[" + ", ".join(_cn_dup) + "]")
	# C：天空压暗——任务项 1 的状态版（无头不渲染，量决定渲染的天空顶色）：
	# 09:00 晴天顶色 #63a9b4（亮度约 0.61），暴雨同公式压到约 0.49（Δ≈0.11）。
	# 截图定标：#96 天空区（y80–180）晴 162.5 / 暴雨 128.4（Δ34.1），
	# #97 同区晴 161.1 / 暴雨 161.3（Δ−0.2，逐像素相同）。阈值 Δ≥0.05
	# 介于好坏之间（好约 0.11 / 坏 0.0），两边各留约 2 倍余量。
	_main.call("set_weather", "sunny")
	_wx.update_frame(9.0, 0.016)
	var _top_sun: Color = (_main.env_node.environment.sky.sky_material as ProceduralSkyMaterial).sky_top_color
	_main.call("set_weather", "storm")
	_wx.update_frame(9.0, 0.016)
	var _top_sto: Color = (_main.env_node.environment.sky.sky_material as ProceduralSkyMaterial).sky_top_color
	var _lum_sun := 0.2126 * _top_sun.r + 0.7152 * _top_sun.g + 0.0722 * _top_sun.b
	var _lum_sto := 0.2126 * _top_sto.r + 0.7152 * _top_sto.g + 0.0722 * _top_sto.b
	_chk("天气冒烟：暴雨 09:00 天空顶色亮度低于晴天 ≥0.05（#96 Δ0.11 / #97 Δ0.0）", _lum_sto < _lum_sun - 0.05, "sunny=" + str(snappedf(_lum_sun, 0.001)) + " storm=" + str(snappedf(_lum_sto, 0.001)))
	_main.call("set_weather", "sunny")
	# ---- 回退演练开关 ?fallback=1（验收缺口 5：S1/S3/S5 演练截图用）----
	# 开关在 GlbLoader.load_glb 入口，不改名/不移走 GLB 文件；main.gd 在
	# campus.build() 之前按 URL 参数置起，正常截图默认关。
	GlbLoader.force_fallback = true
	_chk("回退演练开关：force_fallback 时 load_glb 返回 null", GlbLoader.load_glb("res://assets/models/scenes/storage.glb") == null, "")
	_chk("回退演练开关：was_loaded 记 false（调用方走程序化回退）", not GlbLoader.was_loaded("storage"), str(GlbLoader.was_loaded("storage")))
	GlbLoader.force_fallback = false
	_chk("回退演练开关：main.gd 在 build 前解析 fallback（赶在 GLB 加载前）", main_src.find("force_fallback") >= 0 and main_src.find("_parse_url_params") >= 0, "")
	# ---- 回退分支修补：S1 储能壳落底 / S3 车落底+车轮 / S5 顶层窗不埋屋顶 ----
	var cb = _main.campus
	_chk("S1 储能外壳底 0.40 落在基座顶", cb != null and absf((cb.storage_shell[0] as MeshInstance3D).position.y - 2.20 - 0.40) < 0.001, str((cb.storage_shell[0] as MeshInstance3D).position.y) if cb != null else "null")
	_chk("S1 储能屋顶随壳同降 4.95", cb != null and absf((cb.storage_shell[1] as MeshInstance3D).position.y - 4.95) < 0.001, str((cb.storage_shell[1] as MeshInstance3D).position.y) if cb != null else "null")
	var cg = cb.charge_group
	var bodies := 0
	var wheels := 0
	var wheels_grounded := 0
	for ch in cg.get_children():
		if ch is MeshInstance3D:
			var mi := ch as MeshInstance3D
			if mi.mesh is BoxMesh and (mi.mesh as BoxMesh).size.is_equal_approx(Vector3(3.9, 1.0, 1.8)):
				bodies += 1
				if absf(mi.position.y - 0.5 - 0.10) >= 0.001:
					_chk("S3 车身底 0.10 落在地面垫顶", false, str(mi.position.y))
			if mi.mesh is CylinderMesh and absf((mi.mesh as CylinderMesh).top_radius - 0.35) < 0.001:
				wheels += 1
				if absf(mi.position.y - 0.35 - 0.10) < 0.001:
					wheels_grounded += 1
	_chk("S3 3 辆车身全部落底（底 0.10）", bodies == 3, str(bodies))
	_chk("S3 车轮 12 个且轮底 0.10 落地", wheels == 12 and wheels_grounded == 12, str(wheels) + "/" + str(wheels_grounded))
	var win_bad := 0
	var win_n := 0
	for b in cb.campus["buildings"]:
		var bh: float = b["height"]
		var hg: Node3D = cb.hosts[String(b["id"])]
		for ch2 in hg.get_children():
			if ch2 is MeshInstance3D:
				var mi2 := ch2 as MeshInstance3D
				if mi2.mesh is BoxMesh and (mi2.mesh as BoxMesh).size.is_equal_approx(Vector3(1.9, 1.4, 0.12)):
					win_n += 1
					if mi2.position.y + 0.7 > bh + 0.001:
						win_bad += 1
	_chk("S5 全部窗顶 ≤ 墙顶（无埋入屋顶板）", win_bad == 0, "checked=" + str(win_n) + " bad=" + str(win_bad))
	# ---- 回退分支修补：S2 PCS 柜落基座顶 / S4 车顶 SOC 条贴车舱顶 ----
	var pcs_box: MeshInstance3D = null
	var st_base: MeshInstance3D = null
	for ch3 in cb.storage_group.get_children():
		if ch3 is MeshInstance3D:
			var mi3 := ch3 as MeshInstance3D
			if mi3.mesh is BoxMesh and (mi3.mesh as BoxMesh).size.is_equal_approx(Vector3(1.6, 3.2, 1.4)):
				pcs_box = mi3
			if mi3.mesh is BoxMesh and (mi3.mesh as BoxMesh).size.is_equal_approx(Vector3(10, 0.4, 6)):
				st_base = mi3
	_chk("S2 PCS 柜中心 y=2.0", pcs_box != null and absf(pcs_box.position.y - 2.0) < 0.001, str(pcs_box.position.y) if pcs_box != null else "null")
	_chk("S2 PCS 柜底 0.40 落在基座顶（不埋入）", pcs_box != null and st_base != null and absf((pcs_box.position.y - 1.6) - (st_base.position.y + 0.2)) < 0.001, str(pcs_box.position.y - 1.6) + " vs " + str(st_base.position.y + 0.2) if pcs_box != null and st_base != null else "null")
	var cabin_top_y := 0.0
	for ch4 in cg.get_children():
		if ch4 is MeshInstance3D:
			var mi4 := ch4 as MeshInstance3D
			if mi4.mesh is BoxMesh and (mi4.mesh as BoxMesh).size.is_equal_approx(Vector3(2.0, 0.7, 1.6)):
				cabin_top_y = mi4.position.y + 0.35
				break
	# S4 车顶 SOC 条贴车舱顶（分支感知；run 45297927902 回归：旧检查只量位置不量
	# 可见，GLB 分支整组隐藏时也全过）：回退条中心 y=1.84、条底 1.75 = 程序化车舱顶；
	# GLB 分支条底 = 各车实际 GLB 车顶（车顶节点 y + 网格半高，运行时由 mesh AABB 算，
	# 与 campus_builder._build_charge_glb_soc_bars 同口径，不写死——R2-T19 换装后
	# 三辆 Quaternius 真车车顶高不同：蓝 1.23 / 红 1.28 / 白 1.60，旧 1.375 只对
	# 齐手捏小车（车顶节点 y 1.125 + 网格半高 0.25），写死它三车全错，run #112–#116
	# 均以此 FAIL 2 项（PASS=261 FAIL=2）阻塞全线 Export/截图。
	var exp_fill_y := 1.84
	var exp_top_y := cabin_top_y
	var fills_ok: bool = cb.car_fills.size() == 3
	var fills_y_ok := true
	var fills_vis := true
	var fills_top_info := ""
	for c in cb.car_fills:
		var fl := c["fill"] as MeshInstance3D
		if cb.charge_glb_active:
			var grp := fl.get_parent() as Node3D
			var roof: MeshInstance3D = null
			if grp != null:
				for ch in grp.get_children():
					if ch is MeshInstance3D and String(ch.name).ends_with("_roof"):
						roof = ch as MeshInstance3D
						break
			if roof == null or roof.mesh == null:
				fills_y_ok = false
			else:
				var rt: float = roof.position.y + roof.mesh.get_aabb().size.y / 2.0
				fills_top_info += String(grp.name) + "=" + str(snappedf(rt, 0.001)) + " "
				if absf(fl.position.y - (rt + 0.09)) >= 0.001 or absf((fl.position.y - 0.09) - rt) >= 0.001:
					fills_y_ok = false
		else:
			if absf(fl.position.y - exp_fill_y) >= 0.001 or absf((fl.position.y - 0.09) - exp_top_y) >= 0.001:
				fills_y_ok = false
		if not fl.is_visible_in_tree():
			fills_vis = false
	_chk("S4 车顶 SOC 条中心 y（回退 1.84 / GLB 各车顶+0.09，3 辆）", fills_ok and fills_y_ok, str(cb.car_fills.size()))
	_chk("S4 车顶 SOC 条底贴合车舱顶/GLB 车顶（不悬空）", fills_ok and fills_y_ok, fills_top_info if cb.charge_glb_active else "top=" + str(exp_top_y))
	_chk("S4 车顶 SOC 条 3 条在树中可见（GLB 分支整组隐藏即 FAIL）", fills_ok and fills_vis, str(cb.car_fills.size()))
	_chk("充电区程序化组可见性与分支一致（GLB 藏 / 回退留）", cb.charge_glb_active == (not cb.charge_group.visible), str(cb.charge_group.visible))
	# ---- 充电区标准机位下车顶 SOC 条可见长度（2026-11-24 修补，run #95 遗留）----
	# 根因是机位不是条子：标准机位 el 0.34 时相机高 11.6m，视线穿车棚顶（y≈3.2）
	# 与南边梁，条子只露南端 35–50%（#95 04/11/12 像素实测）；条底 1.375 贴车顶、
	# 条中心 y 1.465 均无误。修法：charge cam el 0.34→0.20（data/scenes.json，
	# 相机高 7.6m），视线从车棚南沿下穿过。量法：按 CameraRig 同口径由 charge cam
	# 算相机位置，沿每条 SOC 条采 20 点，线段与车棚顶/四边梁全局 AABB 求交
	# （AABB.intersects_segment），可见占比 = 未挡点 / 20；回退分支无车棚，占比恒 1.0。
	var _chg_scenes: Dictionary = _main.scenes_data["scenes"]
	var _chg_entry: Dictionary = _chg_scenes["charge"]
	var _chg_cam: Dictionary = _chg_entry["cam"]
	var _chg_t: Array = _chg_cam["target"]
	var _chg_cam_pos := Vector3(
		float(_chg_t[0]) + float(_chg_cam["dist"]) * cos(float(_chg_cam["el"])) * sin(float(_chg_cam["az"])),
		float(_chg_t[1]) + float(_chg_cam["dist"]) * sin(float(_chg_cam["el"])),
		float(_chg_t[2]) + float(_chg_cam["dist"]) * cos(float(_chg_cam["el"])) * cos(float(_chg_cam["az"])))
	var _canopy_boxes: Array[AABB] = []
	var _chg_glb: Node = cb.find_child("ChargeGLB", true, false)
	if _chg_glb != null:
		for _nm in ["CanopyRoof", "CanopyEdgeBeam_S", "CanopyEdgeBeam_N", "CanopyEdgeBeam_E", "CanopyEdgeBeam_W"]:
			var _cmi := _chg_glb.find_child(_nm, true, false) as MeshInstance3D
			if _cmi != null and _cmi.mesh != null:
				_canopy_boxes.append(_cmi.global_transform * _cmi.mesh.get_aabb())
	var _bar_vis: Array[float] = []
	for _cf in cb.car_fills:
		var _fl := _cf["fill"] as MeshInstance3D
		var _axis: Vector3 = (_fl.global_transform.basis * Vector3(1, 0, 0)).normalized()
		var _blen: float = 3.4 * _fl.scale.x
		var _ctr: Vector3 = _fl.global_position
		var _vis_n := 0
		for _si in range(20):
			var _sp: Vector3 = _ctr + _axis * (_blen * (float(_si) + 0.5) / 20.0 - _blen / 2.0)
			var _blocked := false
			for _bx in _canopy_boxes:
				if _bx.intersects_segment(_chg_cam_pos, _sp):
					_blocked = true
					break
			if not _blocked:
				_vis_n += 1
		_bar_vis.append(float(_vis_n) / 20.0)
	var _bar_min := 1.0
	var _bar_sum := 0.0
	for _v in _bar_vis:
		_bar_min = minf(_bar_min, _v)
		_bar_sum += _v
	var _bar_mean: float = _bar_sum / maxf(1.0, float(_bar_vis.size()))
	_chk("充电区标准机位：车顶 SOC 条 3 条每条可见占比 ≥0.60（修前 0.35–0.50）", fills_ok and _bar_vis.size() == 3 and _bar_min >= 0.60, str(_bar_vis))
	_chk("充电区标准机位：车顶 SOC 条可见占比均值 ≥0.80", fills_ok and _bar_vis.size() == 3 and _bar_mean >= 0.80, str(_bar_vis))
	# ---- 储能外壳开关 + SOC 条（GLB/回退两路，分支感知：GLB 未载入时验回退路） ----
	# 实时 SOC 与填充比：_process 每帧调 _update_visuals，条子中心/缩放都由它定，
	# 检查必须按同一 soc 算期望值，不能写死位置。
	var _vsoc: float = float((_main.sim.state_at(_main.hour) as Dictionary)["soc"])
	var _vf: float = clampf(_vsoc, 0.02, 1.0)
	if cb.storage_glb_active:
		_chk("GLB 模式：储能壳/顶材质已收集 2 个", cb.storage_glb_shell_mats.size() == 2, str(cb.storage_glb_shell_mats.size()))
		_chk("GLB 模式：壳原始 alpha 0.35（半透明）", cb.storage_glb_shell_mats.size() == 2 and absf(cb.storage_glb_shell_base_alpha[0] - 0.35) < 0.001, str(cb.storage_glb_shell_base_alpha) if cb.storage_glb_shell_mats.size() == 2 else "未收集")
		_chk("GLB 模式：顶原始 alpha 1.0（不透明）", cb.storage_glb_shell_mats.size() == 2 and absf(cb.storage_glb_shell_base_alpha[1] - 1.0) < 0.001, str(cb.storage_glb_shell_base_alpha) if cb.storage_glb_shell_mats.size() == 2 else "未收集")
		if cb.storage_glb_shell_mats.size() == 2:
			cb.call("set_shell_translucent", true)
			_chk("GLB 模式：开关开壳 alpha 0.22", absf((cb.storage_glb_shell_mats[0] as StandardMaterial3D).albedo_color.a - 0.22) < 0.001, str((cb.storage_glb_shell_mats[0] as StandardMaterial3D).albedo_color.a))
			_chk("GLB 模式：开关开顶 alpha 0.22", absf((cb.storage_glb_shell_mats[1] as StandardMaterial3D).albedo_color.a - 0.22) < 0.001, str((cb.storage_glb_shell_mats[1] as StandardMaterial3D).albedo_color.a))
			cb.call("set_shell_translucent", false)
			_chk("GLB 模式：开关关壳 alpha 1.0（不透明，与面板“关”一致）", absf((cb.storage_glb_shell_mats[0] as StandardMaterial3D).albedo_color.a - 1.0) < 0.001, str((cb.storage_glb_shell_mats[0] as StandardMaterial3D).albedo_color.a))
			_chk("GLB 模式：开关关顶 alpha 1.0（不透明）", absf((cb.storage_glb_shell_mats[1] as StandardMaterial3D).albedo_color.a - 1.0) < 0.001, str((cb.storage_glb_shell_mats[1] as StandardMaterial3D).albedo_color.a))
			_chk("GLB 模式：开关关壳透明模式已关（不是恢复原生 0.35 半透明）", (cb.storage_glb_shell_mats[0] as StandardMaterial3D).transparency == BaseMaterial3D.TRANSPARENCY_DISABLED, str((cb.storage_glb_shell_mats[0] as StandardMaterial3D).transparency))
			_chk("GLB 模式：开关关顶透明模式已关", (cb.storage_glb_shell_mats[1] as StandardMaterial3D).transparency == BaseMaterial3D.TRANSPARENCY_DISABLED, str((cb.storage_glb_shell_mats[1] as StandardMaterial3D).transparency))
		_chk("GLB 模式：_shell_mat 指 GLB 壳材质 [0]（SOC 变色可见，非已隐藏的程序化壳）", _main._shell_mat != null and cb.storage_glb_shell_mats.size() >= 1 and _main._shell_mat == cb.storage_glb_shell_mats[0], str(_main._shell_mat))
		var bars_ok: bool = cb.storage_rack_bars.size() == 3
		var bars_vis := true
		var bars_fill_ok := true # 左锚定填充：中心 = 柜中心 − 宽×(1−f)/2，scale.x = f（f = SOC）
		var bars_size_ok := true
		var bars_col_ok := true # 颜色与壳体同口径（_soc_color），同一 SOC 绝不两色
		var bx := [-2.4, -0.8, 0.8]
		for k in range(cb.storage_rack_bars.size()):
			var bb := cb.storage_rack_bars[k] as MeshInstance3D
			if not bb.is_visible_in_tree():
				bars_vis = false
			var exp_cx: float = bx[k] - 1.1 * (1.0 - _vf) / 2.0
			if absf(bb.position.x - exp_cx) >= 0.001 or absf(bb.position.y - 2.2) >= 0.001 or absf(bb.position.z - 0.65) >= 0.001 or absf(bb.scale.x - _vf) >= 0.001:
				bars_fill_ok = false
			if not (bb.mesh is BoxMesh and (bb.mesh as BoxMesh).size.is_equal_approx(Vector3(1.1, 0.35, 0.15))):
				bars_size_ok = false
			var bmat := bb.material_override as StandardMaterial3D
			if bmat == null or _col(bmat.albedo_color) != _col(_main.call("_soc_color", _vsoc)):
				bars_col_ok = false
		_chk("GLB 模式：SOC 条 3 条", bars_ok, str(cb.storage_rack_bars.size()))
		_chk("GLB 模式：SOC 条在树上可见（未随程序化组隐藏）", bars_ok and bars_vis, "")
		_chk("GLB 模式：SOC 条左锚定填充（中心 = 柜中心 − 1.1×(1−f)/2，scale.x = f）", bars_ok and bars_fill_ok, str([(cb.storage_rack_bars[0] as MeshInstance3D).position, (cb.storage_rack_bars[1] as MeshInstance3D).position, (cb.storage_rack_bars[2] as MeshInstance3D).position]) if bars_ok else "")
		_chk("GLB 模式：SOC 条 1.1×0.35×0.15（柜宽 1.3 内，不埋柜）", bars_ok and bars_size_ok, "")
		_chk("GLB 模式：SOC 条颜色与壳体同口径", bars_ok and bars_col_ok, "soc=" + str(_vsoc) + " expect=" + _col(_main.call("_soc_color", _vsoc)))
		_chk("GLB 模式：SOC 条组在 storage_group 外", cb.storage_soc_group != null and cb.storage_soc_group != cb.storage_group, str(cb.storage_soc_group))
		var tr_ok: bool = cb.storage_rack_tracks.size() == 3
		var tr_pos_ok := true
		var tr_size_ok := true
		for k in range(cb.storage_rack_tracks.size()):
			var tt := cb.storage_rack_tracks[k] as MeshInstance3D
			if absf(tt.position.x - bx[k]) >= 0.001 or absf(tt.position.y - 2.2) >= 0.001 or absf(tt.position.z - 0.60) >= 0.001:
				tr_pos_ok = false
			if not (tt.mesh is BoxMesh and (tt.mesh as BoxMesh).size.is_equal_approx(Vector3(1.24, 0.47, 0.10))):
				tr_size_ok = false
		_chk("GLB 模式：SOC 条底槽 3 条（只在 3 台电池柜上，PCS 柜无）", tr_ok, str(cb.storage_rack_tracks.size()))
		_chk("GLB 模式：SOC 条底槽 X −2.4/−0.8/0.8、Y 2.2、Z 0.60（柜门前）", tr_ok and tr_pos_ok, "")
		_chk("GLB 模式：SOC 条底槽 1.24×0.47×0.10（比填充条宽一圈，空槽可见）", tr_ok and tr_size_ok, "")
	else:
		# 回退路：程序化壳仍受开关控制，条子在程序化机架位置
		cb.call("set_shell_translucent", true)
		var proc_a := (cb.storage_shell[0].material_override as StandardMaterial3D).albedo_color.a
		_chk("回退模式：开关开程序化壳 alpha 0.22", absf(proc_a - 0.22) < 0.001, str(proc_a))
		cb.call("set_shell_translucent", false)
		var proc_a2 := (cb.storage_shell[0].material_override as StandardMaterial3D).albedo_color.a
		_chk("回退模式：开关关程序化壳 alpha 恢复 1.0", absf(proc_a2 - 1.0) < 0.001, str(proc_a2))
		_chk("回退模式：_shell_mat 指程序化壳材质（GLB 未接管，SOC 变色仍走程序化壳）", _main._shell_mat == (cb.storage_shell[0].material_override as StandardMaterial3D), str(_main._shell_mat))
		var pbx := [-2.6, 0.0, 2.6]
		var pb_ok: bool = cb.storage_rack_bars.size() == 3
		for k in range(cb.storage_rack_bars.size()):
			var bb2 := cb.storage_rack_bars[k] as MeshInstance3D
			var exp2: float = pbx[k] - 2.0 * (1.0 - _vf) / 2.0
			if absf(bb2.position.x - exp2) >= 0.001 or absf(bb2.position.z - (-0.2)) >= 0.001 or absf(bb2.scale.x - _vf) >= 0.001:
				pb_ok = false
		_chk("回退模式：SOC 条左锚定填充（中心 = 柜中心 − 2.0×(1−f)/2，scale.x = f）", pb_ok, "")
		var pt_ok: bool = cb.storage_rack_tracks.size() == 3
		var pt_pos_ok := true
		for k in range(cb.storage_rack_tracks.size()):
			var tt2 := cb.storage_rack_tracks[k] as MeshInstance3D
			if absf(tt2.position.x - pbx[k]) >= 0.001 or absf(tt2.position.z - (-0.22)) >= 0.001:
				pt_pos_ok = false
		_chk("回退模式：SOC 条底槽随条子移回程序化机架位置 X −2.6/0/2.6、Z −0.22", pt_ok and pt_pos_ok, "")
	# ---- SOC 变色 lerp 保留 alpha（回归）：先开壳到 0.22，再连调 10 次 _update_visuals，
	# alpha 必须仍是 0.22（修前会被推向 1.0）；GLB 与回退两路共用 _shell_mat，同一处验证。
	cb.call("set_shell_translucent", true)
	var a0: float = _main._shell_mat.albedo_color.a
	for k in range(10):
		_main.call("_update_visuals", _main.sim.state_at(_main.hour), 0.016)
	_chk("SOC 变色：10 次 lerp 后壳 alpha 不变（仍 0.22）", _main._shell_mat != null and absf(_main._shell_mat.albedo_color.a - a0) < 0.001 and absf(a0 - 0.22) < 0.001, str(a0) + " -> " + str(_main._shell_mat.albedo_color.a))
	cb.call("set_shell_translucent", false)
	# ---- 面板外壳开关文案与实际壳态同步（回归）：进储能场景自动开壳时，
	# 面板是进场前按 shell_open=false 建的，修前文案一直滞后为“关”，
	# 与实际已开的半透明壳矛盾（run 45219977015 的 02-storage.png）。
	_main.call("_show_panel_for", "storage")
	var _sp = _main.get_node("UI/ScenePanel")
	_sp.call("set_shell_open", true)
	var _shell_txt := ""
	for _c in (_sp.get_node("SPMain/SPScroll/VBox/SPExtra") as HBoxContainer).get_children():
		if _c is Button:
			_shell_txt = (_c as Button).text
	_chk("储能面板：自动开壳后开关文案为“开”", _shell_txt == "外壳半透明：开", _shell_txt)
	_sp.call("set_shell_open", false)
	_shell_txt = ""
	for _c in (_sp.get_node("SPMain/SPScroll/VBox/SPExtra") as HBoxContainer).get_children():
		if _c is Button:
			_shell_txt = (_c as Button).text
	_chk("储能面板：set_shell_open(false) 后文案为“关”", _shell_txt == "外壳半透明：关", _shell_txt)
	# ---- 面板 SOC 条颜色（run 45226479162 回归）：截图里 y339–348 的红条是
	# 面板 ProgressBar，不是 3D 机架条也不是保留线条；旧版它的颜色在
	# _refresh_panel 里用保留线阈值（≤0.58 红）内联写死，_soc_color() 根本
	# 没作用到它身上，56% 时面板条红、壳与 3D 条绿，同一 SOC 两色。
	# 修后面板条与壳/3D 条共用 _soc_color；保留线仍是条下独立红字 Label，
	# 面板里只有这一根 ProgressBar，不得与保留线共用一根条。
	_chk("SOC 56% 时 _soc_color 为绿 #1d9e63（不再判红）", _col(_main.call("_soc_color", 0.56)) == "#1d9e63", _col(_main.call("_soc_color", 0.56)))
	_main.active_scene = "storage"
	_main.call("_refresh_panel")
	var _live = _main.get_node("UI/ScenePanel/SPMain/SPScroll/VBox/SPLive")
	var _pbar: ProgressBar = null
	var _pbar_n := 0
	var _resv_lab: Label = null
	for _lc in _live.get_children():
		if _lc is ProgressBar:
			_pbar = _lc as ProgressBar
			_pbar_n += 1
		if _lc is Label and (_lc as Label).text.begins_with("应急保留线"):
			_resv_lab = _lc as Label
	var _fill_col := ""
	if _pbar != null:
		var _fsb := _pbar.get_theme_stylebox("fill") as StyleBoxFlat
		if _fsb != null:
			_fill_col = _col(_fsb.bg_color)
	_chk("储能面板：SOC 条只有 1 根 ProgressBar（保留线不另画条）", _pbar_n == 1, str(_pbar_n))
	_chk("储能面板：SOC 条填充色 = _soc_color(soc)（与壳/3D 条同口径）", _pbar != null and _fill_col == _col(_main.call("_soc_color", _vsoc)), "soc=" + str(_vsoc) + " fill=" + _fill_col + " expect=" + _col(_main.call("_soc_color", _vsoc)))
	_chk("储能面板：SOC 条填充值 = SOC%（value 与 pct 一致）", _pbar != null and absf(_pbar.value - _vsoc * 100.0) < 0.01, str(_pbar.value) if _pbar != null else "无条")
	_chk("储能面板：保留线是条下独立红字 Label（#dc2626）", _resv_lab != null and _col(_label_color(_resv_lab)) == "#dc2626", _resv_lab.text if _resv_lab != null else "未找到保留线行")
	# ---- 池塘遮挡（run 45219977015）：总览时场景栏须走实色 fallback（白 0.93），
	# 玻璃须关，否则亮蓝池塘水面透进导航栏压住“教室舒适度”等文字。
	var _bar_glass = _main.get_node("UI/SceneBar/BarGlass")
	var _bar_fb = _main.get_node("UI/SceneBar/BarGlassFallback")
	_chk("总览：场景栏玻璃关、实色 fallback 开（池塘不透进导航文字）", not _bar_glass.visible and _bar_fb.visible, str(_bar_glass.visible) + "/" + str(_bar_fb.visible))
	# ---- 场景面板不撑出屏（回归检查）：进配电房（修前最宽 511px），
	# 等几帧让容器排完版再量宽。
	# 储能标签放到下一 phase 再量：_enter_instant 只改轨道状态，相机位置由
	# rig._process 逐帧算出，等几帧再量渲染位置才准（与进配电房量面板宽同理）。
	# 另把视口改成 1280×720：无头默认视口是 720×1280（竖屏），储能锚点在那个
	# 尺寸下投影 y≈85、根本不触发顶栏钳制，量不到本次修的钳制路径；
	# 720p 下锚点投影 y≈48，钳制 80 + 22 档才是截图里的真机位。
	root.size = Vector2(1280, 720)
	_main.call("_enter_instant", "storage")
	_phase = 2
	return false
	return true
