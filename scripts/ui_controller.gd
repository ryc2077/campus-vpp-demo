class_name UIController
extends CanvasLayer
## 顶栏 / 场景栏 / 天气胶囊 / 时间控制 / 运行方式对照面板。
## 只发信号、不算数；仿真与场景切换由 main.gd 驱动。
## （UITokens 用 preload 而不用全局 class_name：新文件进不了本地陈旧的
## .godot 类缓存，headless 下会报未声明；preload 在本地与 Actions 都稳。）

const UITokens = preload("res://scripts/ui_tokens.gd")
##
## UI/UX Pro Max（Operate 仪表盘，拨盘 variance 中低 / motion 中低 / density 高）：
##  - 触摸目标 ≥44×44px、间距 8px（tscn 里已定死）；正文 16px、行高 1.5；
##    正文与白底对比度 ≥4.5:1（#1e293b/#475569 系，见 res://data/colors.csv 第 1 行 SaaS）。
##  - 图表不只靠颜色：见 charts.gd（虚线/点线 + 图例色块 + 末端直标值）。
##  - 退出比进入快：对照面板进入 180ms、退出 120ms（约 67%）；动效只动 transform/opacity。
##  - 无 emoji/字形图标（▶ ⏸ ▴ ▾ ← 全部改文字动词）；无卡中卡；无紫蓝渐变。
##  - 玻璃只在两处浮层控件（场景栏、天气胶囊），文字面板保持实色可读。

signal scene_selected(key: String)
signal weather_selected(key: String)
signal play_toggled(playing: bool)
signal time_changed(hour: float)
signal abc_toggle_pressed
signal underground_toggled(on: bool)
signal quality_selected(tier: String)
signal speed_selected(speed: float)

var strategies: Dictionary = {}
var weather_order: Array = []
var weather_names: Dictionary = {}
var font: Font # 中文字体：main.gd 启动时赋；_mk_label 新建的 ABC 表格行创建时直接挂上
var playing := false
var reduced_motion := false
var _wx_buttons: Dictionary = {}
var _scene_buttons: Dictionary = {}
var _springs := PressSpringSet.new()
var _abc_font_size := 18 # 对照表字号 18px（改版放大；窄屏 16px，见 _apply_narrow_layout）
var _narrow_w := -1.0
var _scene_panel: PanelContainer
var _abc_tween: Tween
var _abc_token := 0
var _abc_exit_token := 0
var _under_btn: Button = null # 地下模式开关（2026-12-06 恢复线）：顶栏动态建，与 ABCToggle 同款实色按钮
var _quality_btn: OptionButton = null # 画质切换（2026-12-06 瘦身线）：顶栏动态建，放地下按钮之后
var _quality_tiers := ["high", "balanced", "smooth", "igpu"] # 与 QualitySettings.ORDER 同序
var _quality_wide := ["高画质", "均衡", "流畅", "核显"] # 宽屏 item 文案
var _quality_narrow := ["高", "均衡", "流畅", "核显"] # 窄屏（<672px）item 文案
# 模拟调速（2026-12-19 用户上台前发现缺失）：0.5/1/2/4/8 五档，默认 1×
# 与现版推进速率一致。文案只用数字+×，不引入字体子集外汉字。
const SPEED_TIERS := [0.5, 1.0, 2.0, 4.0, 8.0]
var sim_speed := 1.0
var _speed_buttons: Dictionary = {}

@onready var clock_label: Label = %ClockLabel
@onready var mode_chip: Label = %ModeChip
@onready var time_slider: HSlider = %TimeSlider
@onready var time_label: Label = %TimeLabel
@onready var play_button: Button = %PlayButton
@onready var abc_panel: PanelContainer = %ABCPanel
@onready var abc_grid: GridContainer = %ABCGrid
@onready var abc_note: Label = %ABCNote

