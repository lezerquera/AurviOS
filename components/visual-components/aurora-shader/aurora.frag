#version 440
layout(location=0) in vec2 qt_TexCoord0;
layout(location=0) out vec4 fragColor;
layout(std140,binding=0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float phase;
    float seed;
    vec2 pointer;
    float influence;
    float aspect;
};
void main() {
    vec2 p=qt_TexCoord0;
    float t=phase+seed;
    vec3 light=vec3(0.0);
    float alpha=0.0;
    for(int i=0;i<3;i++) {
        float k=float(i);
        float x=p.x*5.2+k*1.9;
        float center=0.50+0.30*sin(x+t*(0.17+k*0.035))
            +0.13*sin(x*2.1-t*0.13+k);
        float reach=exp(-pow((p.x-pointer.x)*max(aspect,1.0)/1.8,2.0));
        center=mix(center, pointer.y, reach*influence*0.60);
        float d=p.y-center;
        float veil=exp(-d*d/0.15);
        float filament=exp(-d*d/0.0045);
        float envelope=0.5+0.5*sin(p.x*4.6-t*0.12+k*2.1);
        float strength=(veil*0.19+filament*0.085)*(0.45+0.55*envelope);
        vec3 color=i==0 ? vec3(0.25,1.0,0.65) : (i==1 ? vec3(0.30,0.85,1.0) : vec3(0.80,0.40,1.0));
        strength*=1.0+0.32*reach*influence;
        light+=color*strength;
        alpha+=strength;
    }
    float gold=0.040*exp(-pow((p.x-(0.5+0.4*sin(t*0.07)))*3.0,2.0));
    light+=vec3(1.0,0.85,0.40)*gold;
    alpha+=gold;
    fragColor=vec4(light,alpha)*qt_Opacity;
}
