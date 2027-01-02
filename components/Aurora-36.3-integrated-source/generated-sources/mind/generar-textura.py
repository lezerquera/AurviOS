#!/usr/bin/python3
"""Original AurviOS texture generated from former aurora palette and continuous profile."""
import math,struct,zlib
from pathlib import Path
W,H=192,256
STOPS=((0,64,255,166,0),(.18,68,220,187,1),(.46,104,228,252,1),(.73,168,156,255,1),(.90,207,130,223,1),(1,207,130,223,0))
def rgba(x,y):
    v=(x+.5)/W
    i=next(i for i in range(len(STOPS)-1) if v<=STOPS[i+1][0])
    a,b=STOPS[i],STOPS[i+1];f=(v-a[0])/(b[0]-a[0])
    opacity=a[4]+f*(b[4]-a[4])
    rgb=[round((a[k]*a[4]*(1-f)+b[k]*b[4]*f)/max(.00001,opacity)) for k in (1,2,3)]
    q=abs(2*y/(H-1)-1); broad=max(0,1-q*q); u=q*.315/.12
    core=max(0,1-u*u)
    alpha=round(255*opacity*(.42*broad*broad+.10*core*core))
    return bytes((*rgb,alpha))
def chunk(t,v):
    return struct.pack('>I',len(v))+t+v+struct.pack('>I',zlib.crc32(t+v)&0xffffffff)
raw=b''.join(b'\0'+b''.join(rgba(x,y) for x in range(W)) for y in range(H))
png=b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR',struct.pack('>IIBBBBB',W,H,8,6,0,0,0))+chunk(b'IDAT',zlib.compress(raw,9))+chunk(b'IEND',b'')
Path(__file__).with_name('AuroraAmbientProfile.png').write_bytes(png)
