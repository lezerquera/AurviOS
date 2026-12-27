#define _GNU_SOURCE
#include <alpm.h>
#include <alpm_list.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
#include <dirent.h>
#include <time.h>
#include <sched.h>
#include <sys/mount.h>
#include <errno.h>

static bool protected_pkg(const char *name) {
    static const char *prefixes[]={"plasma-","kwin-","linux-"};
    for (size_t i=0;i<sizeof prefixes/sizeof *prefixes;i++)
        if (!strncmp(name,prefixes[i],strlen(prefixes[i]))) return true;
    return !strcmp(name,"pacman") || !strcmp(name,"glibc") || !strcmp(name,"linux") || !strcmp(name,"kwin") ||
        !strcmp(name,"capsule-plasmoides-activos-candidate") ||
        !strcmp(name,"capsule-local-update-native") || !strcmp(name,"capsule-ai-integration-v2-candidate");
}
static bool eq(const char *a,const char *b) { return a && b && strcmp(a,b)==0; }


enum { MAX_REPOS=16 };
struct repo { char name[65], digest[65], signature[65]; bool optional; };
static bool digest_ok(const char *s) {
    return strlen(s)==64 && strspn(s,"0123456789abcdef")==64;
}
static bool get_line(FILE *in,char *line,size_t cap) {
    size_t n=0;
    for (;;) {
        const int c=fgetc(in);
        if(c=='\n') { line[n]='\0'; return n>0; }
        if(c==EOF || c==0 || n+1>=cap) return false;
        line[n++]=(char)c;
    }
}
static bool get_count(FILE *in,size_t low,size_t high,size_t *out) {
    char line[12];
    if(!get_line(in,line,sizeof line) || strspn(line,"0123456789")!=strlen(line)) return false;
    const unsigned long n=strtoul(line,NULL,10);
    if(n<low || n>high) return false;
    *out=(size_t)n;
    return true;
}
static bool repo_name(const char *s) {
    static const char letters[]="abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789";
    static const char alphabet[]="abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_+-";
    return *s && strchr(letters,*s) && strlen(s)<65 && strspn(s,alphabet)==strlen(s);
}
static const struct repo *lookup(const struct repo *repos,size_t n,const char *name) {
    for(size_t i=0;i<n;i++) if(eq(repos[i].name,name)) return &repos[i];
    return NULL;
}
static bool read_repos(FILE *in,struct repo repos[MAX_REPOS],size_t *nr) {
    char line[220];
    if(!get_line(in,line,sizeof line) || !eq(line,"CAPSULE-ALPM-V3") ||
       !get_count(in,3,MAX_REPOS,nr)) return false;
    size_t baseline=0;
    static const char *stock[]={"core","extra","capsule"};
    for(size_t i=0;i<*nr;i++) {
        if(!get_line(in,line,sizeof line)) return false;
        char *tail=line;
        const char *name=strsep(&tail,"|"), *policy=strsep(&tail,"|");
        const char *dbhash=strsep(&tail,"|"), *sighash=strsep(&tail,"|");
        if(tail || !name || !policy || !dbhash || !sighash ||
           !repo_name(name) || lookup(repos,i,name) || !digest_ok(dbhash)) return false;
        bool optional=eq(name,"core")||eq(name,"extra");
        bool known=optional||eq(name,"capsule");
        if(known && (baseline>=3 || !eq(name,stock[baseline++]))) return false;
        if(!eq(policy,optional?"optional":"required") ||
           (!digest_ok(sighash) && !(optional&&eq(sighash,"-")))) return false;
        strcpy(repos[i].name,name); strcpy(repos[i].digest,dbhash);
        strcpy(repos[i].signature,sighash); repos[i].optional=optional;
    }
    return baseline==3;
}
static bool index_equal(const char *db,const char *repo,const char *suffix,const char *expected) {
    char path[400];
    int len=snprintf(path,sizeof path,"%s/sync/%s%s",db,repo,suffix);
    if(len<0 || (size_t)len>=sizeof path) return false;
    struct stat st;
    if(eq(expected,"-")) return lstat(path,&st)!=0 && errno==ENOENT;
    if(lstat(path,&st) || !S_ISREG(st.st_mode) || st.st_uid!=0 || (st.st_mode&0222)) return false;
    char *observed=alpm_compute_sha256sum(path);
    bool same=eq(observed,expected);
    free(observed);
    return same;
}
static bool indexes_equal(const char *db,const struct repo *repos,size_t nr) {
    for(size_t i=0;i<nr;i++) {
        if(!index_equal(db,repos[i].name,".db",repos[i].digest) ||
           !index_equal(db,repos[i].name,".db.sig",repos[i].signature)) return false;
    }
    return true;
}
struct row {
    char *repo,*name,*before,*after,*file,*digest,*signature;
    bool matched;
};
static void logs(void *ctx,alpm_event_t *ev) {
    (void)ctx;
    if(ev->type==ALPM_EVENT_PACKAGE_OPERATION_START || ev->type==ALPM_EVENT_PACKAGE_OPERATION_DONE) {
        alpm_pkg_t *p=ev->package_operation.newpkg;
        if(p) printf("%s %s %s\n",ev->type==ALPM_EVENT_PACKAGE_OPERATION_START ? "INSTALL_START" : "INSTALLED",alpm_pkg_get_name(p),alpm_pkg_get_version(p));
    }
    if(ev->type==ALPM_EVENT_HOOK_RUN_START) printf("HOOK_START %s\n",ev->hook_run.name);
    if(ev->type==ALPM_EVENT_HOOK_RUN_DONE) printf("HOOK_DONE %s\n",ev->hook_run.name);
}
int main(int argc,char **argv) {
    bool preview=argc==3 && eq(argv[2],"preview");
    if(geteuid()!=0 || (argc!=2 && !preview) || strlen(argv[1])!=32 ||
       strspn(argv[1],"0123456789abcdef")!=32) return 64;
    setvbuf(stdout,NULL,_IOLBF,0);
    struct repo repos[MAX_REPOS]={0};
    size_t nr=0,target_count=0;
    if(!read_repos(stdin,repos,&nr) || !get_count(stdin,1,500,&target_count)) return 64;
    struct row rows[500]={0};
    char input[500][700];
    size_t n=0;
    while(n<(size_t)target_count) {
        if(!get_line(stdin,input[n],sizeof input[n])) return 64;
        char *p=input[n];
        char *repo=strsep(&p,"|"), *name=strsep(&p,"|"), *before=strsep(&p,"|");
        char *after=strsep(&p,"|"), *file=strsep(&p,"|"), *dbhash=strsep(&p,"|"), *sighash=strsep(&p,"|");
        struct row row={repo,name,before,after,file,dbhash,sighash,false};
        if(p || !row.repo || !lookup(repos,nr,row.repo) || !row.name || !*row.name ||
           !row.before || !*row.before || !row.after || !*row.after ||
           !row.file || !*row.file || eq(row.file,".") || eq(row.file,"..") ||
           strchr(row.file,'/') || strlen(row.file)>250 ||
           !row.digest || !digest_ok(row.digest) || !row.signature || !digest_ok(row.signature)) return 64;
        for(size_t j=0;j<n;j++) if(eq(row.name,rows[j].name)) {return 64;}
        rows[n++]=row;
    }
    const char *root="/", *db="/var/lib/pacman", *key="/etc/pacman.d/gnupg";
    char preview_key[165];
    if(preview) {
        snprintf(preview_key,sizeof preview_key,"/var/lib/capsule/local-update/operations/%s/preview-gpg",argv[1]);
        key=preview_key;
    }
    const char *lock="/var/lib/pacman/db.lck";
    char cache[140],server[150];
    snprintf(cache,sizeof cache,"/var/lib/capsule/local-update/operations/%s/files",argv[1]);
    snprintf(server,sizeof server,"file://%s",cache);
    char snapshots[160];
    snprintf(snapshots,sizeof snapshots,"/var/lib/capsule/local-update/operations/%s/sync",argv[1]);
    /* Only the sync indexes differ. The installed DB and native ALPM lock remain shared. */
    if(unshare(CLONE_NEWNS) || mount(NULL,"/",NULL,MS_REC|MS_PRIVATE,NULL) ||
       mount(snapshots,"/var/lib/pacman/sync",NULL,MS_BIND,NULL) ||
       mount(NULL,"/var/lib/pacman/sync",NULL,MS_BIND|MS_REMOUNT|MS_RDONLY,NULL)) {
        perror("No hay aislamiento de los índices de ALPM");
        return 45;
    }
    alpm_errno_t e;
    alpm_handle_t *h=alpm_initialize(root,db,&e);
    if(!h) return 41;
    alpm_list_t *detail=NULL;
    int result=42;
    bool active=false;
    if(alpm_option_set_checkspace(h,1) || alpm_option_set_eventcb(h,logs,NULL) ||
       alpm_option_set_logfile(h,preview?"/dev/null":"/var/log/pacman.log") ||
       alpm_option_add_hookdir(h,"/etc/pacman.d/hooks/") ||
       alpm_option_add_cachedir(h,cache) ||
       alpm_option_add_architecture(h,"x86_64") ||
       alpm_option_set_gpgdir(h,key)) goto end;
    const int strict=ALPM_SIG_PACKAGE | ALPM_SIG_DATABASE;
    for(size_t i=0;i<nr;i++) {
        int level=strict | (repos[i].optional ? ALPM_SIG_DATABASE_OPTIONAL : 0);
        alpm_db_t *registered=alpm_register_syncdb(h,repos[i].name,level);
        if(!registered || alpm_db_add_server(registered,server)) goto end;
    }
    if(!eq(lock,alpm_option_get_lockfile(h))) goto end;
    if(alpm_trans_init(h,0)) {fprintf(stderr,"ALPM: no se adquirió el bloqueo\n");result=48;goto end;}
    active=true;
    if(access(lock,F_OK)!=0) goto end;
    if(!indexes_equal(db,repos,nr)) {result=45;fputs("INDICE CAMBIADO ANTES DE PREPARAR\n",stderr);goto end;}
    if(alpm_sync_sysupgrade(h,0) || alpm_trans_prepare(h,&detail)) goto end;
    if(!indexes_equal(db,repos,nr)) {result=45;fputs("INDICE CAMBIADO DURANTE LA PREPARACION\n",stderr);goto end;}
    size_t count=alpm_list_count(alpm_trans_get_add(h)),removals=alpm_list_count(alpm_trans_get_remove(h));
    printf("BAJO_LOCK_ALPM altas=%zu bajas=%zu\n",count,removals);
    fflush(stdout);
    if(removals) { result=49; fputs("NO SE ADMITEN BAJAS O SUSTITUCIONES\n",stderr); goto end; }
    if(count!=n) { result=43; fputs("EL CONJUNTO RESUELTO NO COINCIDE\n",stderr); goto end; }
    for(alpm_list_t *i=alpm_trans_get_add(h);i;i=i->next) {
        alpm_pkg_t *pkg=i->data;
        alpm_db_t *repo=alpm_pkg_get_db(pkg);
        if(!repo) goto end;
        const char *name=alpm_pkg_get_name(pkg);
        alpm_pkg_t *installed=alpm_db_get_pkg(alpm_get_localdb(h),name);
        const char *before=installed?alpm_pkg_get_version(installed):"-";
        if(protected_pkg(name)) {result=47; fprintf(stderr,"BASE/ABI PROTEGIDA: %s\n",name);goto end;}
        for(size_t j=0;j<n;j++)
            if(!rows[j].matched && eq(name,rows[j].name) && eq(before,rows[j].before) &&
               eq(alpm_db_get_name(repo),rows[j].repo) && eq(alpm_pkg_get_version(pkg),rows[j].after) &&
               eq(alpm_pkg_get_filename(pkg),rows[j].file) && eq(alpm_pkg_get_sha256sum(pkg),rows[j].digest))
                rows[j].matched=true;
    }
    for(size_t j=0;j<n;j++) if(!rows[j].matched) {result=43; fputs("DIVERGENCIA DE PAQUETE, VERSION O HUELLA\n",stderr);goto end;}
    for(size_t j=0;j<n;j++) {
        if(strchr(rows[j].file,'/') || strlen(rows[j].file)>250) {result=45;goto end;}
        char path[400],sig[410];
        snprintf(path,sizeof path,"%s/%s",cache,rows[j].file);
        snprintf(sig,sizeof sig,"%s.sig",path);
        struct stat st;
        if(lstat(path,&st)||!S_ISREG(st.st_mode)||st.st_uid!=0||st.st_mode&0222 ||
           lstat(sig,&st)||!S_ISREG(st.st_mode)||st.st_uid!=0||st.st_mode&0222) {result=45;goto end;}
        char *hash=alpm_compute_sha256sum(path);
        char *signature=alpm_compute_sha256sum(sig);
        bool same=eq(hash,rows[j].digest) && eq(signature,rows[j].signature);
        free(hash); free(signature);
        if(!same) {result=45;goto end;}
        alpm_pkg_t *validated=NULL;
        if(alpm_pkg_load(h,path,1,ALPM_SIG_PACKAGE,&validated)!=0 || !validated) goto end;
        same=eq(alpm_pkg_get_name(validated),rows[j].name) && eq(alpm_pkg_get_version(validated),rows[j].after);
        alpm_pkg_free(validated);
        if(!same) {result=43;goto end;}
    }
    puts("READY_EXACT_LOCK_HELD");
    fflush(stdout);
    if(preview) {result=46;goto end;}
    char response[64],extra_char;
    unsigned long long deadline=0;
    if(!fgets(response,sizeof response,stdin) ||
       sscanf(response,"COMMIT_ONE_CONSUMED_CLAIM %llu %c",&deadline,&extra_char)!=1) {
        result=46;goto end;
    }
    if(!indexes_equal(db,repos,nr)) {result=45;goto end;}
    struct timespec now;
    if(clock_gettime(CLOCK_BOOTTIME,&now)) goto end;
    unsigned long long observed=(unsigned long long)now.tv_sec*1000000000ULL+(unsigned long long)now.tv_nsec;
    if(deadline<=observed || deadline-observed>900000000000ULL) {result=45; goto end;}
    if(alpm_trans_commit(h,&detail)) goto end;
    result=0;
    puts("ONE_ALPM_COMMIT_RETURNED_SUCCESS");
end:
    if(result==42) fprintf(stderr,"ALPM: %s\n",alpm_strerror(alpm_errno(h)));
    if (detail) alpm_list_free(detail);
    if(active && alpm_trans_release(h)) result=44;
    alpm_release(h);
    return result;
}
