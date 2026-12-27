#version 440
layout(location=0) in vec2 qt_TexCoord0;
layout(location=0) out vec4 fragColor;
layout(std140,binding=0) uniform buf {
 mat4 qt_Matrix;
 float qt_Opacity;
 float sidebar;
 float glassAlpha;
 vec2 surfaceSize;
 vec4 clipFrame;
 float clipRadius;
} ub;
float cloud(vec2 p,vec2 center,vec2 scale){vec2 d=(p-center)*scale;return exp(-dot(d,d));}
void main(){
 vec2 p=qt_TexCoord0;
 vec3 base=mix(vec3(.066,.066,.080),vec3(.051,.051,.065),p.y);
 vec3 cyan=vec3(.302,.847,1.), violet=vec3(.8,.4,1.), green=vec3(.251,1.,.651);
 vec3 mainLight=cyan*.035*cloud(p,vec2(.35,.24),vec2(2.8,3.5))
 +violet*.045*cloud(p,vec2(.83,.53),vec2(3.1,2.2))
 +green*.014*cloud(p,vec2(.06,.14),vec2(4.,4.));
 vec3 sideLight=cyan*.082*cloud(p,vec2(.2,.36),vec2(1.2,2.3))
 +violet*.098*cloud(p,vec2(.65,.88),vec2(1.2,3.1))
 +green*.024*cloud(p,vec2(.08,.08),vec2(1.5,3.6));
 vec3 rgb=base+mix(mainLight,sideLight,ub.sidebar);
 vec2 halfFrame=ub.clipFrame.zw*.5;
 vec2 fromCenter=p*ub.surfaceSize-ub.clipFrame.xy-halfFrame;
 vec2 fromCorners=abs(fromCenter)-halfFrame+ub.clipRadius;
 float signedDistance=length(max(fromCorners,vec2(0)))+min(max(fromCorners.x,fromCorners.y),0)-ub.clipRadius;
 float edgeWidth=max(.5,fwidth(signedDistance));
 float a=ub.glassAlpha*(1.0-smoothstep(-edgeWidth,edgeWidth,signedDistance));
 fragColor=vec4(rgb*a,a)*ub.qt_Opacity;
}