func _ready() -> void:
	_scene_panel = get_node_or_null("ScenePanel") as PanelContainer
	# 实色按钮（顶栏操作 / 面板关闭）与玻璃按钮共用 UITokens 一套 token（P2-4）；
	# 此前这里是 Godot 默认主题按钮，与玻璃按钮两套样式并存。
	UITokens.style_solid_button(play_button)
	UITokens.style_solid_button(%ABCToggle)
	UITokens.style_solid_button(%ABCClose)
	# 地下模式开关：放顶栏 ABCToggle 之后（天气按钮附近），样式与 ABCToggle 一致。
	_under_btn = Button.new()
	_under_btn.name = "BtnUnderground"
	_under_btn.text = "地下模式"
	_under_btn.toggle_mode = true
	_under_btn.custom_minimum_size = Vector2(0, 44)
	if font != null:
		_under_btn.add_theme_font_override("font", font)
	UITokens.style_solid_button(_under_btn)
	get_node("TopBar/HBox").add_child(_under_btn)
	_springs.attach(_under_btn)
	_under_btn.pressed.connect(func() -> void: underground_toggled.emit(_under_btn.button_pressed))
	# 画质切换：放地下按钮之后，三档（高/均衡/流畅）；样式与地下按钮一致。
	_quality_btn = OptionButton.new()
	_quality_btn.name = "BtnQuality"
	_quality_btn.custom_minimum_size = Vector2(0, 44)
	if font != null:
		_quality_btn.add_theme_font_override("font", font)
	for t in _quality_wide:
		_quality_btn.add_item(t)
	UITokens.style_option_button(_quality_btn)
	get_node("TopBar/HBox").add_child(_quality_btn)
	_springs.attach(_quality_btn)
	_quality_btn.item_selected.connect(func(idx: int) -> void:
		quality_selected.emit(_quality_tiers[idx])
	)
	# 调速胶囊：顶栏下方左侧（天气胶囊在右侧、场景面板在右侧，左侧空），
	# 五档一字排开一点即切，当前档 pressed 高亮（UITokens 实色 pressed 态）。
	var speed_pill := PanelContainer.new()
	speed_pill.name = "SpeedPill"
	speed_pill.set_anchors_preset(Control.PRESET_TOP_LEFT)
	speed_pill.offset_left = 12.0
	speed_pill.offset_top = 84.0
	var pill_style := StyleBoxFlat.new()
	pill_style.bg_color = Color(1, 1, 1, 0.93)
	pill_style.set_corner_radius_all(28)
	pill_style.content_margin_left = 8.0
	pill_style.content_margin_right = 8.0
	pill_style.content_margin_top = 6.0
	pill_style.content_margin_bottom = 6.0
	pill_style.shadow_color = Color(0.1, 0.2, 0.3, 0.18)
	pill_style.shadow_size = 6
	speed_pill.add_theme_stylebox_override("panel", pill_style)
	add_child(speed_pill)
	var speed_hbox := HBoxContainer.new()
	speed_hbox.add_theme_constant_override("separation", 4)
	speed_pill.add_child(speed_hbox)
	for tier in SPEED_TIERS:
		var sb := Button.new()
		sb.name = "BtnSpeed" + ("05" if tier == 0.5 else str(int(tier)))
		sb.text = ("0.5" if tier == 0.5 else str(int(tier))) + "×"
		sb.toggle_mode = true
		sb.custom_minimum_size = Vector2(52, 44)
		if font != null:
			sb.add_theme_font_override("font", font)
		UITokens.style_solid_button(sb)
		speed_hbox.add_child(sb)
		_springs.attach(sb)
		_speed_buttons[tier] = sb
		var t: float = tier
		sb.pressed.connect(func() -> void: set_speed(t))
	set_speed(1.0, false)
	get_viewport().size_changed.connect(_on_vp_resized)
	call_deferred("_on_vp_resized")
	time_slider.value_changed.connect(func(v: float) -> void:
		time_changed.emit(v * 0.25)
	)
	play_button.pressed.connect(func() -> void:
		playing = not playing
		play_button.text = "暂停仿真" if playing else "开始仿真"
		play_toggled.emit(playing)
	)
	%ABCToggle.pressed.connect(func() -> void:
		if abc_panel.visible:
			_close_abc()
		else:
			abc_panel.visible = true
			_play_abc_enter()
		abc_toggle_pressed.emit()
		layout_panels()
	)
	%ABCClose.pressed.connect(func() -> void: _close_abc())
	for key in ["sunny", "cloudy", "overcast", "rain", "storm"]:
		var b: Button = get_node("%Wx" + key.capitalize())
		_wx_buttons[key] = b
		# 天气胶囊是深色液态玻璃（糊取身后 3D 画面），用深底版白字样式；
		# 场景栏走实色底，仍用浅色版（见 _style_glass_button）。
		UITokens.style_glass_button_dark(b)
		_springs.attach(b)
		b.pressed.connect(func() -> void: weather_selected.emit(key))
	for key in ["overview", "pv", "storage", "classroom", "charge", "dist"]:
		var b: Button = get_node("%Btn" + key.capitalize())
		_scene_buttons[key] = b
		_style_glass_button(b)
		_springs.attach(b)
		b.pressed.connect(func() -> void: scene_selected.emit(key))
	_springs.attach(play_button)
	_springs.attach(%ABCToggle)
	_springs.attach(%ABCClose)

