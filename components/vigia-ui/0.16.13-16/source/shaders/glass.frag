#version 440
layout(location=0) in vec2 qt_TexCoord0;
layout(location=0) out vec4 fragColor;
layout(std140,binding=0) uniform buf {mat4 qt_Matrix; float qt_Opacity; vec2 dimensions; float corner; vec4 tint; float strength;} ub;
void main(){
 vec2 uv=qt_TexCoord0;
 vec2 q=abs((uv-.5)*ub.dimensions)-ub.dimensions*.5+ub.corner;
 float d=length(max(q,0.))+min(max(q.x,q.y),0.)-ub.corner;
 float mask=1.-smoothstep(-.7,.7,d);
 float edge=1.-smoothstep(.35,1.65,abs(d));
 float wash=exp(-length((uv-vec2(.05,.0))*vec2(1.9,3.2))*1.6);
 float foot=exp(-length((uv-vec2(.92,1.))*vec2(2.3,4.))*1.7);
 vec3 base=mix(vec3(.065,.064,.081),vec3(.044,.044,.054),uv.y);
 vec3 rgb=base+ub.tint.rgb*(wash*.045+foot*.025)*ub.strength;
 vec3 cyan=vec3(.302,.847,1.), violet=vec3(.8,.4,1.), green=vec3(.251,1.,.651);
 float t=clamp(uv.x*.76+uv.y*.24,0.,1.);
 vec3 spectral=mix(cyan,violet,smoothstep(.18,.90,t));
 spectral=mix(spectral,green,.18*exp(-pow((t-.06)*7.,2.)));
 vec3 rim=mix(vec3(.37,.36,.44),mix(spectral,ub.tint.rgb,.22),.64);
 float sheen=.576+.396*wash+.228*foot;
 rgb=mix(rgb,rim,clamp(edge*sheen,0.,1.));
 float alpha=mask*mix(.43,.84,edge);
 fragColor=vec4(rgb*alpha,alpha)*ub.qt_Opacity;
}
