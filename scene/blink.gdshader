shader_type canvas_item;

// 角色受击闪烁的纯视觉参数：开关、每秒周期数和每周期隐藏的比例。
// 透明度变化不影响碰撞、无敌时间或世界运行。
uniform bool blink_enabled = false;
uniform float blink_speed : hint_range(1.0, 30.0)= 12.0;
uniform float hidden_ratio : hint_range(0.0, 1.0) = 0.5;


void fragment() {
	// Godot 对材质的每个可见像素调用 fragment；先读原贴图并保留节点颜色。
	vec4 color = texture(TEXTURE, UV)* COLOR;
	if (blink_enabled && color.a > 0.0) {
		// TIME 只驱动画面周期；落在隐藏区间时清空该像素透明度。
		float blink_phase =fract(TIME * blink_speed);
		if (blink_phase < hidden_ratio) {
			color.a =0.0;
		}
	}
	
	COLOR = color;
}
