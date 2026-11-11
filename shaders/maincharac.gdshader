shader_type canvas_item;
render_mode blend_mix;
// 粒子图集动画：每个粒子通过 INSTANCE_CUSTOM.z 选择当前帧。
// 横纵帧数必须与粒子贴图的网格一致；loop 决定越界时循环还是停在末帧。
uniform int particles_anim_h_frames;
uniform int particles_anim_v_frames;
uniform bool particles_anim_loop;

void vertex() {
	// 将单张图集缩成一个帧的尺寸，再把 UV 偏移到该粒子的当前帧。
	float h_frames = float(particles_anim_h_frames);
	float v_frames = float(particles_anim_v_frames);
	VERTEX.xy /= vec2(h_frames, v_frames) ;
	float particle_total_frames = float(particles_anim_h_frames * particles_anim_v_frames); 
	float particle_frame = floor(INSTANCE_CUSTOM.z * float(particle_total_frames));
	// 不循环时限制在合法帧内；循环时按总帧数取模。
	if (!particles_anim_loop) {
		particle_frame = clamp(particle_frame, 0.0, particle_total_frames - 1.0);
	} else {
		particle_frame = mod(particle_frame, particle_total_frames);
	}
	vec2 scale_uv = UV / vec2(h_frames, v_frames);
	UV = scale_uv + vec2(
		mod(particle_frame, h_frames) / h_frames, 
		floor((particle_frame + 0.5) / h_frames) / v_frames);
}
