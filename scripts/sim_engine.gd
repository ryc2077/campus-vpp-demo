class_name SimEngine
extends RefCounted
## 96 点（15 分钟一步）能量平衡仿真引擎。
## 移植自原 Three.js Demo buildPlan()：负荷形状、价格时段、碳因子曲线、
## 储能充放电规则与保留线约束保持一致；电价改用 bill.json 的居民峰谷电价
## （峰 0.5583 / 谷 0.3583，无平段），碳因子 0.5827。
## 光伏曲线（2026-12-05 修法）：直接用 96 点 CSV「光伏(kW)」列（1129 第三轮包），
## 晴天总量 3399.9 kWh、峰值 495.5 kW（12:15）。旧版 800kWp 正弦曲线积分
## 6080 kWh，与报告约 3400 对不上，已废弃。五档天气只乘 pv_factor 缩放
## （晴 1.00 / 多云 0.75 / 阴 0.45 / 雨 0.30 / 暴雨 0.15），不另造系数。
## 规则（1129 第三轮包，与报告一致）：
##  - 初始 SOC 即保留线 0.5561（119.57 kWh），SOC 区间 0.5561–1.0；
##  - 不谷充：日常放电只在充电能全部由午间光伏富余承担时进行，
##    放电须等到当日出现过光伏富余充电之后（CSV：充电 11:45–12:45，
##    放电 18:00–20:30；上午峰段不放电）；
##  - 碳排按年均因子 0.5827 折算总量；逐时碳因子仅用于判断充放电时段优劣，
##    不用于总量计算。
## 注意：两种运行方式对照表的展示值以 strategies.json 的权威文件值为准，
## 本引擎的实时曲线是日内形状演示，不冒充实测曲线。

const N := 96
const DT := 0.25
## 96 点光伏实测列（kW，15 分钟一步，00:00 起；来源：仿真模型_96点典型日数据.csv，1129 第三轮包）。
## 晴天总量 3399.9 kWh、峰值 495.5 kW（12:15）；五档天气只乘 pv_factor 缩放。
const PV_96: Array[float] = [
	0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0,
	0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 2.1,
	8.0, 17.3, 29.8, 45.2, 63.4, 84.0, 106.7, 131.3, 157.3, 184.5, 212.4, 240.8,
	269.2, 297.3, 324.7, 351.1, 376.1, 399.4, 420.8, 439.8, 456.4, 470.2, 481.2, 489.1,
	493.9, 495.5, 493.9, 489.1, 481.2, 470.2, 456.4, 439.8, 420.8, 399.4, 376.1, 351.1,
	324.7, 297.3, 269.2, 240.8, 212.4, 184.5, 157.3, 131.3, 106.7, 84.0, 63.4, 45.2,
	29.8, 17.3, 8.0, 2.1, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0,
	0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0
]

var params: Dictionary = {}
var wx: Dictionary = {}
var plan: Dictionary = {}

static func gauss(x: float, mu: float, sig: float) -> float:
	var d: float = (x - mu) / sig
	return exp(-0.5 * d * d)

func sun_shape(h: float) -> float:
	if h > wx["rise"] and h < wx["set"]:
		return sin(PI * (h - wx["rise"]) / (wx["set"] - wx["rise"]))
	return 0.0

## 江苏居民峰谷：峰 8:00—21:00、谷 21:00—次日 8:00，无平段（苏价工〔2006〕223号）。
func price_at(h: float) -> Dictionary:
	if h >= 8.0 and h < 21.0:
		return {"p": params["price_peak"], "name": "峰段"}
	return {"p": params["price_valley"], "name": "谷段"}

func cf_at(h: float) -> float:
	var f: float = 1.18 - 0.55 * gauss(h, 12.5, 3.2) + 0.22 * gauss(h, 2.5, 3.0) + 0.10 * gauss(h, 20.0, 2.6)
	return params["cf_avg"] * clampf(f, 0.45, 1.45)

