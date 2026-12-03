/* Private NAS BWP observer; configured cells, not scheduling activity.
 * Wire schema: nr-nas-schema-provenance.json / nr_bwp_decode.py, verified
 * against the device libqmiservices.so encoder. No radio or NV setters.
 * The consumer MUST bound timestamp age and match current serving ARFCNs.
 */
#define _POSIX_C_SOURCE 200809L
#include <sys/socket.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <poll.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <time.h>
#include <signal.h>
#include <errno.h>
#include <limits.h>

struct qa { unsigned short family; uint32_t node, port; };
struct reader { const unsigned char *p; size_t n,o; int bad; };
struct cell { uint32_t arfcn; unsigned pci,band,scs,prb; int carrier; };
static volatile sig_atomic_t stopped;
static void stop(int n) { (void)n; stopped=1; }
static uint32_t take(struct reader *r,unsigned n) {
 if(r->bad||r->o+n>r->n){r->bad=1;return 0;}
 uint32_t v=0;for(unsigned i=0;i<n;i++)v|=(uint32_t)r->p[r->o++]<<(8*i);return v;
}
static unsigned u16(const unsigned char *p){return p[0]|((unsigned)p[1]<<8);}
static int nested(struct reader*r,int bwp,unsigned *scs,unsigned *prb){
 unsigned count=take(r,1);if(count>5){r->bad=1;return 0;}
 for(unsigned i=0;i<count;i++){
  take(r,bwp?1:2);unsigned spacing=take(r,4);unsigned width=take(r,bwp?4:2);
  if(i==0&&scs&&prb){*scs=spacing;*prb=width;}
 }return count;
}
static int decode(const unsigned char *p,size_t n,struct cell cells[8],unsigned *count){
 struct reader r={p,n,0,0};*count=take(&r,1);if(*count>8)return 0;
 for(unsigned i=0;i<*count;i++){
  struct cell *c=&cells[i];memset(c,0,sizeof(*c));c->pci=take(&r,2);
  c->arfcn=take(&r,4);take(&r,4);c->band=take(&r,2);
  c->carrier=nested(&r,0,&c->scs,&c->prb)==1;
  nested(&r,1,0,0);take(&r,4);take(&r,2);nested(&r,0,0,0);nested(&r,1,0,0);
 }return !r.bad&&r.o==r.n;
}
/* Reject duplicate TLVs and malformed framing before exposing any payload. */
static int tlvs(const unsigned char*p,size_t n,unsigned wanted,const unsigned char **value,size_t *length){
 unsigned char seen[256]={0};size_t o=0;*value=0;*length=0;
 while(o<n){if(n-o<3)return 0;unsigned t=p[o],l=u16(p+o+1);o+=3;
  if(seen[t]++||l>n-o)return 0;if(t==wanted){*value=p+o;*length=l;}o+=l;
 }return 1;
}
static int publish(const char*path,const char*temp,const struct cell*c,unsigned count){
 int fd=open(temp,O_WRONLY|O_CREAT|O_EXCL|O_CLOEXEC|O_NOFOLLOW,0600);if(fd<0)return 0;
 FILE*f=fdopen(fd,"w");if(!f){close(fd);unlink(temp);return 0;}
 int ok=fprintf(f,"{\"timestamp\":%lld,\"cells\":[",(long long)time(0))>=0;
 static const unsigned khz[]={15,30,60,120,240};
 for(unsigned i=0;i<count;i++){
  ok&=fprintf(f,"%s{\"arfcn\":%u,\"pci\":%u,\"band_enum\":%u,\"scs_khz\":",i?",":"",c[i].arfcn,c[i].pci,c[i].band)>=0;
  if(c[i].carrier&&c[i].scs<5)ok&=fprintf(f,"%u",khz[c[i].scs])>=0;else ok&=fputs("null",f)>=0;
  ok&=fputs(",\"bandwidth_prb\":",f)>=0;
  if(c[i].carrier)ok&=fprintf(f,"%u",c[i].prb)>=0;else ok&=fputs("null",f)>=0;
  ok&=fputc('}',f)!=EOF;
 }ok&=fputs("]}\n",f)>=0;
 if(fflush(f)||ferror(f))ok=0;if(ok&&fsync(fd))ok=0;if(fclose(f))ok=0;
 if(ok&&rename(temp,path)==0)return 1;unlink(temp);return 0;
}
static int number(const char*s,uint32_t*v){char*e;errno=0;unsigned long long x=strtoull(s,&e,10);if(!*s||*s=='-'||*s=='+'||*e||errno||x>UINT32_MAX)return 0;*v=(uint32_t)x;return 1;}
static double monotonic(void){struct timespec t;if(clock_gettime(CLOCK_MONOTONIC,&t))return -1;return t.tv_sec+t.tv_nsec/1e9;}
#ifndef NR_BWP_TEST
int main(int argc,char**argv){
 uint32_t node,port;if(argc!=4||getuid()!=0||!number(argv[1],&node)||!number(argv[2],&port))return 1;
 /* Do not retain CGI/shell response pipes when launched in the background. */
 int nullfd=open("/dev/null",O_RDWR|O_CLOEXEC);if(nullfd<0)return 1;
 for(int i=0;i<3;i++)if(dup2(nullfd,i)<0){if(nullfd>2)close(nullfd);return 1;}
 if(nullfd>2)close(nullfd);
 char lock[PATH_MAX],temp[PATH_MAX];if(snprintf(lock,sizeof(lock),"%s.lock",argv[3])>=(int)sizeof(lock)||snprintf(temp,sizeof(temp),"%s.tmp.%ld",argv[3],(long)getpid())>=(int)sizeof(temp))return 1;
 int lf=open(lock,O_RDWR|O_CREAT|O_CLOEXEC|O_NOFOLLOW,0600);if(lf<0)return 2;
 if(flock(lf,LOCK_EX|LOCK_NB)){int busy=errno==EWOULDBLOCK;close(lf);return busy?0:2;}
 int fd=socket(42,SOCK_DGRAM|SOCK_CLOEXEC,0),rc=3,ack=0;struct qa a={42,node,port};
 signal(SIGTERM,stop);signal(SIGINT,stop);signal(SIGHUP,SIG_IGN);
 if(fd<0||connect(fd,(void*)&a,sizeof(a)))goto done;
 unsigned char req[]={0,1,0,3,0,4,0,0x5d,1,0,1};
 if(send(fd,req,sizeof(req),0)!=(ssize_t)sizeof(req))goto done;
 double start=monotonic();if(start<0)goto done;rc=0;
 while(!stopped){double now=monotonic();if(now<0||now-start>=60)break;if(!ack&&now-start>=5){rc=4;break;}
  struct pollfd pfd={fd,POLLIN,0};int pr=poll(&pfd,1,500);if(pr<0){if(errno==EINTR)continue;rc=3;break;}if(!pr)continue;
  if(pfd.revents&(POLLERR|POLLHUP|POLLNVAL)){rc=3;break;}
  unsigned char b[16384];ssize_t n=recv(fd,b,sizeof(b),MSG_TRUNC);if(n<7||n>(ssize_t)sizeof(b)||u16(b+5)!=(unsigned)n-7)continue;
  const unsigned char*v;size_t len;
  if(b[0]==2&&u16(b+1)==1&&u16(b+3)==3){
   if(!tlvs(b+7,n-7,2,&v,&len)||!v||len!=4||u16(v)||u16(v+2)){rc=4;break;}ack=1;
  }else if(ack&&b[0]==4&&u16(b+3)==0x13f){
   struct cell cells[8];unsigned count;
   if(tlvs(b+7,n-7,0x10,&v,&len)&&v&&decode(v,len,cells,&count))publish(argv[3],temp,cells,count);
  }
 }
done:
 if(fd>=0)close(fd);unlink(temp);flock(lf,LOCK_UN);close(lf);return rc;
}
#endif
