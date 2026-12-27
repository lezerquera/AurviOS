#version 440
layout(location=0) in vec2 qt_TexCoord0;
layout(location=0) out vec4 fragColor;
layout(std140,binding=0) uniform buf {
 mat4 qt_Matrix; float qt_Opacity; float phase; float energy; float manifestation;
 vec4 manifestationTint; float pupilForm; float liveCoverage;
} ub;
float bell(float x,float w){float n=x/max(w,.001);return exp(-n*n);}
vec2 rotate2(vec2 p,float a){float c=cos(a),s=sin(a);return mat2(c,s,-s,c)*p;}
float curtain(vec2 p,float seed,float time,float w){
 float y=.23*sin(p.x*3.9+time+seed)+.12*sin(p.x*7.2-time*.55+seed*2.);
 float d=p.y-y;
 float wave=.055*sin(p.x*9.-time*.85+seed);
 float folds=.65+.35*sin(p.x*19.+d*8.-time*.8+seed);
 return .34*bell(d,w*2.4)+.27*bell(d-wave,w*1.25)+.18*bell(d+wave,w*.70)*folds+.035*bell(d-wave,w*.28);
}
void main(){
 vec2 p=(qt_TexCoord0-.5)*2.; float r=length(p);
 if(r>=.89){fragColor=vec4(0.);return;}
 float t=ub.phase;
 float live=clamp(ub.liveCoverage,0.,1.);
 vec3 green=vec3(.251,1.,.651),cyan=vec3(.302,.847,1.),violet=vec3(.8,.4,1.);
 vec2 q=rotate2(p,1.1*(1.-smoothstep(0.,.73,r))+.25*sin(t*.30));
 float a=curtain(rotate2(q,.28+.24*sin(t*.22)),.4,t*.63,.13);
 float b=curtain(rotate2(q,2.1+.19*sin(t*.19+1.)),2.1,t*.51,.16);
 float c=curtain(rotate2(q,-.92+.21*sin(t*.17+2.)),4.2,t*.57,.12);
 // Keep body luminous but subordinate to the continuous lines. Quench both
 // joins near p.x=±.55, not the outside Senses streams.
 float joints=1.-.64*bell(abs(p.x)-.54,.21)*bell(p.y,.28);
 float gain=(.14+.045*ub.energy)*mix(.48,1.,live)*(1.-smoothstep(.41,.88,r))*joints;
 vec3 field=(green*a+cyan*b+violet*c)*gain;
 float haze=(a+b+c)*gain;
 // A small concentration of current, not a circle with hard edge or fill.
 vec2 drift=vec2(.008*sin(t*.82),.007*cos(t*.63));
 float pr=length(p-drift);
 float pin=(.34*bell(pr,.036)+.22*bell(pr,.071)+.10*bell(pr,.13))
           *smoothstep(.29,.91,ub.pupilForm)*mix(.55,1.,live)*(.90+.10*sin(t*.69));
 vec3 focal=mix(vec3(.74,1.,.93),ub.manifestationTint.rgb,ub.manifestation*.35);
 float alpha=clamp(haze+pin,0.,.82);
 fragColor=vec4(min(field+focal*pin,vec3(alpha)),alpha)*ub.qt_Opacity;
}
