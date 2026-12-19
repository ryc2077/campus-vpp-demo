extends Node3D
## 主控制器：读 data/*.json → 建校园 → 跑 96 点仿真 → 场景进出（两段飞入 1 秒）→
## 面板/图表/天气/标签联动。权威数字只来自 JSON，不写死在代码里。

const ClassroomInteriorScene := preload("res://scenes/classroom_interior.tscn")
const DistInteriorScene := preload("res://scenes/dist_interior.tscn")
const StorageInteriorScene := preload("res://scenes/storage_interior.tscn")
const PvDetailScene := preload("res://scenes/pv_detail.tscn")
const ChargeDetailScene := preload("res://scenes/charge_detail.tscn")
const GlbLoader = preload("res://scripts/glb_loader.gd")
const UndergroundCables = preload("res://scripts/underground_cables.gd")
const CableMap = preload("res://scripts/cable_map.gd")
const QualitySettings = preload("res://scripts/quality_settings.gd")

var campus_data: Dictionary = {}
var strat_data: Dictionary = {}
var bill_data: Dictionary = {}
var weather_data: Dictionary = {}
var classroom_data: Dictionary = {}
var scenes_data: Dictionary = {}

var sim := SimEngine.new()
var cls_model: ClassroomModel
var cls_results: Dictionary = {}
var cls_strategy := "opt"

var current_wx: Dictionary = {}
var hour := 9.0
var playing := false
var sim_speed := 1.0 # 模拟调速倍率（0.5/1/2/4/8，默认 1× 与原推进速率一致）
var active_scene := ""
var shell_open := false
var _pending_entry := ""
var _pending_exit := false
var _panel_ms := 0
var _t := 0.0
var _shot_mode := false
var _url_params := {} # ?scene=&wx=&hour=&fallback=&close=…：_ready 开头解析一次，build 前置开关用
var _close_cam := false # ?close=1：储能场景改用柜面近拍机位（截图验收用）
var _skip_bg_comp := false # R3 差分对照：?bgcomp=0 跳过配电房 GLB 墙/顶冷色补偿（_ready 开头解析）
var _transformer_closeup := false # ?close=1 变压器近景（总览改近景机位）：V2G 弧线藏起
var _freeze_u := -1.0 # ?freeze=0..1：冻结在飞行进度 u 处（慢速/逐帧检查缓动与弧线）
var _glass_mode := "auto" # ?glass=0 关闭 / low 低质量 / high 高质量 / auto（窄屏自动降质）
var _quality_tier := "balanced" # 当前画质档（2026-12-07 性能线）：high/balanced/smooth/igpu，默认均衡
var _perf_path := "" # 性能日志路径（2026-12-07 性能线）：exe 目录写不下时回落 user://
var _perf_accum := 0.0
var _perf_frames := 0
var _perf_started_ms := 0
var _reduced := false # 减弱动效：停闪电/云漂移/树摆（P3-4），由 _set_reduced_motion 设置
var _last_vp_w := 0.0
var ui_font: Font # 中文字体：启动时加载，全 UI 的文字控件都显式挂上它

@onready var rig: CameraRig = $CameraRig
@onready var campus: CampusBuilder = $Campus
@onready var weather: WeatherSystem = $Weather
@onready var labels: Labels3D = $Labels
@onready var ui: UIController = $UI
@onready var panel: ScenePanel = $UI/ScenePanel
@onready var veil: ColorRect = $UI/TransitionVeil
@onready var sun: DirectionalLight3D = $Sun
@onready var env_node: WorldEnvironment = $WorldEnvironment
var _veil_active := false # 过场遮罩墙钟驱动（2026-12-10 P1：Tween 按帧推进，1fps 下 1 秒遮罩拖 20–60 秒）
var _veil_start_ms := 0
var _veil_dur_ms := 1000

var cls_interior: ClassroomInterior
var dist_interior: DistInterior
var sto_interior: StorageInterior
var pv_detail: PvDetail
var chg_detail: ChargeDetail
var _storage_label: Dictionary = {}
var _shell_mat: StandardMaterial3D
## 地下电缆（2026-12-06 恢复线）：总览态的地下模式开关、电缆组与走向小图。
var underground: Node = null
var cable_map: Control = null
var underground_on := false
var _line_card_open := false
var _line_card_idx := -1
var _map_ms := 0
const FADE_DUR_MS := 1000 # 地表淡化时长（墙钟 1 秒，与飞行同长）
var _fade_active := false # 墙钟淡化进行中（2026-12-10 P1）
var _fade_from := 0.0
var _fade_to := 0.0
var _fade_start_ms := 0
var _sun_shadow_saved := true
var _press_pos := Vector2.ZERO
var _pressing := false
const UNDER_CAM := {"az": 0.3, "el": 0.95, "dist": 320.0, "target": [0.0, -4.0, -30.0]}

func _ready() -> void:
	# 字体兜底：project.godot 的 gui/theme/default_font 在本工程实测未生效
	# （ThemeDB.fallback_font 仍是内置字体，中文变 □；fonttest2 已验证），
	# 启动时显式赋值（在首帧绘制前完成，全部 Control 与 Label3D 都跟新 fallback 走）。
	var _ui_font := load("res://assets/fonts/NotoSansSC-Regular.ttf") as Font
	if _ui_font != null:
		# 脚本支持兜底：字体导入时 script_support 为空（.import 里 language_support/script_support
		# 均为 {}），TextServer 会因此跳过该字体去排 Han 文本，拉丁字符走内置字体能显示，
		# 中文无处可去就画成带十六进制码点的方框。显式声明它覆盖的脚本。
		_ui_font.set_script_support_override("Hani", true) # 汉字
		_ui_font.set_script_support_override("Latn", true) # 拉丁
		_ui_font.set_script_support_override("Zyyy", true) # 通用（数字/标点/℃/·/×/㎡）
		_ui_font.set_script_support_override("Zinh", true) # 继承（组合记号）
		ui_font = _ui_font
		ThemeDB.fallback_font = _ui_font
		# 关键：只改 ThemeDB.fallback_font / Theme.default_font 不够——引擎默认主题里
		# 每个控件类都有一条指向内置字体的 "font" 主题项，查找时先命中它，根本走不到
		# fallback；且 CanvasLayer 会截断窗口主题变更通知，$UI 下的控件在入树时已缓存
		# 了内置字体。必须逐类把 "font" 主题项指到中文字体上（实测 TitleLabel 仍解析到内置字体），
		# 再对全 UI 逐控件加 add_theme_font_override（最高优先级，见 _apply_ui_font）。
		var _ui_theme := Theme.new()
		_ui_theme.set_font("font", "Label", _ui_font)
		_ui_theme.set_font("font", "Button", _ui_font)
		_ui_theme.set_font("font", "OptionButton", _ui_font)
		_ui_theme.set_font("font", "PopupMenu", _ui_font)
		_ui_theme.set_font("font", "MenuButton", _ui_font)
		_ui_theme.default_font = _ui_font
		get_window().theme = _ui_theme
		# Label3D 不走 Control 主题，直接给字体（labels.gd 的 add_label 里用）。
		labels.font = _ui_font
		# 动态生成的行/按钮（scene_panel.build/set_live、ui_controller._mk_label）创建时
		# 也挂字体（各自的 font 变量，见对应文件）。
		panel.font = _ui_font
		ui.font = _ui_font
	# （中文 tofu 已修好：字体见上方三重兜底 + 静态子集；诊断打印已删。）
	campus_data = DataLoader.load_json("res://data/campus.json")
	strat_data = DataLoader.load_json("res://data/strategies.json")
	bill_data = DataLoader.load_json("res://data/bill.json")
	weather_data = DataLoader.load_json("res://data/weather.json")
	classroom_data = DataLoader.load_json("res://data/classroom.json")
	scenes_data = DataLoader.load_json("res://data/scenes.json")
	# 当前天气：可变字典，仿真与教室模型共用同一份引用
	current_wx = (weather_data["presets"]["sunny"] as Dictionary).duplicate()
	# URL 参数必须在 campus.build() 之前解析：?fallback=1 要赶在 GLB 加载前
	# 置起 GlbLoader.force_fallback，否则回退演练来不及生效；?close=1 只记
	# 标志，机位在 _enter_instant 里用。天气/时刻等仍由 _apply_url_params
	# 在后面按同一份 _url_params 应用，不重复解析。
	_url_params = _parse_url_params()
	if str(_url_params.get("fallback", "")) in ["1", "true", "on"]:
		GlbLoader.force_fallback = true
	_close_cam = _url_params.has("close")
	# R3 差分对照：?bgcomp=0 须在 _setup_interiors() 之前解析——dist_interior
	# 的 _build（含补偿）在 _setup_interiors() 的 add_child 时即跑完，
	# _apply_url_params() 在其后才执行，那时再置开关已来不及。
	_skip_bg_comp = str(_url_params.get("bgcomp", "")) == "0"
	_rebuild_sim()
	cls_model = ClassroomModel.new(classroom_data, current_wx, sim.price_at, sim.sun_shape)
	_rebuild_classroom()
	# 画质（2026-12-06 瘦身线）：须在 campus.build() 之前应用——各向异性是
	# ProjectSettings，GLB 贴图创建时才读，build 之后改就晚了。?quality= 可强制。
	_quality_tier = QualitySettings.resolve_tier(_url_params)
	QualitySettings.apply_tier(get_viewport(), sun, _quality_tier)
	print("[Main] 画质档：", _quality_tier, "（显卡：", RenderingServer.get_video_adapter_name(), "）")
	campus.build(campus_data)
	_setup_underground()
	weather.setup(weather_data, sun, env_node)
	# 核显档的草密度/雾效（2026-12-07 性能线）：须在 weather.setup 之后调，
	# 否则 setup 会把雾开关重新打开；草 MultiMesh 在 campus.build 里才建好。
	QualitySettings.apply_scene_tier(_quality_tier, campus.grass_multimesh, env_node.environment)
	_setup_perf_log()
	_setup_labels()
	_setup_interiors()
	_setup_ui()
	ui.set_quality_tier(_quality_tier) # 画质按钮同步到启动时应用的档位
	# _shell_mat：GLB 已接管时指 GLB 壳材质（storage_glb_shell_mats[0]=Storage_Shell），
	# SOC 变色（_update_visuals）才在可见的 GLB 壳上生效；GLB 加载失败走回退时
	# storage_glb_shell_mats 为空，仍指程序化壳材质（storage_group 未隐藏）。
	if not campus.storage_glb_shell_mats.is_empty():
		_shell_mat = campus.storage_glb_shell_mats[0]
	else:
		_shell_mat = (campus.storage_shell[0].material_override as StandardMaterial3D) if not campus.storage_shell.is_empty() else null
	_apply_url_params()
	_apply_shadow_switch()
	_apply_cmdline_args()
	labels.debug_shot = _shot_mode # Round 2：shot 模式才打印标签去重叠诊断
	_setup_glass()
	if ui_font != null:
		_apply_ui_font($UI)
	if not _shot_mode:
		rig.fly_to(scenes_data["overview"]["cam"], 1000)
	else:
		_snap_to(scenes_data["overview"]["cam"])
	_arm_overview_limits()
	# 自动巡检（验收录像用）：仅 ACCEPTANCE_TOUR=1 时启用，默认关、
	# 正常打开零影响、不加可见 UI。见 _acceptance_tour。
	if str(OS.get_environment("ACCEPTANCE_TOUR")) in ["1", "true", "on"]:
		call_deferred("_acceptance_tour")

