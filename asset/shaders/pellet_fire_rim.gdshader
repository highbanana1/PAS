shader_type canvas_item;
render_mode unshaded;

// 弹丸像素光照：保留 bullet_standred.png 的透明轮廓，只给已有像素上色。
// 它是纯画面效果；开火方向由 Bullet 脚本写入 light_direction，不参与碰撞或伤害。
// rim_width_texels 控制从轮廓向内取样的距离；三种颜色分别对应暖边、正面亮点和背光面。
uniform float rim_width_texels : hint_range(64.0, 256.0, 64.0) = 192.0;
uniform vec4 warm_gold : source_color = vec4(1.0, 0.72, 0.12, 1.0);
uniform vec4 hot_highlight : source_color = vec4(1.0, 0.96, 0.58, 1.0);
uniform vec4 amber_shadow : source_color = vec4(0.94, 0.43, 0.06, 1.0);

// shading_cells 越少，模拟法线的色块越大，像素感越明显。
uniform vec2 light_direction = vec2(-1.0, 0.0);
uniform float shading_cells : hint_range(4.0, 24.0, 1.0) = 12.0;

varying vec4 sprite_tint;

void vertex() {
	// 保留 Sprite2D 自身的调色和透明度，在 fragment 最后统一相乘。
	sprite_tint = COLOR;
}

void fragment() {
	// 八方向取样估计边缘：邻近采样出现透明像素时，当前像素属于轮廓附近。
	vec4 original = texture(TEXTURE, UV);
	vec2 step_uv = TEXTURE_PIXEL_SIZE * rim_width_texels;
	float interior = min(min(texture(TEXTURE, UV + vec2(step_uv.x, 0.0)).a,
		texture(TEXTURE, UV - vec2(step_uv.x, 0.0)).a),
		min(texture(TEXTURE, UV + vec2(0.0, step_uv.y)).a,
		texture(TEXTURE, UV - vec2(0.0, step_uv.y)).a));
	vec2 diagonal = step_uv * 0.70710678;
	interior = min(interior, min(min(texture(TEXTURE, UV + diagonal).a, texture(TEXTURE, UV - diagonal).a),
		min(texture(TEXTURE, UV + vec2(diagonal.x,-diagonal.y)).a, texture(TEXTURE, UV + vec2(-diagonal.x,diagonal.y)).a)));
	float edge = 1.0 - step(0.5, interior);
	// 先把弹丸区域量化成网格，再构造近似球面法线，得到离散的三档明暗。
	vec2 pellet_uv = (UV - REGION_RECT.xy) / REGION_RECT.zw;
	vec2 pixel_uv = (floor(pellet_uv * shading_cells) + 0.5) / shading_cells;
	vec2 sphere_xy = (pixel_uv - 0.5) * 2.0;
	float sphere_z = sqrt(max(0.02, 1.0 - dot(sphere_xy, sphere_xy)));
	vec3 normal = normalize(vec3(sphere_xy, sphere_z));
	vec2 incoming = length(light_direction) > 0.001 ? normalize(light_direction) : vec2(-1.0, 0.0);
	vec3 light = normalize(vec3(incoming, 0.75));
	float diffuse = max(dot(normal, light), 0.0);
	float shade_band = floor(diffuse * 3.0 + 0.0001) / 3.0;
	float rim_facing = dot(normalize(sphere_xy + vec2(0.0001)), incoming);
	// 面向枪口的边缘偏亮，背面偏琥珀；中间仍能读出原图的金属色。
	vec3 rim = rim_facing > 0.45 ? hot_highlight.rgb : (rim_facing < -0.2 ? amber_shadow.rgb * 0.65 : warm_gold.rgb);
	vec3 metal = original.rgb * (0.62 + shade_band * 0.55);
	metal = mix(metal, hot_highlight.rgb, step(0.86, diffuse) * 0.68);
	vec2 outline_step = TEXTURE_PIXEL_SIZE * 64.0;
	float border_interior = min(min(texture(TEXTURE, UV + vec2(outline_step.x, 0.0)).a,
		texture(TEXTURE, UV - vec2(outline_step.x, 0.0)).a),
		min(texture(TEXTURE, UV + vec2(0.0, outline_step.y)).a, texture(TEXTURE, UV - vec2(0.0, outline_step.y)).a));
	vec3 lit_color = mix(metal, rim, edge);
	// 最外层保留一圈暗像素，避免黄色高亮在浅色地形上消失。
	lit_color = mix(lit_color, vec3(0.22, 0.13, 0.045), (1.0 - step(0.5, border_interior)) * 0.88);
	COLOR = vec4(lit_color, original.a) * sprite_tint;
}
