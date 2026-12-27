"""Bound native actuator. Fixed executable supplied by installed host, not CLI payload."""
import json,subprocess
from pathlib import Path
from capsule_audio_observe import endpoint
class NativeActuator:
    def __init__(self,reader,runtime,native):
        self.reader=reader;self.runtime=Path(runtime);self.native=Path(native)
    def __call__(self,before,index,desired):
        if self.reader()!=before:raise RuntimeError('changed')
        r=[x for x in before['streams'] if x['index']==index and x['serial']==str(index)]
        if len(r)!=1 or r[0]['mute']==desired:raise RuntimeError('invalid target')
        boot,uid,dev,ino,pid,start=before['server']
        path=self.runtime/'pulse/native'
        if tuple(endpoint(path,uid))!=(dev,ino,pid,start):raise RuntimeError('changed endpoint')
        argv=[str(self.native),str(path),str(dev),str(ino),str(pid),str(start),r[0]['serial'],str(r[0]['sink_index']),str(int(r[0]['mute'])),str(int(desired))]
        subprocess.run(argv,stdin=subprocess.DEVNULL,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,timeout=8,check=True)
