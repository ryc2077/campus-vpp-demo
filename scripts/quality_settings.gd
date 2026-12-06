extends RefCounted
## 三档画质（2026-12-06 瘦身线）：高 / 均衡 / 流畅，默认均衡。
## 启动按显卡自动选档（Intel 核显→流畅，认不出→均衡，绝不默认最高）；
## 选择持久化到 user://quality.cfg；?quality=high|balanced|smooth 可强制。
## 注意：均衡档保持 PSSM 4 分割 + 420m（verify phase 0 有锁死的太阳断言，
## 均衡档阴影距离绝不能改成 300m）；各向异性是 ProjectSettings，须在
## campus.build()（GLB 贴图创建）之前设置才生效，verify 只断言设置值本身。
## 不用 class_name（新文件进不了本地陈旧的 .godot 类缓存，headless 下会报
## 未声明；调用方一律 preload，见 ui_controller.gd 注释同款原因）。

const SAVE_PATH := "user://quality.cfg"

# 档位表：msaa（Viewport MSAA：0 关/1 2x/2 4x/3 8x）、aniso
#（ProjectSettings 各向异性：2 4x/3 8x/4 16x）、pssm
#（DirectionalLight3D：1 2 分割/2 4 分割）、shadow_dist（m）、scale（分辨率缩放）。
const TIERS := {
	"high": {"msaa": 3, "aniso": 4, "pssm": 2, "shadow_dist": 420.0, "scale": 1.0, "label": "高画质"},
	"balanced": {"msaa": 2, "aniso": 3, "pssm": 2, "shadow_dist": 420.0, "scale": 1.0, "label": "均衡"},
	"smooth": {"msaa": 1, "aniso": 2, "pssm": 1, "shadow_dist": 200.0, "scale": 0.75, "label": "流畅"},
}
const ORDER := ["high", "balanced", "smooth"]

static func tier_label(tier: String) -> String:
	return String(TIERS.get(tier, TIERS["balanced"]).get("label", "均衡"))

static func is_valid_tier(tier: String) -> bool:
	return TIERS.has(tier)

static func detect_tier() -> String:
	# Intel 核显→流畅；认不出（空串/未知）→均衡；独显也默认均衡，绝不默认最高。
	var adapter := String(RenderingServer.get_video_adapter_name()).to_lower()
	if adapter.contains("intel"):
		return "smooth"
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
	sun.directional_shadow_mode = int(d["pssm"])
	sun.directional_shadow_max_distance = float(d["shadow_dist"])
	viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	viewport.scaling_3d_scale = float(d["scale"])
	return t
