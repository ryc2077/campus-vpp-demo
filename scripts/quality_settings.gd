extends RefCounted
## 画质四档（2026-12-07 性能线新增核显档）：高 / 均衡 / 流畅 / 核显，默认均衡。
## 核显档（Intel 核显启动自动进）：实时太阳阴影全关（只用烘焙光照打底）、
## MSAA 关、各向异性关、分辨率 0.5、雾关、草密度减半。画面糙一点，但核显
## 能打开、能操作、能看清楼和路。软件渲染器（macOS GL Compatibility 下的
## Apple Software Renderer）也自动进核显档，原因同上。
## 启动按显卡自动选档（Intel 核显→核显；认不出→均衡，绝不默认最高）；
## 选择持久化到 user://quality.cfg；?quality=high|balanced|smooth|igpu 可强制。
## 注意：均衡档保持 PSSM 4 分割 + 420m（verify phase 0 有锁死的太阳断言，
## 均衡档阴影距离绝不能改成 300m）；各向异性是 ProjectSettings，须在
## campus.build()（GLB 贴图创建）之前设置才生效，verify 只断言设置值本身。
## 不用 class_name（新文件进不了本地陈旧的 .godot 类缓存，headless 下会报
## 未声明；调用方一律 preload，见 ui_controller.gd 注释同款原因）。

const SAVE_PATH := "user://quality.cfg"

# 档位表：msaa（Viewport MSAA：0 关/1 2x/2 4x/3 8x）、aniso
#（ProjectSettings 各向异性：0 关/2 4x/3 8x/4 16x）、pssm
#（DirectionalLight3D：1 2 分割/2 4 分割）、shadow_dist（m）、scale（分辨率缩放）、
# shadows（太阳实时阴影开关）、fog（雾效开关）、grass_frac（草密度比例）。
const TIERS := {
	"high": {"msaa": 3, "aniso": 4, "pssm": 2, "shadow_dist": 420.0, "scale": 1.0, "label": "高画质", "shadows": true, "fog": true, "grass_frac": 1.0},
	"balanced": {"msaa": 2, "aniso": 3, "pssm": 2, "shadow_dist": 420.0, "scale": 1.0, "label": "均衡", "shadows": true, "fog": true, "grass_frac": 1.0},
	"smooth": {"msaa": 1, "aniso": 2, "pssm": 1, "shadow_dist": 200.0, "scale": 0.75, "label": "流畅", "shadows": true, "fog": true, "grass_frac": 1.0},
	"igpu": {"msaa": 0, "aniso": 0, "pssm": 1, "shadow_dist": 0.0, "scale": 0.5, "label": "核显", "shadows": false, "fog": false, "grass_frac": 0.5},
}
const ORDER := ["high", "balanced", "smooth", "igpu"]

static func tier_label(tier: String) -> String:
	return String(TIERS.get(tier, TIERS["balanced"]).get("label", "均衡"))

static func is_valid_tier(tier: String) -> bool:
	return TIERS.has(tier)

static func detect_tier() -> String:
	# Intel 核显→核显档；认不出（空串/未知）→均衡；独显也默认均衡，绝不默认最高。
	# 软件渲染器（macOS 上 GL Compatibility 走 Apple Software Renderer，
	# Apple Silicon 没有硬件 OpenGL 驱动）→核显档：软件光栅化 1300 万面
	# 极慢，核显档（无实时阴影、0.5 分辨率、草减半）是唯一能操作的档位。
	# 2026-12-08 Mac 卡死修复线：Godot 4.4 Forward+ 在 macOS 上死锁
	# （上游 #102812），Mac 版改走 GL Compatibility，必然软件渲染。
	var adapter := String(RenderingServer.get_video_adapter_name()).to_lower()
	if adapter.contains("intel"):
		return "igpu"
	if adapter.contains("software"):
		return "igpu"
	return "balanced"

static func load_saved_tier() -> String:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) != OK:
		return ""
	var t := String(cfg.get_value("quality", "tier", ""))
	return t if is_valid_tier(t) else ""

static func save_tier(tier: String) -> void:
	if not is_valid_tier(tier):
		return
	var cfg := ConfigFile.new()
	cfg.set_value("quality", "tier", tier)
	cfg.save(SAVE_PATH)

static func resolve_tier(url_params: Dictionary) -> String:
	# 优先级：?quality= 强制 > 已保存的选择 > 显卡自动检测。
	var forced := String(url_params.get("quality", "")).to_lower()
	if is_valid_tier(forced):
		return forced
	var saved := load_saved_tier()
	if saved != "":
		return saved
	return detect_tier()

static func apply_tier(viewport: Viewport, sun: DirectionalLight3D, tier: String) -> String:
	var t := tier if is_valid_tier(tier) else "balanced"
	var d: Dictionary = TIERS[t]
	viewport.msaa_3d = int(d["msaa"])
	ProjectSettings.set_setting("rendering/textures/default_filters/anisotropic_filtering_level", int(d["aniso"]))
	sun.shadow_enabled = bool(d.get("shadows", true))
	sun.directional_shadow_mode = int(d["pssm"])
	sun.directional_shadow_max_distance = float(d["shadow_dist"])
	viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	viewport.scaling_3d_scale = float(d["scale"])
	return t

## build 之后才能调的：草密度（MultiMesh 在 campus.build 里才建好）、雾效
##（weather.setup 会把雾开关重新打开，所以必须在它之后调；天气切换只改
## fog_density、不动 fog_enabled，关了就一直关着，切回别的档再打开）。
static func apply_scene_tier(tier: String, grass_mmi: MultiMeshInstance3D, env: Environment) -> void:
	var t := tier if is_valid_tier(tier) else "balanced"
	var d: Dictionary = TIERS[t]
	if grass_mmi != null and grass_mmi.multimesh != null:
		var frac := float(d.get("grass_frac", 1.0))
		if frac >= 1.0:
			grass_mmi.multimesh.visible_instance_count = -1
		else:
			grass_mmi.multimesh.visible_instance_count = int(grass_mmi.multimesh.instance_count * frac)
	if env != null:
		env.fog_enabled = bool(d.get("fog", true))
