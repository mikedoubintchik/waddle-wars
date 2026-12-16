shader_type canvas_item;
render_mode unshaded;
uniform float strength = 0.0;
uniform float haze_opacity = 0.0;
uniform float motion_scale = 1.0;
uniform float effect_clock = 0.0;
void fragment() {
	// Clearly visible, temporary whiteout across the world, with curling rear
	// snow. Pure alpha overlay avoids a full-screen framebuffer resolve/blit.
	// HUD draws on the next CanvasLayer, after this pass.
	float edge = smoothstep(0.24, 0.49, abs(SCREEN_UV.x - 0.5));
	float lower = smoothstep(0.15, 0.65, SCREEN_UV.y);
	// First loss: 31–38% whiteout; second: 47–57%. Central route keeps at
	// least half its contrast. Slow cloud density makes the haze read as snow
	// blowing past, without extra texture reads, particles or framebuffer copy.
	// Comfort motion off freezes cloud density drift.
	float cloud = 0.5 + 0.5 * sin(SCREEN_UV.x * 8.0 + SCREEN_UV.y * 6.0
		+ effect_clock * motion_scale * 0.45);
	float haze = min(0.57, haze_opacity + strength * (edge * 0.08 + lower * cloud * 0.025));
	COLOR = vec4(0.94, 0.975, 1.0, haze);
}
