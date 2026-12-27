/* Narrow same-session Pulse client. No elevation, no arbitrary command.
 * One connection, read/compare/mutate/ack, no reconnect.
 * PipeWire 1.6.12 pulse indexes are untruncated object.serial values.
 */
#define _GNU_SOURCE
#include <pulse/pulseaudio.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <unistd.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#include <signal.h>
#include <inttypes.h>

static int same_peer(const char *path, uint64_t dev, uint64_t ino, long pid, const char *start) {
    struct stat st; struct sockaddr_un sa={.sun_family=AF_UNIX}; struct ucred cred; socklen_t n=sizeof(cred);
    if(strlen(path)>=sizeof(sa.sun_path)||lstat(path,&st)||!S_ISSOCK(st.st_mode)||st.st_uid!=getuid()||
       (uint64_t)st.st_dev!=dev||(uint64_t)st.st_ino!=ino) return 0;
    strcpy(sa.sun_path,path);int fd=socket(AF_UNIX,SOCK_STREAM|SOCK_CLOEXEC,0);if(fd<0)return 0;
    int ok=connect(fd,(struct sockaddr*)&sa,sizeof(sa))==0 && getsockopt(fd,SOL_SOCKET,SO_PEERCRED,&cred,&n)==0
      && cred.pid==pid && cred.uid==getuid();close(fd);if(!ok)return 0;
    char f[80],buf[4096];snprintf(f,sizeof(f),"/proc/%ld/stat",pid);FILE *in=fopen(f,"r");if(!in)return 0;
    ok=fgets(buf,sizeof(buf),in)!=NULL;fclose(in);if(!ok)return 0;
    char *p=strrchr(buf,')');if(!p||p[1]!=' ')return 0;
    char *save=NULL,*tok=strtok_r(p+2," ",&save);for(int i=0;tok&&i<19;i++)tok=strtok_r(NULL," ",&save);
    return tok&&strcmp(tok,start)==0;
}
struct state {pa_mainloop *loop;pa_context *ctx;uint32_t index,sink;const char *serial;bool oldmute,newmute;
 int state_ready, server_seen, server_ok, info_seen, info_ok, ack_seen, ack_ok;};
static void on_state(pa_context *ctx,void *arg){struct state *s=arg;pa_context_state_t x=pa_context_get_state(ctx);if(x==PA_CONTEXT_READY)s->state_ready=1;else if(x==PA_CONTEXT_FAILED||x==PA_CONTEXT_TERMINATED)s->state_ready=-1;}
static void on_server(pa_context *c,const pa_server_info *i,void *arg){struct state *s=arg;s->server_seen=1;s->server_ok=i&&i->server_name&&strstr(i->server_name,"PipeWire 1.6.12");}
static void on_info(pa_context *c,const pa_sink_input_info *i,int eol,void *arg){
 struct state *s=arg;if(eol){s->info_seen=1;return;}if(!i)return;
 const char *serial=pa_proplist_gets(i->proplist,"object.serial");const char *class=pa_proplist_gets(i->proplist,"media.class");
 s->info_ok=i->index==s->index&&i->sink==s->sink&&serial&&strcmp(serial,s->serial)==0&&class&&strcmp(class,"Stream/Output/Audio")==0&&!i->corked&&!!i->mute==s->oldmute;
}
static void on_ack(pa_context *c,int ok,void *arg){struct state*s=arg;s->ack_seen=1;s->ack_ok=ok;}
static int pump(struct state*s,int *done){while(!*done&&s->state_ready>=0){if(pa_mainloop_iterate(s->loop,1,NULL)<0)return 0;}return *done==1;}
static uint64_t num(const char *v,int *ok){char*e=NULL;uint64_t n=strtoull(v,&e,10);if(!v[0]||v[0]=='-'||!e||*e)*ok=0;return n;}
int main(int argc,char **argv){
 /* path dev ino pid start serial sink-index old new */
 if(argc!=10||geteuid()!=getuid()||getuid()==0)return 2;
 alarm(7);
 int ok=1;uint64_t dev=num(argv[2],&ok),ino=num(argv[3],&ok),pid=num(argv[4],&ok),serial=num(argv[6],&ok),sink=num(argv[7],&ok),old=num(argv[8],&ok),new=num(argv[9],&ok);
 if(!ok||pid==0||pid>INT32_MAX||serial>=UINT32_MAX||sink>=UINT32_MAX||old>1||new>1||old==new||!same_peer(argv[1],dev,ino,(long)pid,argv[5]))return 3;
 struct state s={.index=serial,.sink=sink,.serial=argv[6],.oldmute=old,.newmute=new};
 s.loop=pa_mainloop_new();if(!s.loop)return 4;s.ctx=pa_context_new(pa_mainloop_get_api(s.loop),"Aurvi Mind");if(!s.ctx)return 4;
 pa_context_set_state_callback(s.ctx,on_state,&s);char server[256];if(snprintf(server,sizeof(server),"unix:%s",argv[1])>=(int)sizeof(server))return 3;
 if(pa_context_connect(s.ctx,server,PA_CONTEXT_NOAUTOSPAWN,NULL)<0||!pump(&s,&s.state_ready)||!same_peer(argv[1],dev,ino,(long)pid,argv[5]))return 3;
 pa_operation*op=pa_context_get_server_info(s.ctx,on_server,&s);if(!op||!pump(&s,&s.server_seen)||!s.server_ok)return 3;pa_operation_unref(op);
 op=pa_context_get_sink_input_info(s.ctx,s.index,on_info,&s);if(!op||!pump(&s,&s.info_seen)||!s.info_ok||!same_peer(argv[1],dev,ino,(long)pid,argv[5]))return 3;pa_operation_unref(op);
 /* If that connection dies it is never reconnected to another server. */
 op=pa_context_set_sink_input_mute(s.ctx,s.index,s.newmute,on_ack,&s);
 if(!op||!pump(&s,&s.ack_seen)||!s.ack_ok)return 5;
 pa_operation_unref(op);
 pa_context_disconnect(s.ctx);pa_context_unref(s.ctx);pa_mainloop_free(s.loop);return 0;
}
