class_name ScenePanel
extends PanelContainer
## 场景面板：只留图表与实时数据行，不写介绍文字段落（用户要求）。
## （UITokens 用 preload：见 ui_controller.gd 注释。）

const UITokens = preload("res://scripts/ui_tokens.gd")
## 内容：标题、附加控件（教室策略下拉 / 储能外壳开关）、实时数据行、
## SOC/负载条、曲线图、返回按钮。窄屏默认收起只留标题与返回。

signal strategy_changed(value: String)
signal shell_toggled(open: bool)
signal back_pressed
signal minimize_toggled(minimized: bool)

## 去 AI 味：面板只在偶尔出现的转场做一次进入动效（180ms 强 ease-out，
## scale 0.95 + opacity，origin 在右缘触发点）；内容行不 stagger（一个容器一次进入，
## 面板自己动，内容已经在里面 —— choreograph）。中途切场景时旧 tween 杀掉、从当前值重定向。
## 按压反馈改用临界阻尼弹簧（PressSpringSet，ω≈31.6，无超调），见 spring.gd。
var reduced_motion := false
var font: Font # 中文字体：main.gd 启动时赋；build()/set_live() 新建的控件创建时直接挂上
var _enter_tween: Tween
var _enter_token := 0
var _springs := PressSpringSet.new()

var title_label: Label
var extra_box: HBoxContainer
var live_box: VBoxContainer
var chart: Charts
var min_btn: Button
var _back_btn: Button # 返回按钮：信息卡时改文案为“关闭”，build() 时恢复“返回总览”
var _minimized := false
var _chart_bar: HBoxContainer
var _zoom_btn: Button
var _collapse_btn: Button
var _chart_large := false
var _chart_collapsed := false
var _cls_sel: OptionButton
var _shell_btn: Button # 储能外壳开关按钮：进场自动开壳时 main.gd 靠它同步文案

func _ready() -> void:
	custom_minimum_size = Vector2(370, 0)
	title_label = $SPMain/SPScroll/VBox/SPTitleRow/SPTitle
	extra_box = $SPMain/SPScroll/VBox/SPExtra
	live_box = $SPMain/SPScroll/VBox/SPLive
	chart = $SPMain/SPScroll/VBox/SPChart
	min_btn = $SPMain/SPScroll/VBox/SPTitleRow/SPMinBtn
	_back_btn = $SPMain/SPBack
	# 面板按钮与顶栏按钮共用 UITokens 一套 token（P2-4），不再用默认主题样式。
	UITokens.style_solid_button(min_btn)
	UITokens.style_solid_button($SPMain/SPBack)
	min_btn.pressed.connect(_on_min_pressed)
	$SPMain/SPBack.pressed.connect(func() -> void: back_pressed.emit())
	_springs.attach(min_btn)
	_springs.attach($SPMain/SPBack)
	# 图表操作条（SPChartBar）：放大/缩小、收起/展开。窄屏下放大不可用。
	_chart_bar = $SPMain/SPScroll/VBox/SPChartBar
	_zoom_btn = $SPMain/SPScroll/VBox/SPChartBar/SPChartZoomBtn
	_collapse_btn = $SPMain/SPScroll/VBox/SPChartBar/SPChartCollapseBtn
	UITokens.style_solid_button(_zoom_btn)
	UITokens.style_solid_button(_collapse_btn)
	_zoom_btn.pressed.connect(func() -> void: set_chart_large(not _chart_large))
	_collapse_btn.pressed.connect(func() -> void: set_chart_collapsed(not _chart_collapsed))
	_springs.attach(_zoom_btn)
	_springs.attach(_collapse_btn)
	# 附加控件里的按钮（储能外壳开关）也在 build() 里挂弹簧，见 build() 末尾

func _process(delta: float) -> void:
	_springs.tick(delta)

