#version 440
layout(location=0) in vec2 qt_TexCoord0;
layout(location=0) out vec4 fragColor;
layout(std140,binding=0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float phase; float intensity; vec4 tint; float monochrome; } ub;
float g(float x,float s){return exp(-x*x/(s*s));}
void main(){
 vec2 p=qt_TexCoord0; float x=p.x;
 float y=.56+.15*sin(x*9.+ub.phase)+.075*sin(x*17.-ub.phase*.4);
 float d=p.y-y;
 vec3 green=vec3(.251,1.,.651),cyan=vec3(.302,.847,1.),violet=vec3(.8,.4,1.);
 vec3 c=mix(green,cyan,smoothstep(.015,.29,x)); c=mix(c,violet,smoothstep(.36,.83,x)); c=mix(c,ub.tint.rgb,ub.monochrome);
 float fold=sin(x*13.+1.4+ub.phase)*.11;
 float veil=g(d,.28)*(.23+.12*sin(x*25.+p.y*8.));
 float curtain=g(d+.13,.21)*(.12+.11*pow(.5+.5*sin(x*65.+p.y*5.),4.));
 float filament=g(d,.009)*.21+g(d,.055)*.16;
 float secondary=g(d-fold,.034)*.19;
 float fade=smoothstep(0.,.15,x)*(1.-smoothstep(.82,1.,x))*smoothstep(0.,.12,p.y)*(1.-smoothstep(.84,1.,p.y));
 float a=clamp((veil+curtain+filament+secondary)*fade*ub.intensity,0.,.85);
 fragColor=vec4(c*a,a)*ub.qt_Opacity;
}
