#!/usr/bin/python -I
"""Recover a public view from a durable root receipt. Never starts ALPM."""
import fcntl
import json
import os
import sys

sys.path.insert(0,'/usr/lib/capsule/update')
from contracts import D, PUBLIC, STATE, canonical, digest, write
from gate import allow, named, trusted_dir, trusted_read
from proyeccion import project

def finish_projection(state_fd):
    job=json.loads(trusted_read(state_fd,'active.json',0,8192))
    operations=os.open('operations',D,dir_fd=state_fd)
    try:
        item=named(operations,job['op'],0)
        try:
            try:
                receipt=json.loads(trusted_read(item,'receipt.json',0,8192))
            except FileNotFoundError:
                return False
            review_bytes=trusted_read(item,'review.json',0,262144)
            allow(digest(review_bytes)==job['review'])
            try:
                events=trusted_read(item,'alpm.log',0,2_200_000).decode().splitlines()
            except FileNotFoundError:
                events=[]
        finally:
            os.close(item)
    finally:
        os.close(operations)
    claims=os.open('claims',D,dir_fd=state_fd)
    try:
        trusted_dir(claims,0)
        claim=json.loads(trusted_read(claims,job['op'],0,8192))
    finally:
        os.close(claims)
    allow((receipt['op'],receipt['digest'],receipt['launches'])==(job['op'],job['digest'],1))
    allow(claim=={'digest':job['digest'],'uid':job['uid'],'phase':'claimed'})
    publicfd=os.open('public',D,dir_fd=state_fd)
    try:
        trusted_dir(publicfd,0)
        original=trusted_read(publicfd,'state.json',0,262144)
        state=json.loads(original)
    finally:
        os.close(publicfd)
    allow((state['op'],state['uid'],state['boot_id'])==(job['op'],job['uid'],job['boot_id']))
    review=json.loads(review_bytes)
    try:
        tape=project(review,receipt,events)
    except (ValueError,KeyError):
        tape=project(review,receipt,[])
        tape[-1]['missing']='La secuencia de tareas no pudo reconstruirse. Los efectos siguen sin comprobarse.'
    state['tape']=tape
    state.pop('actor',None)
    body=canonical(state)
    if len(body)>262144:
        state['tape']=project(review,receipt,[])
        state['tape'][-1]['missing']='El registro detallado supera el límite de la vista. Los efectos siguen sin comprobarse.'
        body=canonical(state)
    allow(len(body)<=262144)
    if body!=original:
        write(PUBLIC/'state.json',body,0o644)
        print('RECEIPT_PROJECTED',job['op'],job['digest'],receipt['confirmed'],flush=True)
    return True

if __name__=='__main__':
    allow(os.geteuid()==0 and len(sys.argv)==1 and 'PKEXEC_UID' not in os.environ)
    fd=os.open(STATE,D)
    try:
        trusted_dir(fd,0)
        with os.fdopen(os.open('operation.lock',os.O_RDWR|os.O_NOFOLLOW,dir_fd=fd),'r+') as lock:
            fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
            finish_projection(fd)
    finally:
        os.close(fd)