## 图表尺寸三态：正常（面板 400px 宽、图表 360×180）/ 放大（面板 688px 宽、
## 图表 640×360）/ 收起（图表隐藏，只留操作条）。窄屏（<672px）强制回正常
## 尺寸、放大按钮不可用。高取 180/360：放大态 X 轴标签须留在滚动视口内
## （640×400 时标签被面板底边切掉约一半，B3）；正常态 180 配合面板底
## 620→640，让教室/配电房内容不溢出、储能/充电少滚。
func _apply_chart_size() -> void:
	var narrow := false
	if is_inside_tree():
		narrow = get_viewport().get_visible_rect().size.x < 672.0
	if narrow:
		_chart_large = false
		if _zoom_btn != null:
			_zoom_btn.disabled = true
			_zoom_btn.text = "放大图表"
		return
	if _zoom_btn != null:
		_zoom_btn.disabled = false
		_zoom_btn.text = "缩小图表" if _chart_large else "放大图表"
	if _collapse_btn != null:
		_collapse_btn.text = "展开图表" if _chart_collapsed else "收起图表"
	if _chart_large:
		offset_left = -700.0
		custom_minimum_size = Vector2(660, 0)
		chart.custom_minimum_size = Vector2(640, 360)
	else:
		offset_left = -412.0
		custom_minimum_size = Vector2(370, 0)
		# 图表宽 360（不是 380）：面板布局宽 400，内容最小宽 = 图表宽 + 约 28px
		# 面板 chrome（边距+滚动条）；380 会把内容最小宽撑到 408、面板被迫
		# 408 宽（verify run 48352566854 的“16 双开”即此因）。高 180（原 240）。
		chart.custom_minimum_size = Vector2(360, 180)
	chart.visible = not _chart_collapsed and not _minimized

func set_chart_large(large: bool) -> void:
	if is_inside_tree() and get_viewport().get_visible_rect().size.x < 672.0:
		return # 窄屏不放大
	if large and _chart_collapsed:
		_chart_collapsed = false
	_chart_large = large
	_apply_chart_size()

## 验收巡检/verify 用：放大按钮与放大态（每个场景共用本面板，按钮恒在）。
func chart_zoom_button() -> Button:
	return _zoom_btn

func is_chart_large() -> bool:
	return _chart_large

func set_chart_collapsed(collapsed: bool) -> void:
	if collapsed and _chart_large:
		_chart_large = false # 收起时同时退出放大
	_chart_collapsed = collapsed
	_apply_chart_size()

func _play_enter() -> void:
	_enter_token += 1
	var token := _enter_token
	if _enter_tween != null and _enter_tween.is_valid():
		_enter_tween.kill()
	# 等一帧拿到布局后的尺寸，origin 定在右缘（面板从右缘生长，不从中心放大）
	await get_tree().process_frame
	await get_tree().process_frame
	if token != _enter_token or not is_inside_tree():
		return
	pivot_offset = Vector2(size.x, 0)
	if reduced_motion:
		modulate.a = 0.0
		scale = Vector2.ONE
		_enter_tween = create_tween()
		_enter_tween.tween_property(self, "modulate:a", 1.0, 0.20)
		return
	scale = Vector2(0.95, 0.95)
	modulate.a = 0.0
	_enter_tween = create_tween()
	# 入场带一点回弹（TRANS_BACK，见 ui_controller.gd ABC 面板同款）：
	# 落点轻 overshoot 后归位，比纯 ease-out 更利落；减弱动效分支不受影响。
	_enter_tween.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_enter_tween.tween_property(self, "scale", Vector2.ONE, 0.22)
	_enter_tween.parallel().tween_property(self, "modulate:a", 1.0, 0.22)

func build(title: String, extra_kind: String, shell_open: bool) -> void:
	title_label.text = title
	# 信息卡之后进场景：图表恢复、返回按钮文案恢复（show_info 藏了图表、改了文案）。
	chart.visible = not _minimized and not _chart_collapsed
	if _chart_bar != null:
		_chart_bar.visible = not _minimized
	if _back_btn != null:
		_back_btn.text = "返回总览"
	# 双开溢出修补（run 45297927902 的 16 图）：内容包进 SPScroll 后，换场景
	# 回到顶部；set_live() 每 400ms 重建行，不在这里复位，免得用户滚不动。
	($SPMain/SPScroll as ScrollContainer).scroll_vertical = 0
	_play_enter()
	for c in extra_box.get_children():
		c.queue_free()
	_cls_sel = null
	_shell_btn = null
	if extra_kind == "classroom":
		var lab := Label.new()
		lab.text = "演示策略"
		if font != null:
			lab.add_theme_font_override("font", font)
		lab.add_theme_color_override("font_color", Color("#1e293b"))
		lab.add_theme_font_size_override("font_size", 18)
		extra_box.add_child(lab)
		var sel := OptionButton.new()
		if font != null:
			sel.add_theme_font_override("font", font)
		UITokens.style_option_button(sel)
		sel.custom_minimum_size = Vector2(0, 44)
		sel.add_item("预冷 + 峰段间歇", 0)
		sel.add_item("恒温 26 ℃", 1)
		sel.add_item("拉闸无节制（现状）", 2)
		sel.selected = 0
		sel.item_selected.connect(func(idx: int) -> void:
			strategy_changed.emit(["opt", "const", "gate"][idx])
		)
		extra_box.add_child(sel)
		_cls_sel = sel
	elif extra_kind == "storage":
		var btn := Button.new()
		btn.text = "外壳半透明：" + ("开" if shell_open else "关")
		if font != null:
			btn.add_theme_font_override("font", font)
		UITokens.style_solid_button(btn)
		btn.toggle_mode = true
		btn.button_pressed = shell_open
		btn.toggled.connect(func(on: bool) -> void:
			btn.text = "外壳半透明：" + ("开" if on else "关")
			shell_toggled.emit(on)
		)
		extra_box.add_child(btn)
		_shell_btn = btn
		_springs.attach(btn)
		btn.custom_minimum_size = Vector2(0, 44)

