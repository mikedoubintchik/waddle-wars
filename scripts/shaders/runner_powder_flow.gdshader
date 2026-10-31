shader_type canvas_item;

uniform float flow_clock = 0.0;
uniform float flow_strength = 0.0;
varying vec4 powder_tint;

void vertex() {
	powder_tint = COLOR;
}

void fragment() {
	// Two crossing flows churn the painted curls instead of sliding a flat card.
	// Clock comes from active game time, so pause and reduced motion stay still.
	vec2 flow = vec2(
		sin(UV.y * 22.0 + flow_clock * 2.8),
		sin(UV.x * 17.0 - flow_clock * 2.1) * 0.7
	) * flow_strength;
	COLOR = powder_tint * texture(TEXTURE, clamp(UV + flow, vec2(0.0), vec2(1.0)));
	COLOR.a *= 1.0 - smoothstep(0.86, 1.0, UV.y);
}