func _process(delta: float) -> void:
	_springs.tick(delta)

## 样式统一走 UITokens（P2-4）：玻璃按钮与实色按钮同一套 token。
func _style_glass_button(b: Button) -> void:
	UITokens.style_glass_button(b)

## 窄屏分支（P2-1）：按视口宽分三档重构，全部只改尺寸/显隐，不动布局结构。
## 975：时间滑杆缩短；672：模式芯片隐藏、标题 14px、场景栏按钮均分、ABC/场景面板满宽；
## 560：时间滑杆与时间标签隐藏、天气标签隐藏、ABC 表格字 14px。
func _on_vp_resized() -> void:
	_apply_narrow_layout(get_viewport().get_visible_rect().size.x)


func _apply_narrow_layout(w: float) -> void:
	var title := get_node("TopBar/HBox/TitleLabel") as Label
	var slider := %TimeSlider as HSlider
	# 地下模式开关：672 以下缩成“地下”，免得顶栏溢出。
	if _under_btn != null:
		_under_btn.text = "地下" if w < 672.0 else "地下模式"
	# 画质切换：672 以下 item 文案缩短（“高画质”→“高”），免得顶栏溢出。
	if _quality_btn != null:
		var labels := _quality_narrow if w < 672.0 else _quality_wide
		var sel := _quality_btn.selected
		for i in _quality_btn.item_count:
			_quality_btn.set_item_text(i, labels[i])
		if sel >= 0:
			_quality_btn.select(sel)
	if w < 560.0:
		mode_chip.visible = false
		slider.visible = false
		time_label.visible = false
		title.add_theme_font_size_override("font_size", 14)
	elif w < 672.0:
		mode_chip.visible = false
		slider.visible = true
		slider.custom_minimum_size = Vector2(80, 44)
		time_label.visible = true
		title.add_theme_font_size_override("font_size", 14)
	elif w < 975.0:
		mode_chip.visible = true
		slider.visible = true
		slider.custom_minimum_size = Vector2(100, 44)
		time_label.visible = true
		title.add_theme_font_size_override("font_size", 16)
	else:
		mode_chip.visible = true
		slider.visible = true
		slider.custom_minimum_size = Vector2(150, 44)
		time_label.visible = true
		title.add_theme_font_size_override("font_size", 16)
	# 场景栏：672 以下按钮取消固定宽、均分整栏；恢复时还原因子。
	# Round 2：栏宽 672 -> 720（±360，与 main.tscn 一致），内容实测需 660px，
	# 旧栏内宽 648 < 660 已溢出 12px；按钮 96/116 -> 92/112、间距 8 -> 6，
	# 内容合计 626px，内宽 696px，留 70px 裕量，不再顶出右缘。
	var scene_bar := get_node("SceneBar") as Control
	var scene_hbox := get_node("SceneBar/HBox") as HBoxContainer
	var narrow_scene := w < 672.0
	var half_w := maxf(0.0, w * 0.5 - 12.0)
	scene_bar.offset_left = -half_w if narrow_scene else -360.0
	scene_bar.offset_right = half_w if narrow_scene else 360.0
	scene_hbox.add_theme_constant_override("separation", 4 if narrow_scene else 6)
	for k in _scene_buttons:
		var b: Button = _scene_buttons[k]
		if narrow_scene:
			b.custom_minimum_size = Vector2(0, 44)
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			b.add_theme_font_size_override("font_size", 13)
		else:
			b.custom_minimum_size = Vector2(112 if k == "classroom" else 92, 44)
			b.size_flags_horizontal = Control.SIZE_FILL
			b.add_theme_font_size_override("font_size", 16)
	# 天气胶囊：560 以下藏“天气”标签、按钮缩到 40px，胶囊随之收窄。
	var wx_hbox := get_node("WxPill/HBox") as HBoxContainer
	var wx_label := get_node("WxPill/HBox/WxLabel") as Label
	var wx_pill := get_node("WxPill") as Control
	var narrow_wx := w < 560.0
	wx_label.visible = not narrow_wx
	wx_hbox.add_theme_constant_override("separation", 4 if narrow_wx else 8)
	for k in _wx_buttons:
		var b: Button = _wx_buttons[k]
		b.custom_minimum_size = Vector2(40 if narrow_wx else 48, 44)
	wx_pill.offset_left = -308.0 if narrow_wx else -364.0
	# ABC 面板：672 以下满宽（左右各留 12px）；560 以下表格字 16px（重建一次）。
	var new_size := 16 if w < 560.0 else 18
	abc_panel.offset_left = -(w - 24.0) if w < 672.0 else -692.0
	if new_size != _abc_font_size:
		_abc_font_size = new_size
		if not strategies.is_empty():
			_build_abc()
	# 场景面板：窄屏满宽 + 图表不强制 320px（scene_panel 内部处理）。
	if _scene_panel != null and _scene_panel.has_method("apply_narrow_layout"):
		_scene_panel.call("apply_narrow_layout", w)
	layout_panels()
	_narrow_w = w