## 线路信息卡（2026-12-06 恢复线）：复用本面板，标题 + 实时数据行，
## 图表藏起、返回按钮改“关闭”。main.gd 的 back_pressed 收到后只关卡、不退场景。
func show_info(title: String, rows: Array) -> void:
	title_label.text = title
	($SPMain/SPScroll as ScrollContainer).scroll_vertical = 0
	_play_enter()
	for c in extra_box.get_children():
		c.queue_free()
	_cls_sel = null
	_shell_btn = null
	if _minimized:
		set_minimized(false)
	set_live(rows)
	set_chart_large(false) # 信息卡退出放大态，图表仍按卡片规则隐藏
	chart.visible = false
	if _back_btn != null:
		_back_btn.text = "关闭"
	visible = true

## 进场自动开壳时同步开关文案（build() 是进场前按旧 shell_open 建的，
## 不调这里文案会一直滞后）。用 set_pressed_no_signal，不再触发 toggled，
## 避免与 main.gd 的 shell_toggled 处理重复调用 set_shell_translucent。
func set_shell_open(open: bool) -> void:
	if _shell_btn == null:
		return
	_shell_btn.set_pressed_no_signal(open)
	_shell_btn.text = "外壳半透明：" + ("开" if open else "关")

func set_strategy_sel(value: String) -> void:
	if _cls_sel != null:
		_cls_sel.selected = ["opt", "const", "gate"].find(value)

func set_live(rows: Array, bars: Array = []) -> void:
	for c in live_box.get_children():
		c.queue_free()
	for r in rows:
		var h := HBoxContainer.new()
		var k := Label.new()
		k.text = String(r[0])
		if font != null:
			k.add_theme_font_override("font", font)
		k.add_theme_color_override("font_color", Color("#475569"))
		k.add_theme_font_size_override("font_size", 18)
		var v := Label.new()
		v.text = String(r[1])
		if font != null:
			v.add_theme_font_override("font", font)
		# P0：数值列必须显式深色——Godot 默认 Label 是白色，白底面板上完全不可读
		v.add_theme_color_override("font_color", Color("#1e293b"))
		v.add_theme_font_size_override("font_size", 18)
		v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		# 面板定宽 400px：长数值（如“条件触发：午间光伏富余才放电”）
		# 不换行会把面板撑大、右缘出屏（Actions 截图实测）。允许换行，宁可多一行。
		v.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		h.add_child(k)
		h.add_child(v)
		# 面板右缘垫 8px：值列右对齐时末字贴滚动条/面板右缘（配电房
		# 「运行模式」行与滚动条只剩约 3px），留白后不再贴边。
		var _sp := Control.new()
		_sp.custom_minimum_size = Vector2(8, 0)
		h.add_child(_sp)
		live_box.add_child(h)
	for b in bars:
		var bar := ProgressBar.new()
		bar.min_value = 0
		bar.max_value = 100
		bar.value = float(b["pct"])
		bar.show_percentage = false
		bar.custom_minimum_size = Vector2(0, 10)
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(b["color"])
		sb.corner_radius_top_left = 5
		sb.corner_radius_top_right = 5
		sb.corner_radius_bottom_left = 5
		sb.corner_radius_bottom_right = 5
		bar.add_theme_stylebox_override("fill", sb)
		var bg := StyleBoxFlat.new()
		bg.bg_color = Color("#e2e8f0")
		bg.corner_radius_top_left = 5
		bg.corner_radius_top_right = 5
		bg.corner_radius_bottom_left = 5
		bg.corner_radius_bottom_right = 5
		bar.add_theme_stylebox_override("background", bg)
		live_box.add_child(bar)
		if b.has("resv_pct"):
			var resv := Label.new()
			resv.text = "应急保留线 %.2f%% · %s kWh" % [float(b["resv_pct"]), str(b.get("resv_kwh", ""))]
			if font != null:
				resv.add_theme_font_override("font", font)
			resv.add_theme_color_override("font_color", Color("#dc2626"))
			resv.add_theme_font_size_override("font_size", 18)
			resv.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			live_box.add_child(resv)

