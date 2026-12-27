#!/usr/bin/python3
from pathlib import Path
import os,subprocess,datetime,sys
home=Path.home()
stage=home/'.local/share/capsule-island-transition-v1'
link=home/'.config/systemd/user/plasma-plasmashell.service.wants/capsule-island-once.service'
log=stage/'activation-result.log'
# Disarm before activation so a failure cannot rerun endlessly.
try:
    if link.is_symlink(): link.unlink()
except OSError as e:
    log.write_text('FAILED TO DISARM: '+repr(e)+'\n')
    sys.exit(1)
proc=subprocess.run(['/usr/bin/python3','-I','-B',str(stage/'transition-personal.py'),'--activate'],text=True,stdout=subprocess.PIPE,stderr=subprocess.STDOUT)
log.write_text(datetime.datetime.now().isoformat()+'\n'+proc.stdout+'\nEXIT='+str(proc.returncode)+'\n')
os.chmod(log,0o600)
print(proc.stdout, end='')
sys.exit(proc.returncode)
