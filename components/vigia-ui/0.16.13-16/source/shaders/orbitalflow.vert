#version 440
layout(location=0) in vec4 qt_Vertex;
layout(location=1) in vec2 qt_MultiTexCoord0;
layout(location=0) out vec3 strip;
layout(std140,binding=0) uniform buf {
 mat4 qt_Matrix; float qt_Opacity;
 vec2 p0; vec2 p1; vec2 p2; vec2 p3; vec2 p4; vec2 p5; vec2 p6; vec2 p7; vec2 p8; vec2 p9;
 float phase; float level; float formation; float attention; bool branch;
 vec4 tint; vec4 statusTint; vec4 joinedTint;
} ub;
void main(){
 float t=qt_MultiTexCoord0.x;
 vec2 a,b,c,d;
 float u;
 if(ub.branch){
  if(t<.86){a=ub.p0;b=ub.p1;c=ub.p2;d=ub.p3;u=t/.86;}
  else{a=ub.p3;b=ub.p4;c=ub.p5;d=ub.p6;u=(t-.86)/.14;}
 }
 else if(t<.56){a=ub.p0;b=ub.p1;c=ub.p2;d=ub.p3;u=t/.56;}
 else if(t<.79){a=ub.p3;b=ub.p4;c=ub.p5;d=ub.p6;u=(t-.56)/.23;}
 else{a=ub.p6;b=ub.p7;c=ub.p8;d=ub.p9;u=(t-.79)/.21;}
 float v=1.-u;
 vec2 center=v*v*v*a+3.*v*v*u*b+3.*v*u*u*c+u*u*u*d;
 vec2 v1=3.*(v*v*(b-a)+2.*v*u*(c-b)+u*u*(d-c));
 vec2 v2=6.*(v*(c-2.*b+a)+u*(d-2.*c+b));
 float speed=length(v1);
 vec2 tangent=v1/max(speed,.001);
 vec2 normal=vec2(-tangent.y,tangent.x);
 // Limit the feather where a branch turns quickly, so the inner strip
 // cannot fold back on itself. This leaves its light spine at the curve.
 float radius=speed*speed*speed/max(.001,abs(v1.x*v2.y-v1.y*v2.x));
 float halfWidth=clamp(.70*radius,2.5,12.);
 float dpx=(qt_MultiTexCoord0.y-.5)*2.*halfWidth;
 strip=vec3(t,dpx,halfWidth);
 gl_Position=ub.qt_Matrix*vec4(center+dpx*normal,qt_Vertex.z,qt_Vertex.w);
}
