#include <unistd.h>
#include <stdlib.h>
#include <string.h>
static int hex(const char *s,size_t n) {
  return s && strlen(s)==n && strspn(s,"0123456789abcdef")==n;
}
int main(int argc,char **argv) {
  if (geteuid()!=0||argc!=3||!hex(argv[1],32)||!hex(argv[2],64)||!getenv("PKEXEC_UID")) return 64;
  char *v[]={"/usr/bin/python","-I","/usr/lib/capsule/update/executor.py",argv[1],argv[2],NULL};
  execv(v[0],v);
  return 64;
}