func _apply_ui_font(n: Node) -> void:
	# 递归给 $UI 下所有文字控件加字体 override（最高优先级）；场景切换后
	# 新建的行由 scene_panel/ui_controller 创建时自己挂（font 变量），这里只兜底静态部分。
	if n is Label or n is Button or n is OptionButton:
		(n as Control).add_theme_font_override("font", ui_font)
	for c in n.get_children():
		_apply_ui_font(c)

func _rebuild_sim() -> void:
	var p := {
		"cap": 215.0, "pow": 100.0, "reserve_pct": 0.5561,
		# load_pk 338 kW = 96 点 CSV 总负荷峰值 337.9 kW（16:00，1129 包）；
		# 旧值 1100 使负荷恒大于光伏、全日无光伏富余，电池永远充不上电——
		# 报告规则（只用光伏富余充电）下放电条件永不触发，储能场景会死掉。
		# 光伏曲线用 96 点 CSV 实测列（总量 3399.9 kWh、峰值 495.5 kW），800kWp 仍为装机容量；
		# 对照表权威数仍以 strategies.json 为准。
		"pv_cap": float(bill_data["pv"]["capacity_kwp"]), "load_pk": 338.0,
		"ac_set": 26.5, "ev_rate": 0.30,
		"price_peak": float(bill_data["price"]["peak_yuan_per_kwh"]),
		"price_valley": float(bill_data["price"]["valley_yuan_per_kwh"]),
		"cf_avg": float(bill_data["carbon_factor_kg_per_kwh"]),
	}
	sim.build(p, current_wx)

func _rebuild_classroom() -> void:
	cls_results = {
		"gate": cls_model.simulate("gate"),
		"const": cls_model.simulate("const"),
		"opt": cls_model.simulate("opt"),
	}

func _setup_labels() -> void:
	# R2-T6：pin 已删除（labels.gd 规则 6 旧文），GLB/回退总览同走正常
	# 去重叠，变压器取 +44 档与 SOC 分开，不再原位叠放。
	labels.camera = rig
	labels.panel_control = panel # 场景面板实时 rect 作标签碰撞区（labels.gd 内取，不硬编码像素）
	labels.abc_panel_control = $UI/ABCPanel # ABC 面板实时 rect 作标签碰撞区，同一模式；关闭时不碰撞
	for b in campus_data["buildings"]:
		var pos: Array = b["pos"]
		var anchor := Vector3(pos[0], float(b["height"]) + 2.0, pos[1])
		labels.add_label(String(b["name"]), DataLoader.color_from_hex("#17557f"), int(b["label_prio"]), anchor)
	for e in campus_data["labels_extra"]:
		var pos: Array = e["pos"]
		# F2（配电变压器标签错位）：锚点本身没错，投影距箱体顶面中心仅约 13px；
		# R2-T6 删 pin 后走正常档位取 +44（渲染 868.9,435.1，盒 y420.1–450.1，
		# 与 SOC 盒底净空 26.8px），宿舍楼 A/B 各被顶到 +66，18 条全可见、0 重叠
		#（回退总览 fc4e61b6 已实测，GLB 总览本轮同口径）。
		labels.add_label(String(e["text"]), DataLoader.color_from_hex(e["color"]), int(e["prio"]), Vector3(pos[0], pos[1], pos[2]))
	labels.add_label("操场 · 田径场", Color("#c2503f"), int(campus_data["playground"]["label_prio"]), Vector3(-109, 5, -18))
	labels.add_label("池塘", Color("#2e7f86"), int(campus_data["pond"]["label_prio"]), Vector3(77, 2.5, 58))
	labels.add_label("充电区", Color("#9a3412"), int(campus_data["charge"]["label_prio"]), Vector3(44, 8.4, 76))
	labels.add_label("南门", Color("#17557f"), int(campus_data["gate"]["label_prio"]), Vector3(0, 8.5, 71))
	_storage_label = labels.add_label("储能柜 · SOC 90%", Color("#047857"), 0, Vector3(108, 9.6, 38), "soc")

func _setup_interiors() -> void:
	# 教室抬升 +0.72m（2026-12-10 教室修复线，根因见下）：
	# 总览 GLB（overview-v6h）的好学楼首层楼板顶面在 y=0.71（wing_kit_slabs_001
	# 实测：0.71/3.52/6.51/9.5/12.5 五层板），内景原先 y=0 整个沉在楼板之下，
	# 桌子（0–0.70m）与椅面（0.415–0.485m）全被楼板盖住，只剩椅背（顶 0.888m）
	# 露出板面——这就是 Windows 版教室“只有椅背、没有桌子”的原因。
	# 本地 llvmpipe 复现不出，是因为本地 .godot 缓存缺总览 GLB、总览回退程序化
	# （程序化楼体无楼板），桌子才正常显示。抬 0.72 让内景地面（0.72）落在楼板
	# 顶面（0.71）之上 1cm（避 z-fighting）；黑板（1.72–3.07）、空调柜
	# （0.78–2.50）、温度计（2.62）仍在二层板（3.34–3.52）之下，可见；天花板
	# 灯具（局部 2.86–3.0 → 3.58–3.72）会没入二层板之后，不可见（已知代价，
	# 照明由代码补光灯负责，不受影响）。配电房（125,0,38）上方无楼板，不动。
	cls_interior = ClassroomInteriorScene.instantiate()
	cls_interior.position = Vector3(-14, 0.72, -85.5)
	cls_interior.visible = false
	add_child(cls_interior)
	dist_interior = DistInteriorScene.instantiate()
	dist_interior.skip_bg_comp = _skip_bg_comp # 须在 add_child（即 _build）前置起
	dist_interior.position = Vector3(125, 0, 38)
	dist_interior.visible = false
	add_child(dist_interior)
	sto_interior = StorageInteriorScene.instantiate()
	sto_interior.position = Vector3(108, 0, 38)
	sto_interior.visible = false
	add_child(sto_interior)
	pv_detail = PvDetailScene.instantiate()
	pv_detail.position = Vector3(-14, 14.15, -85.5)
	pv_detail.visible = false
	add_child(pv_detail)
	chg_detail = ChargeDetailScene.instantiate()
	chg_detail.position = Vector3.ZERO
	chg_detail.visible = true # 弧线在总览也可见
	add_child(chg_detail)

