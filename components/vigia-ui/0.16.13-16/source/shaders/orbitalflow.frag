#version 440
layout(location=0) in vec3 strip;
layout(location=0) out vec4 fragColor;
layout(std140,binding=0) uniform buf {
 mat4 qt_Matrix; float qt_Opacity;
 vec2 p0; vec2 p1; vec2 p2; vec2 p3; vec2 p4; vec2 p5; vec2 p6; vec2 p7; vec2 p8; vec2 p9;
 float phase; float level; float formation; float attention; bool branch;
 vec4 tint; vec4 statusTint; vec4 joinedTint;
} ub;
float bell(float x,float w) { float n=x/max(w,.001); return exp(-n*n); }
void main(){
 float t=strip.x;
 float activity=clamp(ub.level,0.,1.);
 float known=step(0.,ub.level);
 float flow=ub.branch?t*.55:.473+t*.75;
 // Same speed and phase across branches and trunk. A branch only blends
 // towards the shared tint near the meeting point.
 float pulse=.5+.5*sin(flow*24.-ub.phase*(1.15+activity*3.2));
 float ripple=.5+.5*sin(flow*47.-ub.phase*(2.+activity*4.));
 float join=ub.branch?smoothstep(.59,.86,t):1.;
 float d=strip.y-(1.-join)*smoothstep(.02,.23,t)*(.9*sin(flow*18.-ub.phase*1.2)+.35*sin(flow*31.+ub.phase*.65));
 float w=mix((5.+12.*activity)*.34,4.85,join)*(.91+.09*sin(flow*3.14159265));
 float fold=sin(flow*23.-ub.phase*.95)*w*.55;
 float fog=bell(d,w*2.3)*(.10-.045*join);
 float sheet=bell(d,w*.82)*(.21+.10*pulse);
 float strand=bell(d-fold,w*.20)*(.13+.20*ripple);
 float edgeLine=bell(d+w*.55,w*.10)*.22;
 float spine=bell(d,w*.115)*(.26+.22*pulse);
 float front=mix(.48,1.07,smoothstep(0.,1.13,ub.formation));
 float growth=ub.branch?1.:1.-smoothstep(front-.08,front,t);
 float overlap=ub.branch ? 1.-smoothstep(.86,1.,t) : smoothstep(0.,.0616,t);
 float ends=ub.branch?smoothstep(0.,.026,t):1.-smoothstep(.87,1.,t);
 vec3 cyan=vec3(.302,.847,1.);
 vec3 c=mix(ub.tint.rgb,cyan,.18+.09*sin(flow*7.+ub.phase*.35));
 c=mix(c,ub.joinedTint.rgb,join);
 if(!ub.branch)c=mix(c,ub.statusTint.rgb,ub.attention*.42*smoothstep(.43,.80,t));
 c=mix(vec3(.49,.54,.64),c,known);
 float a=(fog+sheet+strand+edgeLine+spine)*(.27+.73*sqrt(activity));
 if(ub.branch)a*=mix(1.,.44,smoothstep(.70,.88,t));
 if(known<.5)a=(ub.branch?.14:.24)*bell(d,1.55);
 a=clamp(a*ends*growth*overlap*(1.-smoothstep(.76*strip.z,.99*strip.z,abs(strip.y))),0.,.78);
 fragColor=vec4(c*a,a)*ub.qt_Opacity;
}
