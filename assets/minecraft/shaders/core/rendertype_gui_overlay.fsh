#version 150

#moj_import <../config.txt>

in vec4 vertexColor;
in vec2 uv;
flat in int isSelection;

uniform vec4 ColorModulator;

out vec4 fragColor;

void main() {
	vec4 color = vertexColor;
	
	if (isSelection == 1 && Selected_Slot == 1) {
		if ((abs(uv.x) > 0.89) || (abs(uv.y) > 0.89)) { fragColor = vec4(vec3(1, 1, 1), 0.6); //Outline
		} else { fragColor = vec4(vec3(0, 0, 0), 0.2); } //Fill 
		return;
	} else if (isSelection == 1 && Selected_Slot == 2) {
		if ((abs(uv.x) > 0.89) || (abs(uv.y) > 0.89)) { fragColor = vec4(vec3(0.7, 1, 0.7), 0.8); //Outline
		} else { fragColor = vec4(vec3(0.3, 0.5, 0.2), 0.3); } //Fill 
		return;
	} else {
		fragColor = color * ColorModulator;
	}
}
