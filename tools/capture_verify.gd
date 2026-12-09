extends SceneTree
## 验证探针（教室修复线）：在 capture.gd 基础上加两种模式。
## 用法（xvfb-run，不加 --headless）：
##   xvfb-run -a godot --resolution 640x360 --path . -s tools/capture_verify.gd -- <out.png> [wait_frames] [scene] [mode]
##   mode: static（默认，进场截图）/ play（进场后开仿真再截图，验图表渐进绘制）/ extreme（进场后把相机推到极限下角再截图，验穿模钳制）
## 注意：llvmpipe 下每帧约 1–4 秒，hour += delta*0.5，play 模式开仿真后每小时
## 推进很快，wait_frames 别给太大，否则图表直接画满。

var _out := "/tmp/verify.png"
var _wait_frames := 60
var _scene := "classroom"
var _mode := "static"
var _frames := 0
var _main: Node = null
var _switched := false
var _acted := false


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_out = String(args[0])
	if args.size() > 1:
		_wait_frames = int(args[1])
	if args.size() > 2:
		_scene = String(args[2])
	if args.size() > 3:
		_mode = String(args[3])
	var packed := load("res://scenes/main.tscn") as PackedScene
	_main = packed.instantiate()
	root.add_child(_main)
	print("VERIFY: scene=", _scene, " mode=", _mode, " wait_frames=", _wait_frames, " out=", _out)


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames % 5 == 0:
		print("VERIFY: frame=", _frames, " t=", Time.get_ticks_msec() / 1000.0, "s")
	if not _switched and _scene != "overview" and _frames >= 10:
		_switched = true
		if _main.has_method("enter_scene"):
			_main.call("enter_scene", _scene)
	if not _acted and _frames >= 30:
		_acted = true
		if _mode == "play":
			_main.set("playing", true)
			print("VERIFY: playing=true hour=", _main.get("hour"))
		elif _mode == "extreme":
			var rig: Node = _main.get("rig")
			if rig != null:
				rig.set("el", -0.5)
				rig.set("dist", 30.0)
				rig.set("target", Vector3(-16, 0.5, -86.1))
				print("VERIFY: extreme set el=-0.5 dist=30 target=(-16,0.5,-86.1) limits_armed=", rig.call("is_limits_armed"))
		elif _mode == "large":
			var pnl: Node = _main.get("panel")
			if pnl != null:
				pnl.call("set_chart_large", true)
				print("VERIFY: set_chart_large(true)")
		elif _mode == "collapsed":
			var pnl2: Node = _main.get("panel")
			if pnl2 != null:
				pnl2.call("set_chart_collapsed", true)
				print("VERIFY: set_chart_collapsed(true)")
	if _frames >= _wait_frames:
		if _mode == "play" or _mode == "extreme":
			print("VERIFY: at capture hour=", _main.get("hour"), " playing=", _main.get("playing"))
			var rig2: Node = _main.get("rig")
			if rig2 != null:
				print("VERIFY: rig el=", rig2.get("el"), " dist=", rig2.get("dist"), " target=", rig2.get("target"))
		# 注意：不在 _process 里 await（挂起后函数返回的 FunctionState 转 bool
		# 为真，主循环会当作退出信号、静默退出，见 probe_pixel_legs.gd R2-T37
		# 实测——capture.gd 的 await 就是这么静默退出的）。直接取上一帧已
		# 渲染好的根视口纹理同步截图。
		var tex := root.get_texture()
		if tex == null:
			print("VERIFY-FAIL: root texture is null")
			quit(1)
			return true
		var img := tex.get_image()
		if img == null:
			print("VERIFY-FAIL: get_image returned null")
			quit(1)
			return true
		var err := img.save_png(_out)
		if err != OK:
			print("VERIFY-FAIL: save_png err=", err)
			quit(1)
			return true
		print("VERIFIED: ", _out, " size=", img.get_size())
		quit(0)
		return true
	return false