func set_minimized(m: bool) -> void:
	_minimized = m
	live_box.visible = not m
	chart.visible = not m and not _chart_collapsed
	if _chart_bar != null:
		_chart_bar.visible = not m
	extra_box.visible = not m
	min_btn.text = "展开详情" if m else "收起详情"
	minimize_toggled.emit(m)

var _snap_token := 0

## 双开态折叠口对齐（16 图回归）：ABC 打开时场景面板只有顶到 ABC 底边之下、
## 底贴场景栏上方的约 190px 高，内容（本轮字号 18px + 图表）远超可见高；
## ScrollContainer 会把正好落在底缘的一行从中间切开（充电区“车辆 1”行
## 只剩上半截）。布局稳定后量实际 rect，把面板底收到恰好容纳最后一个
## 完整叶子行的位置（只收不放；内容已全部可见、或连标题行都放不下时不动）。
## 由 ui_controller.layout_panels() 触发（ABC 开关 / 尺寸变化 / 进场景）。
func snap_fold_to_row() -> void:
	_snap_token += 1
	_snap_fold_deferred(_snap_token)

func _snap_fold_deferred(token: int) -> void:
	await get_tree().create_timer(0.35).timeout
	if token != _snap_token or not is_inside_tree():
		return
	_apply_fold_snap()

## 同步核心（verify 直接调）：量实际 rect，把面板底收到恰好容纳最后一个
## 完整叶子行的位置。返回收底后的 scroll 可见高（未收底返回 -1）。
func _apply_fold_snap() -> float:
	if anchor_bottom < 0.5 or not visible:
		return -1.0 # 非双开态（单面板底固定 640），不动
	var scroll := $SPMain/SPScroll as ScrollContainer
	var vbox := $SPMain/SPScroll/VBox as VBoxContainer
	if scroll == null or vbox == null:
		return -1.0
	scroll.scroll_vertical = 0
	var vis_h := scroll.size.y
	if vis_h <= 0.0:
		return -1.0
	# 叶子行（顶层子项；SPLive 展开成它的行/条/红字），按 VBox 内容坐标取底边。
	# position/size 是布局后的实际值，不受入场 scale tween 影响。
	var bottoms: Array[float] = []
	for c in vbox.get_children():
		var cc := c as Control
		if cc == null or not cc.visible or cc.size.y <= 0.0:
			continue
		if cc == live_box:
			for r in live_box.get_children():
				var rr := r as Control
				if rr != null and rr.visible and rr.size.y > 0.0:
					bottoms.append(cc.position.y + rr.position.y + rr.size.y)
		else:
			bottoms.append(cc.position.y + cc.size.y)
	if bottoms.is_empty():
		return -1.0
	var prefix := -1.0
	for b in bottoms:
		if b <= vis_h + 0.5:
			prefix = b
		else:
			break
	if prefix < 0.0:
		return -1.0 # 连标题行都放不下，不动
	if prefix >= bottoms[bottoms.size() - 1] - 0.5:
		return -1.0 # 内容已全部可见，不动
	var chrome := size.y - scroll.size.y
	var new_h := prefix + chrome
	if new_h < 80.0 or new_h >= size.y - 0.5:
		return -1.0
	anchor_bottom = 0.0
	offset_bottom = offset_top + new_h
	return prefix


## 窄屏（P2-1）：面板满宽（左右各留 12px），图表取消 360px 强制最小宽，
## 跟着面板宽走；最小宽 370px → 280px。
func apply_narrow_layout(w: float) -> void:
	if w < 672.0:
		offset_left = -(w - 24.0)
		custom_minimum_size = Vector2(280, 0)
		chart.custom_minimum_size = Vector2(0, 200)
		# 窄屏强制回正常尺寸、放大按钮不可用（_apply_chart_size 兜底）。
		_chart_large = false
		if _zoom_btn != null:
			_zoom_btn.disabled = true
			_zoom_btn.text = "放大图表"
	else:
		_apply_chart_size()

func _on_min_pressed() -> void:
	set_minimized(not _minimized)