## ABC 面板与场景面板同在右侧重叠（P2 旧问题）：两者同时可见时，
## 场景面板下移到 ABC 面板下方（顶 = ABC 底 + 12），底贴到场景栏上方；
## 只剩一个可见时恢复原位（顶 60、底 640 固定高；620→640：页脚
## 「返回总览」固定后滚动视口缩 44px，图表 240→180 补不回全部，
## 多给 20px 让教室/配电房内容不溢出，底仍比场景栏顶（约 652）高 12px）。
## 双开态底缘 -84→-76（16 图回归）：本轮字号 18px + 图表让内容变高，
## -84 时充电区“车辆 1”行正好被底缘从中间切开；多给 8px 后该行能完整
## 露出，底仍比场景栏顶（约 652）高 8px，不遮栏。底缘最终由
## scene_panel.snap_fold_to_row() 收到叶子行边界，不再正好切在行中间。
func layout_panels() -> void:
	if _scene_panel == null:
		return
	var both := abc_panel.visible and _scene_panel.visible
	if both:
		_scene_panel.offset_top = abc_panel.offset_bottom + 12.0
		_scene_panel.anchor_bottom = 1.0
		_scene_panel.offset_bottom = -76.0
	else:
		_scene_panel.offset_top = 60.0
		_scene_panel.anchor_bottom = 0.0
		_scene_panel.offset_bottom = 640.0
	if _scene_panel.has_method("snap_fold_to_row"):
		_scene_panel.call("snap_fold_to_row")

## 运行方式对照面板：偶尔打开的对照面板，一次进入（180ms 强 ease-out，
## scale 0.95 + opacity，origin 右缘）；内容表格不 stagger。
func _play_abc_enter() -> void:
	_abc_token += 1
	_abc_exit_token += 1
	var token := _abc_token
	if _abc_tween != null and _abc_tween.is_valid():
		_abc_tween.kill()
	await get_tree().process_frame
	await get_tree().process_frame
	if token != _abc_token or not is_inside_tree():
		return
	abc_panel.pivot_offset = Vector2(abc_panel.size.x, 0)
	if reduced_motion:
		abc_panel.modulate.a = 0.0
		abc_panel.scale = Vector2.ONE
		_abc_tween = abc_panel.create_tween()
		_abc_tween.tween_property(abc_panel, "modulate:a", 1.0, 0.20)
		return
	abc_panel.scale = Vector2(0.95, 0.95)
	abc_panel.modulate.a = 0.0
	_abc_tween = abc_panel.create_tween()
	# 入场带一点回弹（TRANS_BACK）：落点轻 overshoot 后归位，比纯 ease-out 更利落；
	# 幅度小（scale 只从 0.95 起），不显夸张。减弱动效分支不受影响。
	_abc_tween.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_abc_tween.tween_property(abc_panel, "scale", Vector2.ONE, 0.22)
	_abc_tween.parallel().tween_property(abc_panel, "modulate:a", 1.0, 0.22)

