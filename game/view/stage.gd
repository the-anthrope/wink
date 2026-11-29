class_name Stage
extends RefCounted
## Sun, sky and picture settings shared by the battle and the preview tools.
## Two tiers: the desktop renderer gets volumetric fog, ambient occlusion and
## bounced light; the phone renderer gets the same look without them.


## True on the desktop renderer, which has volumetric fog and screen-space
## lighting. False on the phone renderer.
const PHONE_3D_SCALE := 0.67
const PHONE_SHADOW_DISTANCE := 45.0
const PHONE_GLOW := true


static func is_high() -> bool:
	return RenderingServer.get_current_rendering_method() == "forward_plus"


## A phone runs at 30 frames a second unless the player turns on smooth
## 60 in the settings (owner: "30 fps is mostly fine"; the phone ran hot
## trying for 60): half the frames is roughly half the heat and battery.
## The computer renderer is left to its display's refresh.
static func apply_frame_cap() -> void:
	if not is_high():
		Engine.max_fps = 60 if bool(Profile.get_setting("fps60", false)) else 30


static func add_lighting(parent: Node3D, shadow_distance: float = 60.0) -> WorldEnvironment:
	var high := is_high()
	if not high:
		# A phone's shadows reach only as far as the camera usually looks.
		shadow_distance = minf(shadow_distance, PHONE_SHADOW_DISTANCE)
	# A clear afternoon: a strong, nearly white sun from over the viewer's
	# left shoulder, and a blue sky that fills the shadows with cool light.
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-46.0, -62.0, 0.0)
	sun.light_color = Color(1.0, 0.945, 0.85)
	sun.light_energy = 3.1
	sun.light_angular_distance = 0.6 if high else 0.0
	sun.shadow_enabled = true
	# The phone's shadow map is coarser per metre: it needs more offset or
	# surfaces stripe themselves with their own shadow.
	sun.shadow_bias = 0.02 if high else 0.06
	sun.shadow_normal_bias = 0.9 if high else 1.8
	sun.shadow_blur = 0.7
	sun.shadow_opacity = 0.96
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS if high else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_blend_splits = high
	sun.directional_shadow_max_distance = shadow_distance
	sun.directional_shadow_split_1 = 0.12
	sun.directional_shadow_split_2 = 0.28
	sun.directional_shadow_split_3 = 0.55
	sun.directional_shadow_fade_start = 0.9
	sun.light_volumetric_fog_energy = 1.0
	parent.add_child(sun)

	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.16, 0.34, 0.72)
	sky_mat.sky_horizon_color = Color(0.6, 0.72, 0.86)
	sky_mat.sky_curve = 0.12
	sky_mat.ground_bottom_color = Color(0.12, 0.13, 0.11)
	sky_mat.ground_horizon_color = Color(0.5, 0.56, 0.6)
	sky_mat.sun_angle_max = 12.0
	sky_mat.sun_curve = 0.08
	sky_mat.sky_energy_multiplier = 1.25
	var sky := Sky.new()
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_256 if high else Sky.RADIANCE_SIZE_128
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 1.15
	env.ambient_light_sky_contribution = 0.8
	env.ambient_light_color = Color(0.46, 0.55, 0.72)
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	# AgX rolls bright colours off towards white the way film does, so sunlit
	# grass and paint keep their hue instead of turning neon.
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	# A touch brighter than neutral (owner: "increase the brightness slightly").
	env.tonemap_exposure = 1.12
	env.tonemap_agx_white = 9.0
	env.tonemap_agx_contrast = 1.18
	env.glow_enabled = high or PHONE_GLOW
	env.glow_intensity = 0.55
	env.glow_strength = 0.9
	env.glow_bloom = 0.02
	env.glow_hdr_threshold = 1.35
	env.glow_hdr_scale = 1.6
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT if high else Environment.GLOW_BLEND_MODE_ADDITIVE
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.16
	env.adjustment_contrast = 1.0
	env.adjustment_brightness = 1.0
	if high:
		env.ssao_enabled = true
		env.ssao_radius = 0.6
		env.ssao_intensity = 2.0
		env.ssao_power = 1.35
		env.ssao_detail = 0.5
		env.ssao_horizon = 0.08
		env.ssao_light_affect = 0.04
		env.ssil_enabled = true
		env.ssil_radius = 2.5
		env.ssil_intensity = 1.1
		env.ssr_enabled = true
		env.ssr_max_steps = 48
		env.ssr_fade_in = 0.2
		env.ssr_fade_out = 2.5
		env.ssr_depth_tolerance = 0.3
		env.volumetric_fog_enabled = true
		env.volumetric_fog_density = 0.0045
		env.volumetric_fog_albedo = Color(0.82, 0.88, 0.96)
		env.volumetric_fog_emission = Color(0.04, 0.06, 0.1)
		env.volumetric_fog_emission_energy = 0.5
		env.volumetric_fog_anisotropy = 0.6
		env.volumetric_fog_length = 90.0
		env.volumetric_fog_detail_spread = 1.6
		env.volumetric_fog_ambient_inject = 0.3
		env.volumetric_fog_temporal_reprojection_enabled = true
	else:
		env.fog_enabled = true
		env.fog_light_color = Color(0.62, 0.7, 0.8)
		env.fog_density = 0.0015
		env.fog_sky_affect = 0.0
		env.fog_sun_scatter = 0.15
	var we := WorldEnvironment.new()
	we.name = "Env"
	we.environment = env
	parent.add_child(we)
	var vp := parent.get_viewport()
	if vp != null:
		vp.msaa_3d = Viewport.MSAA_4X if high else Viewport.MSAA_DISABLED
		vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_SMAA if high else Viewport.SCREEN_SPACE_AA_FXAA
		vp.use_debanding = high
		if not high:
			# A phone draws the world at three quarters of its screen's
			# resolution and sharpens it back up (FSR 1); the interface stays
			# at full resolution. Its fill rate, not its geometry, sets the
			# frame rate.
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR
			vp.scaling_3d_scale = PHONE_3D_SCALE
			vp.fsr_sharpness = 0.35
			apply_frame_cap()
	return we