func _setup_ui() -> void:
	ui.setup(strat_data, weather_data["order"], weather_data["presets"])
	ui.scene_selected.connect(enter_scene)
	ui.weather_selected.connect(set_weather)
	ui.quality_selected.connect(func(tier: String) -> void:
		_quality_tier = QualitySettings.apply_tier(get_viewport(), sun, tier)
		QualitySettings.apply_scene_tier(_quality_tier, campus.grass_multimesh, env_node.environment)
		QualitySettings.save_tier(_quality_tier)
		print("[Main] 画质切换：", _quality_tier)
	)
	ui.play_toggled.connect(func(p: bool) -> void: playing = p)
	ui.speed_selected.connect(func(v: float) -> void:
		sim_speed = v
		print("[Main] 模拟调速：", v, "×")
	)
	ui.time_changed.connect(func(h: float) -> void:
		hour = h
		_refresh_panel()
	)
	panel.strategy_changed.connect(func(v: String) -> void:
		cls_strategy = v
		panel.set_strategy_sel(v)
		_refresh_panel()
	)
	panel.shell_toggled.connect(func(open: bool) -> void:
		shell_open = open
		campus.set_shell_translucent(open)
	)
	panel.back_pressed.connect(func() -> void:
		if _line_card_open:
			_hide_line_card()
		else:
			exit_scene()
	)

## 地下电缆组与走向小图（2026-12-06 恢复线）：挂在场景根下，不进 Campus
##（地表淡化遍历 Campus 子树，地下组材质不参与淡化）。开关信号在 ui 侧。
func _setup_underground() -> void:
	underground = UndergroundCables.new()
	add_child(underground)
	underground.build()
	cable_map = CableMap.new()
	cable_map.visible = false
	$UI.add_child(cable_map)
	cable_map.setup(underground.map_cables(), underground.map_wells(), Callable(underground, "get_line_info"))
	ui.underground_toggled.connect(func(on: bool) -> void: set_underground(on, false))
## URL 查询参数解析（web 才有；非 web 返回空字典）。_ready 开头调一次，
## _apply_url_params 复用结果，不重复解析。
func _parse_url_params() -> Dictionary:
	var params := {}
	if not OS.has_feature("web"):
		return params
	var search: String = str(JavaScriptBridge.eval("window.location.search"))
	if search == "" or search == "null":
		return params
	for part in search.trim_prefix("?").split("&"):
		var kv := part.split("=")
		if kv.size() == 2:
			params[kv[0]] = kv[1]
	return params

func _apply_url_params() -> void:
	# 调试图：?scene=pv&wx=rain&hour=12&shot=1（shot=1 时直接落位、不飞行动画，供截图验收）
	# ?freeze=0.5：冻结在飞行中段（慢速/逐帧检查）；?slowmo=3：飞行时长 ×3；
	# ?reduced=1：减弱动效（等价于 prefers-reduced-motion）。
	# ?fallback=1：全部 GLB 加载失败、走程序化回退（回退分支演练截图用）；
	# ?close=1：储能场景改用柜面近拍机位（流光点验收用），总览改用变压器近景
	# 机位（T2 围栏验收用）。这两项在 _ready
	# 开头已按 _url_params 生效，这里只应用天气/时刻/场景等常规参数。
	if not OS.has_feature("web"):
		return
	# 系统减弱动效偏好：飞行改直接落位、面板只做透明度变化（review-animations 无障碍项）
	var rm: Variant = JavaScriptBridge.eval("window.matchMedia('(prefers-reduced-motion: reduce)').matches")
	if str(rm) == "true":
		_set_reduced_motion(true)
	var params := _url_params
	if params.has("reduced"):
		_set_reduced_motion(true)
	if params.has("slowmo"):
		rig.slowmo = clampf(float(params["slowmo"]), 1.0, 10.0)
	if params.has("freeze"):
		_freeze_u = clampf(float(params["freeze"]), 0.0, 1.0)
	# 天气参数：wx 与 weather 两个名字都接受，weather 优先（Round 2：
	# shots_all.sh 曾传 weather=rain 而这里只读 wx，导致 06/07 与晴天像素几乎相同）。
	if params.has("weather"):
		set_weather(str(params["weather"]))
	elif params.has("wx"):
		set_weather(str(params["wx"]))
	if params.has("hour"):
		hour = clampf(float(params["hour"]), 0.0, 24.0)
	if params.has("shot"):
		_shot_mode = true
	if params.has("glass"):
		match str(params["glass"]):
			"0", "off":
				_glass_mode = "off"
			"low":
				_glass_mode = "low"
			"high":
				_glass_mode = "high"
			_:
				_glass_mode = "auto"
	# 场景进入放到 _ready 之后一帧，避免与开场飞行冲突
	if params.has("scene"):
		var key := str(params["scene"])
		call_deferred("_deferred_enter", key)
	# ?abc=1：截图验收用，打开 ABC 对照面板（直接置 visible，不走进入动效，
	# 拍终态 rect；_deferred_enter 之后执行，场景面板已建好，layout_panels
	# 会把场景面板顶到 ABC 底边之下）。
	if params.has("abc"):
		call_deferred("_deferred_open_abc")
	# ?island=1：孤岛断电情景（线路 ③④ 中断），默认关。
	if str(params.get("island", "")) in ["1", "true", "on"] and underground != null:
		underground.island = true
	# ?under=1：进地下模式（与 ?scene= 互斥，场景优先）。截图模式直接落位。
	if params.has("under") and not params.has("scene"):
		call_deferred("_deferred_underground")

## 桌面 exe / Mac 命令行参数与环境变量（web 之外也生效）：
## --under（或 UNDERGROUND=1）进地下模式；--island（或 ISLAND=1）孤岛情景。
## Godot 用户参数在 -- 之后：campus-vpp-demo.exe -- --under。

func _apply_cmdline_args() -> void:
	var args := OS.get_cmdline_user_args()
	if "--island" in args or str(OS.get_environment("ISLAND")) in ["1", "true", "on"]:
		if underground != null:
			underground.island = true
	if "--under" in args or str(OS.get_environment("UNDERGROUND")) in ["1", "true", "on"]:
		call_deferred("_deferred_underground")

func _deferred_underground() -> void:
	set_underground(true, _shot_mode)

## 阴影开/关对照开关（2026-12-05 噪点修复线）：03 教室噪点首要怀疑是 PSSM
## 阴影痤疮（未证实），需开/关对照截图定论。开关默认关着（生产不受影响）：
## Web 导出用 ?shadows=0（shots_all.sh 的 03b 对照帧），桌面 exe/Mac 用环境
## 变量 SHADOWS_OFF=1。只关太阳阴影，不动其他光照/天气；verify 的 sun
## shadow-on 断言跑在默认态，不受影响。
func _apply_shadow_switch() -> void:
	var off := str(OS.get_environment("SHADOWS_OFF")) in ["1", "true", "on"]
	if not off and OS.has_feature("web"):
		off = str(_url_params.get("shadows", "")) == "0"
	if off:
		sun.shadow_enabled = false
		print("[Main] 阴影对照开关：太阳阴影已关（SHADOWS_OFF / ?shadows=0）")

## 液态玻璃：窄屏（<760px）自动降质（5-tap + 4px）；?glass=0 关闭改实色 fallback。
func _setup_glass() -> void:
	var vp_w := get_viewport().get_visible_rect().size.x
	var low := vp_w < 760.0 or _glass_mode == "low"
	var on := _glass_mode != "off"
	# 池塘遮挡（run 45219977015 目视）：总览视角下池塘水面（overview.glb 的
	# OV_ASSEMBLY_pond；程序化池塘在 GLB 接管时已隐藏）投影落在底部场景栏上；
	# BarGlass 是半透明液态玻璃（tint_alpha 0.42）。run 45226479162 目视：
	# 总览改实色后可读，但场景页仍是半透明深色——按钮字是深色 #1e293b，
	# 透进来的光伏板/草地/柜体把非当前项压得几乎看不见，只有绿 pill 可读。
	# 旧逻辑只在总览关玻璃（active_scene == ""）、进场景又恢复玻璃，
	# 错把池塘当成唯一干扰源；场景画面本身同样 busy。所以场景栏全页
	# 走实色 fallback（白 0.93，已有降级件），与总览同一口径；改浅色字
	# 不行：玻璃底色随背景变（深蓝板/亮绿草），没有一种字色能处处达标，
	# 且要动 6 个按钮 + 悬停/按下态，改动远大于关玻璃。WxPill 不受影响。
	# 不移池塘/不改相机：池塘在 GLB 内、相机在 data/scenes.json（禁碰）；
	# 只抬高导航栏也盖不住椭圆（720p 下椭圆约 y 615–710、栏 652–708）。
	var bar_on := false
	for path in ["UI/SceneBar/BarGlass", "UI/WxPill/WxGlass"]:
		var g: GlassSurface = get_node_or_null(path)
		if g != null:
			g.set_quality(low)
			g.set_glass_enabled(bar_on if path == "UI/SceneBar/BarGlass" else on)

func _set_reduced_motion(on: bool) -> void:
	_reduced = on
	rig.reduced_motion = on
	panel.reduced_motion = on
	ui.reduced_motion = on
	weather.reduced_motion = on