## 退出比进入快：120ms（进入的 67%），只淡出不缩放；中途再打开会杀掉退出 tween。
func _close_abc() -> void:
	if not abc_panel.visible:
		return
	_abc_exit_token += 1
	_abc_token += 1
	var token := _abc_exit_token
	if _abc_tween != null and _abc_tween.is_valid():
		_abc_tween.kill()
	if reduced_motion:
		abc_panel.visible = false
		layout_panels()
		return
	_abc_tween = abc_panel.create_tween()
	_abc_tween.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_abc_tween.tween_property(abc_panel, "modulate:a", 0.0, 0.12)
	_abc_tween.tween_callback(func() -> void:
		if token == _abc_exit_token:
			abc_panel.visible = false
			abc_panel.modulate.a = 1.0
			layout_panels()
	)

func setup(strat: Dictionary, wx_order: Array, wx_presets: Dictionary) -> void:
	strategies = strat
	weather_order = wx_order
	for k in wx_presets:
		weather_names[k] = wx_presets[k]["name"]
	_build_abc()

func set_weather_active(key: String) -> void:
	for k in _wx_buttons:
		var b: Button = _wx_buttons[k]
		b.button_pressed = (k == key)

func set_scene_active(key: String) -> void:
	for k in _scene_buttons:
		var b: Button = _scene_buttons[k]
		b.button_pressed = (k == key)

## 地下模式开关同步（main.gd 调用；set_pressed_no_signal，不再触发 toggled，避免回环）。
func set_underground_active(on: bool) -> void:
	if _under_btn != null:
		_under_btn.set_pressed_no_signal(on)

## 画质档位同步（main.gd 调用；select() 不触发 item_selected，避免回环）。
func set_quality_tier(tier: String) -> void:
	if _quality_btn == null:
		return
	var idx := _quality_tiers.find(tier)
	if idx >= 0:
		_quality_btn.select(idx)

func set_clock(hour: float, mode_text: String) -> void:
	clock_label.text = SimEngine.fmt_hour(hour)
	mode_chip.text = mode_text
	time_label.text = SimEngine.fmt_hour(hour)
	if absf(time_slider.value - hour * 4.0) > 0.6:
		time_slider.value = hour * 4.0

func set_playing(p: bool) -> void:
	playing = p
	play_button.text = "暂停仿真" if p else "开始仿真"

## 调速切档：更新高亮并通知 main；emit=false 时只同步 UI（初始化/回环防护）。
func set_speed(v: float, emit: bool = true) -> void:
	sim_speed = v
	for tier in _speed_buttons:
		(_speed_buttons[tier] as Button).set_pressed_no_signal(absf(float(tier) - v) < 0.001)
	if emit:
		speed_selected.emit(v)

func speed_button(v: float) -> Button:
	return _speed_buttons.get(v, null)

## 正文 18px（改版放大；UI/UX Pro Max 硬性线是 ≥16px，密集数据表也不例外）。
## 敏感数模糊化（展示用）：用电量（kWh）、费用（元）、碳（kg）、峰值（kW）
## 一律四舍五入到十位（如 1328.55→1,330、48.99→50）；底层 JSON 保持精确数，
## 自用率、保供时长、温度等非敏感量不模糊。_blur10 只用于显示，不参与计算。
## bold 只表示“本行是重点行”，不改颜色：之前 bold 分支无条件把颜色盖成 #0f172a，
## 导致 B 行的绿色名与保供列的语义色（绿/红）全是死代码，且 A 行因缺 backup_ok 字段被误标红。
## 语义色由调用方传入的 color 决定，bold 不再覆盖。
func _mk_label(text: String, bold: bool = false, color: Color = Color("#1e293b"), size: int = 18) -> Label:
	var l := Label.new()
	l.text = text
	if font != null:
		l.add_theme_font_override("font", font)
	l.add_theme_color_override("font_color", color)
	l.add_theme_font_size_override("font_size", size)
	return l

func _blur10(v: float) -> int:
	# 四舍五入到十位（展示用模糊化）：1328.55→1330、48.99→50、87.8→90。
	return int(round(v / 10.0)) * 10

