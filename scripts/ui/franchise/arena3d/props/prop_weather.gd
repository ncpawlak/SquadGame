class_name PropWeather
extends RefCounted
## Gives any imported material the arena's wet / snow look by swapping it for a ShaderMaterial on
## prop_weather.gdshader that keeps its albedo (colour, texture) and roughness / metallic. Same snow and wet
## values as Arena3D's own prop material, so rain and snow behave exactly as for the procedural props.

const SHADER := preload("res://scripts/ui/franchise/arena3d/props/prop_weather.gdshader")


## `src` may be null (vertex-colour mesh), a BaseMaterial3D, or an existing ShaderMaterial (returned untouched:
## the artist owns its look). `ctx`: noise_tex, snow, wet, tint (bool), grime (float).
static func convert(src: Material, ctx: Dictionary) -> Material:
	if src is ShaderMaterial:
		return src
	var m := ShaderMaterial.new()
	m.shader = SHADER
	m.set_shader_parameter("noise_tex", ctx["noise_tex"])
	m.set_shader_parameter("snow", ctx["snow"])
	m.set_shader_parameter("wet", ctx["wet"])
	m.set_shader_parameter("grime", ctx.get("grime", 1.0))
	m.set_shader_parameter("tint_amount", 1.0 if ctx.get("tint", false) else 0.0)
	if src is BaseMaterial3D:
		var b := src as BaseMaterial3D
		m.set_shader_parameter("albedo_color", b.albedo_color)
		if b.albedo_texture != null:
			m.set_shader_parameter("albedo_tex", b.albedo_texture)
			m.set_shader_parameter("use_tex", true)
		m.set_shader_parameter("base_rough", b.roughness)
		m.set_shader_parameter("metal", b.metallic)
		if b.roughness_texture != null:
			m.set_shader_parameter("mr_tex", b.roughness_texture)
			m.set_shader_parameter("use_mr", true)
	return m


## Re-applies weather to every material of a prop set (for a weather change after the build).
static func set_weather(mats: Array, snow: float, wet: float) -> void:
	for m in mats:
		if m is ShaderMaterial and (m as ShaderMaterial).shader == SHADER:
			(m as ShaderMaterial).set_shader_parameter("snow", snow)
			(m as ShaderMaterial).set_shader_parameter("wet", wet)