## 过场遮罩：场景进出飞行时全屏白纱轻闪一下（0→0.15→0），
## 盖住飞行起步的机位跳变、落点收束更干净。减弱动效时不播；
## 截图模式（_enter_instant/_enter_frozen）不播，不污染验收图。
## 遮罩常驻 alpha 0、mouse_filter 忽略，不挡点击。
## 墙钟驱动（2026-12-10 P1）：旧 Tween 按帧 delta 推进，Runner 软件渲染
## 1fps 时 1 秒遮罩拖到 20–60 秒；改 _process 里按 Time.get_ticks_msec()
## 推进，弱显卡上也 1 秒墙钟走完。曲线与旧 Tween 同口径：
## 0→0.15（前 25%，QUAD EASE_OUT）→0（后 75%，QUAD EASE_OUT）。
func _play_veil(dur_ms: int) -> void:
	if _reduced or _shot_mode or veil == null:
		return
	_veil_active = true
	_veil_start_ms = Time.get_ticks_msec()
	_veil_dur_ms = dur_ms
	veil.color.a = 0.0

func _update_veil() -> void:
	if not _veil_active or veil == null:
		return
	var u := clampf(float(Time.get_ticks_msec() - _veil_start_ms) / float(maxi(_veil_dur_ms, 1)), 0.0, 1.0)
	if u < 0.25:
		var x := u / 0.25
		veil.color.a = 0.15 * (1.0 - (1.0 - x) * (1.0 - x))
	else:
		var x := (u - 0.25) / 0.75
		veil.color.a = 0.15 * (1.0 - x) * (1.0 - x)
	if u >= 1.0:
		veil.color.a = 0.0
		_veil_active = false

func _deferred_enter(key: String) -> void:
	if _shot_mode and _freeze_u >= 0.0:
		_enter_frozen(key, _freeze_u)
	elif _shot_mode:
		_enter_instant(key)
	else:
		enter_scene(key)

func _deferred_open_abc() -> void:
	var abc_panel := get_node_or_null("UI/ABCPanel") as Control
	if abc_panel != null:
		abc_panel.visible = true
		ui.layout_panels()

## 自动巡检（2026-12-18 Mac 验收录像）：ACCEPTANCE_TOUR=1 才跑。
## 复用现有 enter_scene/set_weather/ABC 开关，不新写逻辑；每步墙钟
## 停留（Runner 软件渲染慢，帧间隔大也不能跳步），逐步 print 带
## 相对时间戳的标记，供录像抽帧与日志对齐。结束自动退出。
var _tour_t0_ms := 0

func _tour_mark(step: String) -> void:
	print("[TOUR] t=%.1fs step=%s hour=%.2f scene=%s fps=%.2f" % [
		float(Time.get_ticks_msec() - _tour_t0_ms) / 1000.0, step, hour, active_scene,
		Engine.get_frames_per_second()])

func _tour_wait(sec: float) -> void:
	var end_ms := Time.get_ticks_msec() + int(sec * 1000.0)
	while Time.get_ticks_msec() < end_ms:
		await get_tree().process_frame

## 进场景并等飞行落定，记录飞行墙钟时长（过渡动画流畅度证据）。
func _tour_enter(key: String) -> void:
	var t0 := Time.get_ticks_msec()
	enter_scene(key)
	_tour_mark("scene_" + key)
	var deadline := t0 + 60000
	while rig.is_flying() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	print("[TOUR] flight scene=%s wall_ms=%d flying=%s cam=%s" % [
		key, Time.get_ticks_msec() - t0, str(rig.is_flying()), str(rig.position)])

## 360° 穿模巡检（ACCEPTANCE_ORBIT=1）：每场景水平 8 方位（每 45°）
## + 俯仰上下极限 + 距离远近极限，逐角度应用内截图存 ORBIT_DIR。
## 相机状态走与用户拖拽相同的 rig.az/el/dist + 限位钳制。
func _orbit_capture(dir: String, name: String) -> void:
	rig.cancel_flight()
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var path := dir.path_join(name + ".png")
	var err := img.save_png(path)
	print("[ORBIT] shot=%s err=%d az=%.3f el=%.3f dist=%.2f cam=%s target=%s" % [
		name, err, rig.az, rig.el, rig.dist, str(rig.position), str(rig.target)])

func _acceptance_orbit() -> void:
	var dir := str(OS.get_environment("ORBIT_DIR"))
	if dir == "":
		dir = "user://orbit"
	DirAccess.make_dir_recursive_absolute(dir)
	print("[ORBIT] dir=%s" % dir)
	for key in ["overview", "pv", "storage", "classroom", "charge", "dist"]:
		await _tour_enter(key)
		await _tour_wait(6.0)
		var cam: Dictionary
		var el_range := [0.14, 1.25]
		var dist_range := [95.0, 420.0]
		if key == "overview":
			cam = scenes_data["overview"]["cam"]
		else:
			cam = scenes_data["scenes"][key]["cam"]
			var lim: Dictionary = scenes_data["scenes"][key].get("limits", {})
			el_range = lim.get("el", el_range)
			dist_range = lim.get("dist", dist_range)
		var base_az := float(cam["az"])
		var base_el := float(cam["el"])
		var base_dist := float(cam["dist"])
		for i in range(8):
			rig.az = base_az + float(i) * PI / 4.0
			rig.el = base_el
			rig.dist = base_dist
			await _orbit_capture(dir, "%s_az%03d" % [key, i * 45])
		rig.az = base_az
		rig.dist = base_dist
		rig.el = float(el_range[0])
		await _orbit_capture(dir, key + "_el_min")
		rig.el = float(el_range[1])
		await _orbit_capture(dir, key + "_el_max")
		rig.el = base_el
		rig.dist = float(dist_range[0])
		await _orbit_capture(dir, key + "_dist_min")
		rig.dist = float(dist_range[1])
		await _orbit_capture(dir, key + "_dist_max")
		if key == "overview":
			# 总览滚轮可推到的最近距离（camera_rig 滚轮钳制下限 30m）
			rig.dist = 30.0
			await _orbit_capture(dir, "overview_dist_user_min")
		_tour_mark("orbit_done_" + key)
	enter_scene("overview")
	await _tour_wait(5.0)
	_tour_mark("orbit_all_done")

func _acceptance_tour() -> void:
	_tour_t0_ms = Time.get_ticks_msec()
	_tour_mark("start_overview")
	await _tour_wait(10.0)
	_tour_mark("play")
	hour = 8.0
	playing = true
	ui.set_playing(true)
	await _tour_wait(10.0)
	playing = false
	ui.set_playing(false)
	hour = 10.5 # 低帧率下 delta 巨大、时刻会跳到深夜，巡检固定白天时刻看场景
	_tour_mark("play_done_paused")
	# 时间滑杆：拖到 14:00 再拖回 10:30（走与用户相同的 value_changed 信号）
	ui.time_slider.value = 14.0 * 4.0
	_tour_mark("time_slider_1400")
	await _tour_wait(6.0)
	ui.time_slider.value = 10.5 * 4.0
	_tour_mark("time_slider_1030")
	await _tour_wait(4.0)
	for key in ["pv", "storage", "classroom", "charge", "dist"]:
		await _tour_enter(key)
		var zb := panel.chart_zoom_button()
		print("[TOUR] chart_zoom_btn scene=%s exists=%s text=%s disabled=%s" % [
			key, str(zb != null), zb.text if zb != null else "-", str(zb.disabled) if zb != null else "-"])
		await _tour_wait(10.0)
		if key == "pv":
			# 图表放大演示：面板级放大 → 数据级滚轮缩放（程序化调同一
			# zoom_at 函数）→ 双击重置等价 reset_view → 缩小恢复。
			panel.set_chart_large(true)
			_tour_mark("chart_large")
			await _tour_wait(8.0)
			panel.chart.zoom_at(hour, 0.3)
			print("[TOUR] chart_data_zoom view=%s" % str(panel.chart.view_range()))
			_tour_mark("chart_data_zoom")
			await _tour_wait(8.0)
			panel.chart.reset_view()
			panel.set_chart_large(false)
			print("[TOUR] chart_restored view=%s large=%s" % [str(panel.chart.view_range()), str(panel.is_chart_large())])
			_tour_mark("chart_restored")
			await _tour_wait(5.0)
	await _tour_enter("overview")
	_tour_mark("back_overview")
	await _tour_wait(8.0)
	for wx in ["cloudy", "overcast", "rain", "storm", "sunny"]:
		set_weather(wx)
		_tour_mark("weather_" + wx)
		await _tour_wait(8.0)
	# 画质档位切换：均衡 → 核显（走与用户相同的 quality_selected 信号）
	ui.quality_selected.emit("balanced")
	ui.set_quality_tier("balanced")
	_tour_mark("quality_balanced")
	await _tour_wait(8.0)
	ui.quality_selected.emit("igpu")
	ui.set_quality_tier("igpu")
	_tour_mark("quality_igpu")
	await _tour_wait(8.0)
	_deferred_open_abc()
	_tour_mark("abc_open")
	await _tour_wait(12.0)
	# 应用内没有现状/本研究运行时开关：两种运行方式同在对照表两行，
	# 巡检在此停留核对两行与年总量/调度分项数字。
	_tour_mark("mode_compare_in_abc")
	await _tour_wait(6.0)
	var abc_panel := get_node_or_null("UI/ABCPanel") as Control
	if abc_panel != null:
		abc_panel.visible = false
		ui.layout_panels()
	_tour_mark("abc_closed_final_overview")
	await _tour_wait(5.0)
	if str(OS.get_environment("ACCEPTANCE_ORBIT")) in ["1", "true", "on"]:
		await _acceptance_orbit()
	_tour_mark("done_quit")
	get_tree().quit()


