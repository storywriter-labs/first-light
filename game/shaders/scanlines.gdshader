shader_type canvas_item;
// Optional CRT-ish scanlines. Off by default (F1 toggles).
void fragment() {
	float y = FRAGCOORD.y;
	float line = mod(floor(y), 2.0);
	COLOR = vec4(0.0, 0.0, 0.0, line * 0.28);
}
