// One sample, same atlas and silhouette. Only painted teal ramp chevrons animate.
// A soft highlight travels from the near arrow toward the launch edge every 1.8s.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_opaque;

uniform sampler2D art : source_color, filter_linear_mipmap, repeat_disable;
uniform bool animate_arrows = true;

void fragment() {
	vec4 paint = texture(art, UV);
	vec2 pixel = UV * vec2(1774.0, 887.0);
	// Central deck bounds exclude the blue timber. Chroma excludes ivory snow.
	float deck = step(395.0, pixel.x) * step(pixel.x, 770.0)
		* step(340.0, pixel.y) * step(pixel.y, 630.0);
	float teal = smoothstep(0.08, 0.20, min(paint.g, paint.b) - paint.r);
	float progress = (650.0 - pixel.y) / 330.0;
	float center = fract(TIME / 1.8) * 1.6 - 0.30;
	float beam = exp(-pow((progress - center) / 0.24, 2.0));
	float highlight = animate_arrows ? beam * deck * teal * 0.55 : 0.0;
	ALBEDO = mix(paint.rgb, vec3(0.48, 0.92, 0.85), highlight);
	ALPHA = paint.a;
	ALPHA_SCISSOR_THRESHOLD = 0.35;
}