## 冻结帧：总览 → 目标机位的飞行在进度 u 处定格（内景取第一段：总览 → 楼前）。
func _enter_frozen(key: String, u: float) -> void:
	if underground_on:
		set_underground(false, true)
	if key == "overview":
		_snap_to(scenes_data["overview"]["cam"])
		_transformer_closeup = false # 冻结帧走总览正常机位，不用近景藏弧线
		return
	_restore_scene_state()
	active_scene = key
	_show_panel_for(key)
	ui.set_scene_active(key)
	var from_cam: Dictionary = scenes_data["overview"]["cam"]
	var to_cam: Dictionary = scenes_data["scenes"][key]["cam"]
	if scenes_data["scenes"][key].has("front"):
		to_cam = scenes_data["scenes"][key]["front"]
	rig.apply_eased_between(from_cam, to_cam, u)
	_setup_glass() # 场景栏仍走实色底（不恢复玻璃）
	_refresh_panel()

func _snap_to(cam: Dictionary) -> void:
	var t: Array = cam["target"]
	rig.az = float(cam["az"])
	rig.el = float(cam["el"])
	rig.dist = float(cam["dist"])
	rig.target = Vector3(t[0], t[1], t[2])
	rig.cancel_flight()

## 测试模式：直接落位、不飞行动画。
func _enter_instant(key: String) -> void:
	# 直接落位 supersede 之前未完成的飞行入场：_snap_to 会 cancel_flight，
	# 若不清空 _pending_entry，下一帧 _process 会把 _finish_entry 抢跑、
	# 机位被抢回上一个场景（verify 里 enter_scene("dist") 后再
	# _enter_instant("storage") 即复现：机位回到配电房）。
	_pending_entry = ""
	_pending_exit = false
	if underground_on:
		set_underground(false, true)
	if key == "overview":
		if _close_cam:
			# 变压器近景（T2，?close=1）：正北侧俯视箱体中心 (140, 2.0, 38)，
			# dist 14m、az PI（正北）、el 0.35；围栏 7.5×5.5m、绝缘子顶 5.43m 全入框。
			# v6h 旧机位 az 0.73/el 0.29/dist 14（东南侧）算出的相机 (148.9, 6.0, 48.0)
			# 落在新宿舍楼体（Godot x 110.5–153.5、z 47.5–62.5、高 14）内，17 图全黑；
			# 且视线距 s3t_tree4_068 树干仅 4.1m。改从正北看：相机 (140, 6.8, 25.3)，
			# 在宿舍以北、报告厅以南的空草地上，视线沿 x=140 直指南，不穿任何楼体；
			# 挡路的 s3t_tree2_070（视线北段距树干 2.5m）随 data/tree_moves.json 移走。
			# 正北视角下基座南沿屏上跨度约 270px（>250px 可看清口径不变）。
			_snap_to({"az": 3.14159, "el": 0.35, "dist": 14.0, "target": [140.0, 2.0, 38.0]})
			rig.set_limits({"dist": [3.0, 36.0], "el": [0.08, 1.15]})
			rig.arm_limits(true)
			# 近景藏 V2G 弧线：弧线远段（贝塞尔后半程贴近储能站一侧）在该机位下
			# 恰成横贯左草地的水平细线，初看像 stray 光效；只藏近景，总览/充电区不动。
			_transformer_closeup = true
		else:
			_snap_to(scenes_data["overview"]["cam"])
			_transformer_closeup = false
		return
	_restore_scene_state()
	active_scene = key
	var sc: Dictionary = scenes_data["scenes"][key]
	_show_panel_for(key)
	if key == "classroom":
		campus.set_host_visible("haoxue", false)
		cls_interior.visible = true
	elif key == "dist":
		campus.set_host_visible("dist", false)
		dist_interior.visible = true
	elif key == "storage":
		shell_open = true
		campus.set_shell_translucent(true)
		panel.set_shell_open(true) # 面板是进场前按 shell_open=false 建的，不同步文案会一直写“关”
		sto_interior.visible = true
	elif key == "pv":
		pv_detail.visible = true
	if key == "storage" and _close_cam:
		# 柜面近拍：正对 3 台电池柜前脸（世界 x 105.6–108.8、前脸 z 38.5），
		# 流光点 z 38.58、球后缘 38.50 恰贴柜面。dist 5m、目标柜面中心 (107.2, 1.4, 38.6)；
		# limits 的 dist 下限 8m 会把机位钳回 8m，近拍改用放宽的副本
		#（只改运行时 limits，不动 data/scenes.json）。
		_snap_to({"az": 0.0, "el": 0.18, "dist": 5.0, "target": [107.2, 1.4, 38.6]})
		var lim: Dictionary = (sc.get("limits", {}) as Dictionary).duplicate(true)
		lim["dist"] = [3.0, 36.0]
		lim["az"] = [-1.2, 0.1]
		rig.set_limits(lim)
		rig.arm_limits(true)
	else:
		_snap_to(sc["cam"])
		if sc.has("limits"):
			rig.set_limits(_scene_limits(key))
			rig.arm_limits(true)
	ui.set_scene_active(key)
	_setup_glass() # 场景栏仍走实色底（不恢复玻璃）
	_refresh_panel()

func set_weather(key: String) -> void:
	if not weather_data["presets"].has(key):
		return
	var p: Dictionary = weather_data["presets"][key]
	for k in p:
		current_wx[k] = p[k]
	weather.set_weather(key)
	_rebuild_sim()
	_rebuild_classroom()
	ui.set_weather_active(key)
	_refresh_panel()

func _scene_cam(key: String) -> Dictionary:
	return scenes_data["scenes"][key]["cam"]

func _restore_scene_state() -> void:
	# 恢复所有宿主楼体、藏起内景、关闭外壳半透明
	_transformer_closeup = false # 离开近景机位：弧线门控回到按场景判定
	for id in ["haoxue", "dist"]:
		campus.set_host_visible(id, true)
	cls_interior.visible = false
	dist_interior.visible = false
	sto_interior.visible = false
	pv_detail.visible = false
	if shell_open:
		shell_open = false
		campus.set_shell_translucent(false)
	rig.arm_limits(false)
	rig.set_limits({})

func _show_panel_for(key: String) -> void:
	var sc: Dictionary = scenes_data["scenes"][key]
	panel.visible = true
	var extra := ""
	if key == "classroom":
		extra = "classroom"
	elif key == "storage":
		extra = "storage"
	panel.build(String(sc["title"]), extra, shell_open)
	panel.set_strategy_sel(cls_strategy)
	var narrow := get_viewport().get_visible_rect().size.x < 760.0
	panel.set_minimized(narrow)
	ui.layout_panels()

func enter_scene(key: String) -> void:
	if underground_on:
		set_underground(false, true)
	if key == "overview":
		exit_scene()
		return
	if not scenes_data["scenes"].has(key):
		return
	# 从一个场景直切另一个：先恢复上一个场景的剖切，避免两套内景叠加
	_restore_scene_state()
	_pending_entry = ""
	_pending_exit = false
	active_scene = key
	_show_panel_for(key)
	_play_veil(1000) # 过场遮罩：与 1 秒飞行同起同落（两段飞行合计也是 1 秒）
	ui.set_scene_active(key)
	var sc: Dictionary = scenes_data["scenes"][key]
	if key == "classroom" or key == "dist":
		# 两段飞行：楼前 500ms → 剖切 → 内景 500ms（合计 1 秒）
		_pending_entry = key
		rig.fly_to(sc["front"], 500, Callable(self, "_on_entry_phase2").bind(key))
	elif key == "storage":
		shell_open = true
		campus.set_shell_translucent(true)
		panel.set_shell_open(true) # 面板是进场前按 shell_open=false 建的，不同步文案会一直写“关”
		sto_interior.visible = true
		rig.fly_to(sc["cam"], 1000, Callable(self, "_on_landed").bind(key))
	elif key == "pv":
		pv_detail.visible = true
		rig.fly_to(sc["cam"], 1000, Callable(self, "_on_landed").bind(key))
	else:
		rig.fly_to(sc["cam"], 1000, Callable(self, "_on_landed").bind(key))
	_setup_glass() # 场景栏仍走实色底（不恢复玻璃）
	_refresh_panel()

