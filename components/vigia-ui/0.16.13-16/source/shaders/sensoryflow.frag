#version 440
layout(location=0) in vec2 qt_TexCoord0;
layout(location=0) out vec4 fragColor;
layout(std140,binding=0) uniform buf {
 mat4 qt_Matrix; float qt_Opacity;
 vec2 dimensions; float phase; float level; float bend; float slender;
 vec4 tint; float attention; float startSlope; vec2 coreLocal; float coreRadius;
} ub;
float bell(float x,float w) { float n=x/max(w,.001); return exp(-n*n); }
void main(){
 vec2 pixel=qt_TexCoord0*ub.dimensions;
 float span=max(1.,ub.dimensions.x-32.);
 float raw=(pixel.x-16.)/span;
 if(raw<-.035 || raw>1.02){fragColor=vec4(0.);return;}
 float t=clamp(raw,0.,1.);
 // A fixed scene-space absorption zone: the ribbon cannot fade outside the orb.
 float r=length(pixel-ub.coreLocal)/max(ub.coreRadius,1.);
 // Crossfade in orb coordinates, independent of the distance from the socket.
 // The sharp ribbon is dissolved first; its energy survives as a broad veil.
 float detail=smoothstep(.72,1.22,r);
 float diffuseIn=1.-detail;
 float absorb=smoothstep(.20,.83,r);
 float launch=smoothstep(-.027,0.,raw);
 // The terminal guard is buried in the already transparent center.
 float tail=1.-smoothstep(.94,1.02,raw);
 float edge=launch*tail;
 float activity=clamp(ub.level,0.,1.);
 float known=step(0.,ub.level);
 float y=pixel.y-ub.dimensions.y*.5;
 float arch=sin(3.14159265*t); arch*=arch;
 // Start tangent faces out of the actual socket, not diagonally through the card.
 float center=ub.startSlope*span*t*(1.-t)*(1.-t)+ub.bend*arch;
 center+=known*arch*(3.7*sin(t*12.-ub.phase*1.2)+2.*sin(t*24.+ub.phase*.65));
 float d=y-center;
 // Broaden and diffuse into the moving field instead of tapering to a pointed end.
 float w=(5.+12.*activity)*ub.slender*(.72+.28*arch);
 float veilWidth=w*(1.+2.65*diffuseIn);
 if(abs(d)>veilWidth*4.+5. || edge<=0. || absorb<=0.){fragColor=vec4(0.);return;}
 float pulse=.5+.5*sin(t*18.-ub.phase*(1.15+activity*3.2));
 float ripple=.5+.5*sin(t*39.-ub.phase*(2.+activity*4.));
 float fold=sin(t*17.-ub.phase*.95)*w*.55;
 float fog=bell(d,w*2.3)*.13;
 float sheet=bell(d,w*.82)*(.21+.10*pulse);
 float strand=bell(d-fold,w*.20)*(.13+.20*ripple);
 float edgeLine=bell(d+w*.55,w*.10)*.22;
 float spine=bell(d,w*.115)*(.24+.22*pulse);
 // No sharp line continues into the interior. Two overlapping soft shoulders
 // distribute the incoming light over the existing animated aurora field.
 float veil=.19*bell(d,veilWidth*1.55)+.10*bell(d+fold*.45,veilWidth*.94);
 float envelope=edge*(.22+.78*sqrt(activity));
 float bounds=smoothstep(0.,12.,min(pixel.y,ub.dimensions.y-pixel.y));
 vec3 cyan=vec3(.302,.847,1.), violet=vec3(.8,.4,1.);
 vec3 c=mix(ub.tint.rgb,cyan,.26+.18*sin(t*7.+ub.phase*.35));
 c=mix(c,violet,.20*diffuseIn);
 c=mix(c,vec3(1.,.70,.29),clamp(ub.attention,0.,1.)*.72);
 float a=clamp(((fog+sheet+strand+edgeLine+spine)*detail+veil*diffuseIn)*absorb*envelope*bounds,0.,.87);
 if(known<.5){a=bell(d,1.)*edge*detail*absorb*bounds*.13;c=vec3(.49,.54,.64);}
 fragColor=vec4(c*a,a)*ub.qt_Opacity;
}