func load_shape(h: float) -> float:
	return 0.30 + 0.16 * gauss(h, 7.8, 1.0) + 0.52 * gauss(h, 10.8, 2.3) + 0.60 * gauss(h, 15.0, 2.6) + 0.34 * gauss(h, 19.6, 1.7)

func shape_max() -> float:
	var m := 0.0
	var h := 0.0
	while h < 24.0:
		m = maxf(m, load_shape(h))
		h += 0.25
	return m

func build(p: Dictionary, weather: Dictionary) -> Dictionary:
	params = p
	wx = weather
	var cap_line := 3000.0 # 实测：4 台主变合计 3000kVA
	var floor_soc: float = params["reserve_pct"] # 保留线 SOC 下限，0.5561；SOC 区间 = 保留线–1.0
	var soc_max := 1.0
	var eff := 0.92
	var load: Array[float] = []
	var pv: Array[float] = []
	var price: Array[float] = []
	var cf: Array[float] = []
	var smax := shape_max()
	var day_f: Dictionary = {"load": 1.0, "pv": 1.0}
	var i := 0
	while i < N:
		var h: float = i * DT
		var base: float = params["load_pk"] * day_f["load"] * float(wx["load_factor"]) * load_shape(h) / smax
		var ev_kw: float = 130.0 * params["ev_rate"] * 2.2 * (gauss(h, 9.0, 1.3) + 0.6 * gauss(h, 13.5, 1.6))
		load.append(base + ev_kw)
		# 光伏直接取 96 点实测列 × 天气系数（晴天总量 3399.9 kWh、峰值 495.5 kW）。
		pv.append(PV_96[i] * float(wx["pv_factor"]))
		price.append(price_at(h)["p"])
		cf.append(cf_at(h))
		i += 1
	var ac_flex: float = clampf((params["ac_set"] - 25.5) * 0.09, 0.0, 0.16) * 0.38
	var grid: Array[float] = []
	var batt: Array[float] = []
	var soc_a: Array[float] = []
	var ev_dis: Array[float] = []
	var curt: Array[float] = []
	var soc := floor_soc # 初始 SOC 即保留线 0.5561（报告值；旧版 0.90 已废弃）
	var pv_charged := false # 当日是否出现过光伏富余充电（放电的条件触发）
	i = 0
	while i < N:
		var h: float = i * DT
		var pr: Dictionary = price_at(h)
		var is_peak: bool = pr["name"] == "峰段"
		var is_valley: bool = pr["name"] == "谷段"
		var L: float = load[i]
		var PV: float = pv[i]
		var b := 0.0
		var evd := 0.0
		var g := 0.0
		var ct := 0.0
		var eff_load := L
		if is_peak:
			eff_load = L * (1.0 - ac_flex)
		var net: float = eff_load - PV
		if is_peak and h >= 8.0 and h < 17.0:
			evd = minf(90.0 * params["ev_rate"] * 2.0, maxf(0.0, net) * 0.35)
		if net < 0.0:
			var chg := minf(minf(params["pow"], -net), maxf(0.0, soc_max - soc) * params["cap"] / eff / DT)
			soc += chg * eff * DT / params["cap"]
			b = -chg
			ct = -net - chg
			g = 0.0
			if chg > 0.0:
				pv_charged = true # 午间光伏富余充电：当日放电的条件触发
		elif is_valley:
			# 不谷充（报告规则）：谷段只从电网购电，电池不动；
			# 旧版谷段充电分支已删除（曾在谷段充到 0.90，与报告不符）。
			g = net
		elif is_peak and h >= 18.0 and pv_charged:
			# 放电只在晚峰 18:00 之后、且当日已出现过光伏富余充电（CSV：放电 18:00–20:30）。
			# 午后净负荷低时不放电：报告 15:00 净负荷仅 13.2 kW、16:00 125.5、16:45 196.5，
			# 旧逻辑一到峰段就放，15:00–16:45 把电放光、18:00 已回保留线（batt=0）。
			# 晚峰净负荷 18:00 284.3、19:00 335.0（峰值）、20:30 287.3，才是放电窗口；
			# Demo 以 100kW 满功率放，87.8 kWh 约 53 分钟放完（18:00–18:45），落在窗口内。
			# 上午峰段 pv_charged 仍为 false，不放电（旧版 08:00 即放电的窗口已废弃）。
			# （旧分支里的线路限值 net+evd > cap_line*0.92 已删：净负荷峰值仅约 350 kW，
			# 远不到 2760 kW，该分支永不触发。）
			var dis := minf(minf(params["pow"], maxf(0.0, soc - floor_soc) * params["cap"] * eff / DT), maxf(0.0, net - evd))
			soc -= dis * DT / (params["cap"] * eff)
			b = dis
			g = maxf(0.0, net - dis - evd)
		else:
			g = maxf(0.0, net - evd)
		soc = clampf(soc, floor_soc, 1.0)
		grid.append(g)
		batt.append(b)
		soc_a.append(soc)
		ev_dis.append(evd)
		curt.append(maxf(0.0, ct))
		i += 1
	var cost := 0.0
	var cost_b := 0.0
	var co2 := 0.0
	var co2_b := 0.0
	var peak := 0.0
	var peak_b := 0.0
	var pv_gen := 0.0
	var thr := 0.0
	var curt_sum := 0.0
	i = 0
	while i < N:
		var g_b: float = maxf(0.0, load[i] - pv[i])
		cost += grid[i] * DT * price[i]
		cost_b += g_b * DT * price[i]
		# 碳排按年均因子 0.5827 折算总量（报告口径）；逐时碳因子 cf[i]
		# 仅用于判断充放电时段优劣，不参与总量累积（旧版逐时累积已废弃）。
		co2 += grid[i] * DT * params["cf_avg"]
		co2_b += g_b * DT * params["cf_avg"]
		peak = maxf(peak, grid[i])
		peak_b = maxf(peak_b, g_b)
		pv_gen += pv[i] * DT
		curt_sum += curt[i]
		if batt[i] > 0.0:
			thr += batt[i] * DT
		i += 1
	var self_use: float = clampf((pv_gen - curt_sum * DT) / pv_gen, 0.0, 1.0) if pv_gen > 0.0 else 0.0
	plan = {
		"load": load, "pv": pv, "price": price, "cf": cf,
		"grid": grid, "batt": batt, "soc": soc_a, "ev_dis": ev_dis, "curt": curt,
		"cost": cost, "cost_b": cost_b, "co2": co2, "co2_b": co2_b,
		"peak": peak, "peak_b": peak_b, "cap_line": cap_line,
		"pv_gen": pv_gen, "self_use": self_use, "curt_kwh": curt_sum * DT,
		"cycles": thr / params["cap"] if params["cap"] > 0.0 else 0.0,
		"floor_soc": floor_soc,
	}
	return plan

## 当前时刻（小时，0-24）的仿真状态，供 3D 与面板读取。
func state_at(hour: float) -> Dictionary:
	if plan.is_empty():
		return {"soc": 0.5561, "pv": 0.0, "load": 0.0, "grid": 0.0, "batt": 0.0, "ev": 0.0, "hour": hour, "price": 0.0, "cf": 0.0}
	var idx := clampi(int(hour / DT), 0, N - 1)
	return {
		"soc": plan["soc"][idx], "pv": plan["pv"][idx], "load": plan["load"][idx],
		"grid": plan["grid"][idx], "batt": plan["batt"][idx], "ev": plan["ev_dis"][idx],
		"hour": hour, "price": plan["price"][idx], "cf": plan["cf"][idx],
	}

static func fmt_hour(h: float) -> String:
	var hh := int(h)
	var mm := int(round((h - hh) * 60.0))
	if mm == 60:
		hh += 1
		mm = 0
	return "%02d:%02d" % [hh, mm]