func _on_entry_phase2(key: String) -> void:
	if active_scene != key:
		return
	_pending_entry = ""
	_finish_entry(key)
	rig.fly_to(_scene_cam(key), 500, Callable(self, "_on_landed").bind(key))

func _finish_entry(key: String) -> void:
	# 飞行被用户拖动打断时直接完成剖切并落到内景机位，避免停在实心楼体里贴墙
	if key == "classroom":
		campus.set_host_visible("haoxue", false)
		cls_interior.visible = true
	elif key == "dist":
		campus.set_host_visible("dist", false)
		dist_interior.visible = true
	_snap_to(_scene_cam(key))
	rig.set_limits(_scene_limits(key))
	rig.arm_limits(true)

func _on_landed(key: String) -> void:
	if active_scene != key:
		return
	if scenes_data["scenes"][key].has("limits"):
		rig.set_limits(_scene_limits(key))
		rig.arm_limits(true)

## 总览限位（2026-12-18 360°穿模验收）：滚轮推近下限 95m。
## 此前总览未 armed，滚轮可推到 30m，相机进楼体下半屏全黑
## （overview_dist_user_min 帧实证）。地下机位 dist 320/el 0.95 在限内。
## 场景限位副本 + 方位角限位注入（2026-12-18 360°穿模验收实测：
## 储能站 az 转过约 +15° 相机进宿舍楼、-60° 以外进树冠；配电房
## az 超过 ±45° 只剩母线特写。只改运行时副本，不动 data/scenes.json。）
func _scene_limits(key: String) -> Dictionary:
	var lim: Dictionary = (scenes_data["scenes"][key].get("limits", {}) as Dictionary).duplicate(true)
	if key == "storage":
		lim["az"] = [-1.2, 0.1]
	elif key == "dist":
		lim["az"] = [-0.8, 0.8]
	return lim

func _arm_overview_limits() -> void:
	rig.set_limits({"dist": [95.0, 420.0], "el": [0.14, 1.25]})
	rig.arm_limits(true)

func exit_scene() -> void:
	if underground_on:
		set_underground(false, true)
		return
	_transformer_closeup = false # 回总览正常机位：弧线重新按场景判定
	if active_scene == "" and not _pending_exit:
		_arm_overview_limits()
		rig.fly_to(scenes_data["overview"]["cam"], 1000)
		_play_veil(1000)
		ui.set_scene_active("overview")
		_setup_glass() # 回到总览：场景栏改实色底（池塘遮挡）
		return
	var key := active_scene
	active_scene = ""
	_pending_entry = ""
	panel.visible = false
	ui.layout_panels()
	ui.set_scene_active("overview")
	_play_veil(1000) # 过场遮罩：与回总览飞行同起同落
	if key == "classroom" or key == "dist":
		# 两段退出：藏内景、恢复楼体 → 楼前 500ms → 总览 500ms
		_pending_exit = true
		_restore_scene_state()
		rig.fly_to(scenes_data["scenes"][key]["front"], 500, Callable(self, "_on_exit_phase2"))
	else:
		_restore_scene_state()
		rig.fly_to(scenes_data["overview"]["cam"], 1000)
	_arm_overview_limits()
	_setup_glass() # 回到总览：场景栏改实色底（池塘遮挡）

func _on_exit_phase2() -> void:
	_pending_exit = false
	rig.fly_to(scenes_data["overview"]["cam"], 500)

## 地面 / 地下模式切换（2026-12-06 恢复线，旧 HTML setView 同口径）：
## 地下模式：地下组显示、井盖隐藏、地表淡化到 0.08、地面大 slab 隐藏、
## 相机飞到高空俯视、太阳阴影关掉（否则淡化后的楼体阴影仍压进管沟）、
## 标签与 V2G 弧线藏起、走向小图显示。地面模式反向恢复。
## 只在总览态切换：场景内开地下先瞬时回总览（不走退出飞行）。
func set_underground(on: bool, instant := false) -> void:
	if underground == null or underground_on == on:
		return
	if _line_card_open:
		_hide_line_card()
	if on and active_scene != "":
		_pending_entry = ""
		_pending_exit = false
		_restore_scene_state()
		active_scene = ""
		panel.visible = false
		ui.layout_panels()
		ui.set_scene_active("overview")
	underground_on = on
	underground.set_visible_under(on)
	cable_map.visible = on and get_viewport().get_visible_rect().size.x >= 760.0
	ui.set_underground_active(on)
	labels.visible = not on
	if on:
		_sun_shadow_saved = sun.shadow_enabled
		sun.shadow_enabled = false
	else:
		sun.shadow_enabled = _sun_shadow_saved
	_fade_active = false # 旧淡化作废；instant 分支也不留残余驱动
	if instant:
		campus.set_surface_fade(1.0 if on else 0.0)
		_snap_to(UNDER_CAM if on else scenes_data["overview"]["cam"])
	else:
		_play_veil(1000)
		# 墙钟驱动淡化（2026-12-10 P1）：旧 create_tween().tween_method 按帧
		# delta 推进，Runner 软件渲染 1fps 时 1 秒淡化拖到 20–60 秒；改
		# _process 里按 Time.get_ticks_msec() 推进，弱显卡上也 1 秒墙钟落定；
		# 正常机器每帧推进、仍是 1 秒平滑过渡。落定值与原来一致（1.0/0.0）。
		_fade_from = campus.get_surface_fade()
		_fade_to = 1.0 if on else 0.0
		_fade_start_ms = Time.get_ticks_msec()
		_fade_active = true
		campus.set_surface_fade(_fade_from)
		rig.fly_to(UNDER_CAM if on else scenes_data["overview"]["cam"], 1000)

## 线路信息卡：复用场景面板（标题 + 实时功率/方向 + 说明 + 备注），
## 图表藏起、返回按钮改“关闭”。点电缆/井/井盖/变电室时打开。
func show_line_card(idx: int) -> void:
	if underground == null:
		return
	var info: Dictionary = underground.get_line_info(idx, sim.state_at(hour))
	_line_card_idx = idx
	_line_card_open = true
	panel.show_info(String(info["title"]), _line_card_rows(info))
	ui.layout_panels()

func _refresh_line_card() -> void:
	if not _line_card_open or underground == null or _line_card_idx < -1:
		return
	var info: Dictionary = underground.get_line_info(_line_card_idx, sim.state_at(hour))
	panel.set_live(_line_card_rows(info))

func _hide_line_card() -> void:
	_line_card_open = false
	_line_card_idx = -1
	panel.visible = false
	ui.layout_panels()

func _line_card_rows(info: Dictionary) -> Array:
	return [
		["实时功率", String(info["pow_text"])],
		["功率方向", String(info["dir_text"])],
		["线路说明", String(info["desc"])],
		["备注", String(info["note"])],
	]

## 点击拾取（旧 HTML dragMoved<6 同口径：按压/抬起位移 <6px 才算点击，
## 拖动旋转不触发）。只在总览态响应：地面模式点井盖（层 4），
## 地下模式点电缆/井/变电室（层 2）。UI 按钮的点击不会走到这里。
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if mb.pressed:
			_press_pos = mb.position
			_pressing = true
		elif _pressing:
			_pressing = false
			if mb.position.distance_to(_press_pos) < 6.0:
				_handle_underground_click(mb.position)

func _handle_underground_click(screen_pos: Vector2) -> void:
	if underground == null or active_scene != "":
		return
	var from := rig.project_ray_origin(screen_pos)
	var to := from + rig.project_ray_normal(screen_pos) * 1000.0
	var params := PhysicsRayQueryParameters3D.create(from, to)
	params.collision_mask = PICK_CABLE_LAYER if underground_on else PICK_MANHOLE_LAYER
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(params)
	if hit.is_empty():
		return
	var col: Object = hit.get("collider")
	if col != null and col.has_meta("line"):
		show_line_card(int(col.get_meta("line")))

const PICK_CABLE_LAYER := 2
const PICK_MANHOLE_LAYER := 4

## 性能日志（2026-12-07 性能线）：写 GPU 型号、画质档、每 2 秒一行帧率/帧耗时。
## 优先写 exe 所在目录（安装器装到 %LOCALAPPDATA%\CampusVPPDemo，perf.log 就在
## 游戏目录里，用户直接能找到）；写不下时回落 user://（Windows 上是
## %APPDATA%\Godot\app_userdata\Campus VPP Demo\perf.log）。
func _setup_perf_log() -> void:
	var exe_dir := OS.get_executable_path().get_base_dir()
	var p := exe_dir.path_join("perf.log")
	var f := FileAccess.open(p, FileAccess.WRITE)
	if f == null:
		p = "user://perf.log"
		f = FileAccess.open(p, FileAccess.WRITE)
	if f == null:
		print("[Perf] 日志写不下（exe 目录与 user:// 都打不开）")
		return
	_perf_path = p
	_perf_started_ms = Time.get_ticks_msec()
	f.store_line("Campus VPP Demo perf log")
	f.store_line("gpu=" + RenderingServer.get_video_adapter_name())
	f.store_line("tier=" + _quality_tier + " msaa=" + str(get_viewport().msaa_3d) + " scale=" + str(get_viewport().scaling_3d_scale) + " shadows=" + str(sun.shadow_enabled))
	f.close()
	print("[Perf] 日志写到：", _perf_path)

