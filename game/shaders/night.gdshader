shader_type canvas_item;
// Full-screen night: blue-black ordered dither with cutouts around lights.
// lights[i] = (screen x, screen y, radius, strength). Screen space = viewport pixels.
uniform float darkness : hint_range(0.0, 1.0) = 0.0;
uniform vec4 tint : source_color = vec4(0.133, 0.125, 0.204, 1.0);
uniform vec4 lights[6];
uniform int light_count = 0;

const float bayer[16] = float[16](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);

void fragment() {
	vec2 p = FRAGCOORD.xy;
	float d = darkness;
	for (int i = 0; i < light_count; i++) {
		vec4 l = lights[i];
		float dist = distance(p, l.xy);
		float glow = clamp(1.0 - dist / max(l.z, 1.0), 0.0, 1.0) * l.w;
		d = max(0.0, d - glow);
	}
	int ix = int(mod(p.x, 4.0));
	int iy = int(mod(p.y, 4.0));
	float th = (bayer[iy * 4 + ix] + 0.5) / 16.0;
	// three dithered steps: clear, half (dither), solid
	float a = 0.0;
	if (d > 0.85) { a = 0.82; }
	else if (d > 0.55) { a = (th < (d - 0.55) / 0.3) ? 0.82 : 0.5; }
	else if (d > 0.2) { a = (th < (d - 0.2) / 0.35) ? 0.5 : 0.0; }
	COLOR = vec4(tint.rgb, a);
}