func _str_thousands(n: int) -> String:
	# 千分位格式化（如 22000 → 22,000）
	var s := str(abs(n))
	var out := ""
	while s.length() > 3:
		out = "," + s.right(3) + out
		s = s.left(s.length() - 3)
	out = s + out
	return ("-" + out) if n < 0 else out

func _build_abc() -> void:
	# 立即释放旧格（不用 queue_free）：窄屏切换会同帧重建并读回字号，延迟释放会读到旧标签。
	for c in abc_grid.get_children():
		c.free()
	var s: Dictionary = strategies["strategies"]
	var annual: Dictionary = strategies["annual"]
	var fs := _abc_font_size
	var headers := ["运行方式", "外购\nkWh/日", "电费\n元/日", "碳\nkg/日", "峰值\nkW", "自用率", "保供"]
	for h in headers:
		abc_grid.add_child(_mk_label(h, true, Color("#0f172a"), fs))
	for key in ["base", "study"]:
		var st: Dictionary = s[key]
		# 本研究行名用深绿 #047857（白底约 5:1；之前 #059669 仅 3.77:1 未达 AA）
		var name_col := Color("#047857") if key == "study" else Color("#1e293b")
		abc_grid.add_child(_mk_label(String(st["name"]), key == "study", name_col, fs))
		# 展示模糊化：外购（kWh）、电费（元）、碳（kg）、峰值（kW）到十位；
		# 自用率、保供时长不模糊。底层 strategies.json 保持精确数。
		abc_grid.add_child(_mk_label(_str_thousands(_blur10(float(st["grid_kwh_day"]))), key == "study", Color("#1e293b"), fs))
		abc_grid.add_child(_mk_label(_str_thousands(_blur10(float(st["cost_yuan_day"]))), key == "study", Color("#1e293b"), fs))
		abc_grid.add_child(_mk_label(_str_thousands(_blur10(float(st["co2_kg_day"]))), key == "study", Color("#1e293b"), fs))
		abc_grid.add_child(_mk_label(str(_blur10(float(st["peak_kw"]))), key == "study", Color("#1e293b"), fs))
		abc_grid.add_child(_mk_label("%.1f%%" % float(st["self_use_pct"]), key == "study", Color("#1e293b"), fs))
		# 保供是否达标按保留线 4h 判定（现状 7.91h、本研究 4.40h 均达标）；
		# 之前按 backup_ok 字段判定，旧版缺字段时默认 false 曾被误标红。
		var ok := float(st["backup_h"]) >= 4.0
		var bk := "%.2fh 达标" % float(st["backup_h"]) if ok else "%.2fh 不达标" % float(st["backup_h"])
		abc_grid.add_child(_mk_label(bk, key == "study", Color("#047857") if ok else Color("#dc2626"), fs))
	var d: Dictionary = strategies["delta_vs_base"]
	# 注释只留核心数：派生量（kWh/元/kg/kW）到十位，年化与保供不模糊；
	# 循环成本 30.7 元/日属沉没成本，不冲减收益，49.02 元/日即净收益。
	# 年总量含光伏自用（30.7 万元 / 320.5 吨）；协同调度本身仍为
	# 年净收益 12,255 元（约 1.2 万元）、年减碳约 12.8 吨，必须分开写清，
	# 不能把光伏自用的量算到协同调度头上。保供达标已在表内，不重复写。
	abc_note.text = "日减外购 %s kWh、日省电费 %s 元、日减碳 %s kg、削峰 %s kW；净收益约 %s 元/日（循环成本为沉没成本）。含光伏自用：年省电费约 %.1f 万元、年减碳约 %.1f 吨；其中协同调度年净收益 %s 元（约 1.2 万元）、年减碳约 %.1f 吨。" % [
		_str_thousands(_blur10(-float(d["grid_kwh_day"]))), _str_thousands(_blur10(-float(d["cost_yuan_day"]))),
		_str_thousands(_blur10(-float(d["co2_kg_day"]))), _str_thousands(_blur10(-float(d["peak_kw"]))),
		_str_thousands(_blur10(float(d["net_yuan_day"]))),
		float(annual["total_with_pv_self_save_yuan_year"]) / 10000.0,
		float(annual["total_with_pv_self_save_co2_t"]),
		_str_thousands(int(annual["net_yuan_year"])), float(annual["save_co2_t"]),
	]