## 仿真时间推进（抽出供 verify 逻辑断言）：1× 时 2 秒推进 1 仿真小时，
## 调速只乘倍率；暂停不推进；到 24:00 停。曲线/SOC/室温都读 hour 同步。
func advance_sim(delta: float) -> void:
	if not playing:
		return
	hour += delta * 0.5 * sim_speed
	if hour >= 24.0:
		hour = 24.0
		playing = false
		ui.set_playing(false)

func _process(delta: float) -> void:
	# 性能采样：每 2 秒往 perf.log 追加一行；写失败就停，不刷屏。
	if _perf_path != "":
		_perf_accum += delta
		_perf_frames += 1
		if _perf_accum >= 2.0 and _perf_frames > 0:
			var avg_ms := _perf_accum / float(_perf_frames) * 1000.0
			var fps := float(_perf_frames) / _perf_accum
			var pf := FileAccess.open(_perf_path, FileAccess.READ_WRITE)
			if pf != null:
				pf.seek_end()
				pf.store_line("t=%.1fs fps=%.1f frame_ms=%.1f tier=%s" % [(Time.get_ticks_msec() - _perf_started_ms) / 1000.0, fps, avg_ms, _quality_tier])
				pf.close()
			else:
				_perf_path = ""
			_perf_accum = 0.0
			_perf_frames = 0
	# 墙钟淡化驱动（2026-12-10 P1）：按流逝墙钟推进，与帧率无关；
	# 1fps 下首帧后下一帧即到 1.0（一步落定），正常机器 60 帧平滑过渡。
	if _fade_active:
		var fu := clampf(float(Time.get_ticks_msec() - _fade_start_ms) / float(FADE_DUR_MS), 0.0, 1.0)
		campus.set_surface_fade(lerpf(_fade_from, _fade_to, fu))
		if fu >= 1.0:
			_fade_active = false
	_update_veil()
	_t += delta
	# 视口宽度变化超过 50px 时重算玻璃质量（窗口缩放/旋转时降质或恢复）
	var vw := get_viewport().get_visible_rect().size.x
	if absf(vw - _last_vp_w) > 50.0:
		_last_vp_w = vw
		_setup_glass()
	advance_sim(delta)
	# 飞行被打断的收尾（原 Demo finishEntry / finishExit 的等价逻辑）
	if _pending_entry != "" and not rig.is_flying():
		var k := _pending_entry
		_pending_entry = ""
		_finish_entry(k)
	# 内景限位安全网（2026-12-09 教室修复线）：已落位进教室/配电房后，
	# limits 绝不能是未 armed 状态（未 armed 时相机无盒钳制，拖动会穿墙/
	# 穿天花板）。飞行中与待入场时不碰（那时本就应是未 armed）；退出时
	# active_scene 已清成 ""，也不会误触。
	# 冻结帧除外（2026-12-10 修）：_enter_frozen 也置 active_scene="classroom"、
	# _pending_entry=""、不飞行，但相机是总览→楼前飞行中段的定格姿态、
	# target 在教室 target_box 之外；此时 arm 会把 dist 钳到 8、冻结帧全毁
	# （verify run 48352566854 的冻结帧 dist=8.0 即此因）。只当 target 已在
	# 该场景 target_box 内（真正落位）才 arm。
	if (active_scene == "classroom" or active_scene == "dist") and _pending_entry == "" and not rig.is_flying() and not rig.is_limits_armed():
		var _lim: Dictionary = _scene_limits(active_scene)
		var _tb: Array = _lim["target_box"]
		var _tgt: Vector3 = rig.target
		if _tgt.x >= float(_tb[0][0]) and _tgt.x <= float(_tb[1][0]) and _tgt.y >= float(_tb[0][1]) and _tgt.y <= float(_tb[1][1]) and _tgt.z >= float(_tb[0][2]) and _tgt.z <= float(_tb[1][2]):
			rig.set_limits(_lim)
			rig.arm_limits(true)
	if _pending_exit and not rig.is_flying():
		_pending_exit = false
		rig.fly_to(scenes_data["overview"]["cam"], 500)
	var st: Dictionary = sim.state_at(hour)
	weather.update_frame(hour, delta)
	campus.set_bake_light(weather.bake_factor)
	_update_visuals(st, delta)
	_update_clock(st)
	var now_ms := Time.get_ticks_msec()
	if active_scene != "" and now_ms - _panel_ms > 400:
		_panel_ms = now_ms
		_refresh_panel()
	# 地下模式：流光点按实时仿真运动；走向小图 400ms 刷新一次实时功率。
	if underground != null and underground_on:
		underground.update_frame(st, _t, delta)
		if now_ms - _map_ms > 400:
			_map_ms = now_ms
			if cable_map != null and cable_map.visible:
				cable_map.refresh(st)
	if _line_card_open and now_ms - _panel_ms > 400:
		_panel_ms = now_ms
		_refresh_line_card()

func _update_clock(st: Dictionary) -> void:
	var mode := "谷段模式"
	if st["price"] >= float(bill_data["price"]["peak_yuan_per_kwh"]) - 0.001:
		mode = "峰段模式"
	ui.set_clock(hour, mode + " · 日常调度")

## SOC 三色口径（壳体变色与机架 SOC 条共用，同一 SOC 绝不两色）：
## 绿 >50%、黄 >28%、红 ≤28%。面板/图表里的“应急保留线 56%”是放电
## 保留概念，不是变色阈值——旧版条子拿保留线当变色阈值（≤0.576 红），
## 56% 时壳绿条红，正是 run 45219977015 截图里贴片全橙的根因之一。
func _soc_color(soc: float) -> Color:
	return Color("#1d9e63") if soc > 0.5 else (Color("#d9a514") if soc > 0.28 else Color("#c23b3b"))

func _update_visuals(st: Dictionary, delta: float) -> void:
	var soc: float = st["soc"]
	# 储能柜颜色随 SOC（绿/黄/红）
	if _shell_mat != null:
		var target_col := _soc_color(soc)
		var c := _shell_mat.albedo_color.lerp(target_col, 0.08)
		c.a = _shell_mat.albedo_color.a
		_shell_mat.albedo_color = c
	# 机架 SOC 条：填充条左锚定在底槽内伸缩（fill = SOC，左缘固定），颜色与
	# 壳体同口径；旧版是居中缩放 + 两色（SOC ≤ 保留线+0.02 就红），56% 时
	# 壳是绿、条是红，自相矛盾，且无底槽、无黄档，肉眼认不出是条。
	for i in range(campus.storage_rack_bars.size()):
		var bar: MeshInstance3D = campus.storage_rack_bars[i]
		var f := clampf(soc, 0.02, 1.0)
		var bm := bar.mesh as BoxMesh
		var full_w: float = bm.size.x if bm != null else 1.1
		bar.scale.x = f
		bar.position.x = campus.storage_rack_bar_cx[i] - full_w * (1.0 - f) / 2.0
		var m: StandardMaterial3D = bar.material_override
		var col := _soc_color(soc)
		# 保留 alpha：地下模式淡化把条子压到 0.08，直接赋值会每帧刷回 1.0。
		var bc := col
		bc.a = m.albedo_color.a
		m.albedo_color = bc
		m.emission = col
	# 车辆 SOC 条
	for c in campus.car_fills:
		var fill: MeshInstance3D = c["fill"]
		var cur_soc := clampf(float(c["base_soc"]) + (hour - 8.0) * 0.014 - (0.10 if (bool(c["v2g"]) and float(st["ev"]) > 1.0) else 0.0), 0.08, 0.97)
		fill.scale.x = cur_soc
		# 条长按本条 full_w（campus_builder 写入；缺省 3.4m 兼容旧条）
		fill.position.x = float(c["cx"]) - float(c.get("full_w", 3.4)) * (1.0 - cur_soc) / 2.0
		var fm: StandardMaterial3D = fill.material_override
		var fcol := Color("#fb923c") if (bool(c["v2g"]) and float(st["ev"]) > 1.0) else (Color("#e2574c") if cur_soc < 0.3 else Color("#2fbf71"))
		# 保留 alpha：同上，地下模式淡化不被每帧刷回。
		var fc := fcol
		fc.a = fm.albedo_color.a
		fm.albedo_color = fc
		fm.emission = fcol
	# 夜晚窗户亮灯（按日光强度）
	var rise: float = current_wx.get("rise", 6.0)
	var set_h: float = current_wx.get("set", 19.0)
	var daylight := clampf(sin(PI * (hour - rise) / maxf(0.1, set_h - rise)) * 1.7, 0.0, 1.0)
	campus.set_night_windows(1.0 - daylight)
	# 树冠微摆（减弱动效时停摆，P3-4）
	if not _reduced:
		var i := 0
		for t in campus.tree_canopies:
			t.rotation.z = sin(_t * 0.7 + i * 1.3) * 0.02
			i += 1
	# 储能标签实时 SOC
	if not _storage_label.is_empty():
		labels.set_dynamic_text(_storage_label, "储能柜 · SOC %d%%" % int(round(soc * 100.0)))
	# 各场景细节动画
	if cls_interior.visible and not cls_results.is_empty():
		var cur: Dictionary = cls_model.at(cls_results[cls_strategy], hour)
		cls_interior.set_ac(bool(cur["on"]), float(cur["T"]), _t)
	if sto_interior.visible:
		sto_interior.update_frame(float(st["batt"]), _t, delta)
	if pv_detail.visible:
		pv_detail.update_frame(float(st["pv"]), float(current_wx.get("pv_factor", 1.0)), _t)
	# V2G 弧线只在总览与充电区可见。弧线是充电区→储能站的跨场景能量流，
	# 旧版 chg_detail 常驻可见、每帧都更新，进储能/光伏/教室/配电房内景
	# 也照画——run 45232401156 的 02-storage.png 里斜穿柜体的那束橙色
	# 细线 + 黄色球就是它（charge_detail.gd：0.12m 细基线 + r0.22 橙色
	# #fb923c 流光点，从 (44,2,76) 贝塞尔到 (108,3,38)，终点正在储能柜），
	# 不是阳光光尘：阳光光尘只在 pv_detail 里（储能场景 pv_detail.visible
	# = false，且光尘是 GPUParticles3D 粒子，与储能图里的细线形态完全不同）。总览保留弧线（_setup_interiors 注释的
	# 原设计意图：总览可见跨校园能量流），充电区保留，内景不再画。
	# 例外：变压器近景（?close=1，active_scene 仍是总览 ""）再藏一次——
	# 弧线远段在该机位下恰成横贯左草地的水平细线（17 图调查），只藏近景，
	# _close_cam 常驻也不影响切场景：进任何场景都经 _restore_scene_state 清标志。
	var _arc_scene := (active_scene == "" or active_scene == "charge") and not _transformer_closeup and not underground_on
	chg_detail.visible = _arc_scene
	if _arc_scene:
		chg_detail.update_frame(float(st["ev"]), hour, _t, float(current_wx.get("pv_factor", 1.0)))
	if dist_interior.visible:
		dist_interior.set_load_rate(float(st["grid"]) / 3000.0)

