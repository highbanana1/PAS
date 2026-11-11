shader_type canvas_item;
render_mode unshaded;
// 枪身贴图遮罩：护木被 ShotgunCycle 移开时，先在原贴图位置补出简化枪管。
// 坐标对应 gun.png 的像素区域；改素材尺寸时必须同步检查这里的范围。
varying vec4 sprite_tint;
// 与 Sprite2D 的 modulate 保持一致，避免上膛动画中枪身突然变色。
void vertex() { sprite_tint = COLOR; }
void fragment() {
	vec4 original = texture(TEXTURE, UV);
	// 把 UV 换成原图像素坐标，判定是否处于护木覆盖的区域。
	vec2 texel = UV / TEXTURE_PIXEL_SIZE;
	// 护木本身由可移动的 Pump sprite 绘制，同一素材无需再复制一张。
	if (texel.x >= 1280.0 && texel.x < 1600.0 && texel.y >= 960.0 && texel.y < 1152.0) {
		original = vec4(vec3(0.22), texel.y < 1024.0 ? 1.0 : 0.0);
	}
	COLOR = original * sprite_tint;
}
