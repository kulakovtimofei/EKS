shader_type spatial;
// Детали, которые светятся ночью: лампочки гирлянд, пламя свечей.
// Светится то, у чего в цвете вершины альфа = 0; остальное — обычная матовая деталь.
// Яркость (glow) задаёт DayNight: днём почти ноль, ночью в полную силу.

uniform float glow = 0.2;
uniform bool hide_when_off = false;      // пламя: пока не горит, спрятано внутрь свечи

varying float lit;

void vertex() {
	lit = 1.0 - COLOR.a;
	if (hide_when_off && glow < 0.05) {
		VERTEX = mix(VERTEX, vec3(0.0, 0.1, 0.0), lit);
	}
}

void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 0.6;
	EMISSION = COLOR.rgb * lit * glow;
}