func _refresh_panel() -> void:
	if active_scene == "":
		return
	var st: Dictionary = sim.state_at(hour)
	match active_scene:
		"pv":
			panel.set_live([
				["当前光伏出力", "%d kW" % int(round(float(st["pv"])))],
				["装机容量", "800 kWp（规划）"],
				["当前天气 / 光伏系数", "%s ×%.2f" % [str(current_wx.get("name", "")), float(current_wx.get("pv_factor", 1.0))]],
				["有效日照时段（情景设定）", "%s–%s · %.1f 小时" % [SimEngine.fmt_hour(float(current_wx.get("rise", 6.0))), SimEngine.fmt_hour(float(current_wx.get("set", 19.0))), float(current_wx.get("set", 19.0)) - float(current_wx.get("rise", 6.0))]],
				["今日累计发电", "%s kWh" % _fmt_num(_blur10(float(sim.plan.get("pv_gen", 0.0))))],
				["逆变器状态", "DC 转 AC 转换中" if float(st["pv"]) > 2.0 else "待机（无光照）"],
			])
			panel.chart.set_day(sim.plan, hour, 0.5561, playing)
		"storage":
			var b: float = st["batt"]
			# 面板 SOC 条与壳体/3D 机架条共用 _soc_color（绿 >50%）：56% 为绿。
			# 旧版这里用保留线阈值（≤0.58 红），56% 时面板条红、壳与 3D 条绿，
			# 同一 SOC 两色——run 45226479162 的 02-storage.png 里 y339–348 那条
			# #dc2626 红条就是这根面板 ProgressBar，不是保留线条。
			# 保留线仍是独立元素：条下红字 Label + 图表里红色虚线，不另画条。
			panel.set_live([
				# 储能 SOC 显示值钳制到容量（2026-12-04 窄幅修复 #8）：_blur10(215)=220，
				# SOC 100% 时面板曾写“100% · 220 / 215 kWh”，自相矛盾。仿真本身已在
				# sim_engine 里把 SOC 钳在 [保留线, 1.0]，绝不会算出 220，这是纯显示
				# 问题：只钳显示值，不动仿真与数字口径（容量仍是 215 kWh）。
				["储能 SOC", "%d%% · %s / 215 kWh" % [int(round(float(st["soc"]) * 100.0)), _fmt_num(minf(_blur10(float(st["soc"]) * 215.0), 215.0))]],
				["应急保留线（红区）", "55.61% · 120 kWh"],
				["当前状态", ("放电 %d kW" % int(round(b))) if b > 1.0 else (("充电 %d kW" % int(round(-b))) if b < -1.0 else "待机")],
				["散热风扇", "高速运转" if absf(b) > 1.0 else "低速待机"],
				["日常放电", "条件触发：午间光伏富余才放电"],
			], [
				{"pct": float(st["soc"]) * 100.0, "color": "#" + _soc_color(float(st["soc"])).to_html(false), "resv_pct": 55.61, "resv_kwh": "120"},
			])
			panel.chart.set_day(sim.plan, hour, 0.5561, playing)
		"classroom":
			var cur: Dictionary = cls_model.at(cls_results[cls_strategy], hour)
			var T: float = cur["T"]
			var band := "偏冷（过冷不舒适）" if T < 24.0 else ("偏热（不舒适）" if T > 28.0 else "舒适带内")
			var res: Dictionary = cls_results[cls_strategy]
			panel.set_live([
				["当前室温（模型一）", "%.1f ℃" % T],
				["室外温度", "%.1f ℃ · %s" % [cls_model.tout(hour), str(current_wx.get("name", ""))]],
				["空调状态", "2 台运行制冷中" if bool(cur["on"]) else "停机（靠热惯性维持）"],
				["舒适度判定", "%s（舒适带 24–28 ℃）" % band],
				["本策略今日空调电量", "%s kWh · %s 元" % [_fmt_num(_blur10(float(res["kwh"]))), _fmt_num(_blur10(float(res["cost"]))) ]],
			])
			panel.chart.set_temp(cls_results, cls_strategy, hour, playing)
		"charge":
			var rows := [
				["V2G 状态", "未来扩展，未纳入本次测算"],
				["V2G 接入", "未接入（学校现仅 8 辆车）"],
				["在场车辆", "3 辆（带 SOC 条）"],
			]
			var bars: Array = []
			var ci := 0
			for c in campus.car_fills:
				var cur_soc := clampf(float(c["base_soc"]) + (hour - 8.0) * 0.014 - (0.10 if (bool(c["v2g"]) and float(st["ev"]) > 1.0) else 0.0), 0.08, 0.97)
				rows.append(["车辆 %d%s" % [ci + 1, "（V2G 预留）" if bool(c["v2g"]) else ""], "%d%%" % int(round(cur_soc * 100.0))])
				bars.append({"pct": cur_soc * 100.0, "color": "#ea580c" if (bool(c["v2g"]) and float(st["ev"]) > 1.0) else ("#dc2626" if cur_soc < 0.3 else "#059669")})
				ci += 1
			rows.append(["离校要求", "参与车辆离校电量须达 80%"])
			panel.set_live(rows, bars)
			panel.chart.set_day(sim.plan, hour, 0.5561, playing)
		"dist":
			var rate := 100.0 * float(st["grid"]) / 3000.0
			panel.set_live([
				["母线购电功率", "%d kW" % int(round(float(st["grid"])))],
				["变压器负载率", "%d%%（总容量 3000 kVA）" % int(round(rate))],
				["储能 SOC", "%d%% · 保留线 55.61%%" % int(round(float(st["soc"]) * 100.0))],
				["运行模式", "日常调度 · %s" % ("峰段" if float(st["price"]) >= 0.5583 - 0.001 else "谷段")],
			], [
				{"pct": rate, "color": "#dc2626" if rate > 90.0 else "#0284c7"},
			])
			panel.chart.set_day(sim.plan, hour, 0.5561, playing)

func _blur10(v: float) -> float:
	# 四舍五入到十位（展示用模糊化，与 ui_controller.gd 的 _blur10 同口径）：
	# 用电量（kWh）与费用（元）只在显示时模糊，底层仿真数保持精确。
	return float(int(round(v / 10.0)) * 10)

func _fmt_num(n: float) -> String:
	# 千分位格式化（如 3,399）
	var neg := n < 0.0
	var s := str(int(round(absf(n))))
	var out := ""
	while s.length() > 3:
		out = "," + s.right(3) + out
		s = s.left(s.length() - 3)
	out = s + out
	return ("-" + out) if neg else out
