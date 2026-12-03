/* WPA2 derivation and a private resolver namespace for the Wi-Fi CONNECT proxy. */
#define _GNU_SOURCE
#include <stdio.h>
#include <string.h>
#include <ctype.h>
#include <unistd.h>
#include <sched.h>
#include <sys/mount.h>
#include <stdlib.h>
#include <limits.h>
#include <fcntl.h>
#include <errno.h>
#ifndef QM_RESOLV_LINK
#define QM_RESOLV_LINK "/etc/resolv.conf"
#endif
#ifndef QM_RESOLV_DIR
#define QM_RESOLV_DIR "/tmp/resolv.conf.d"
#endif
#ifndef QM_RESOLV_FILE
#define QM_RESOLV_FILE QM_RESOLV_DIR "/resolv.conf.auto"
#endif
#ifndef QM_TINYPROXY
#define QM_TINYPROXY "/usr/bin/tinyproxy"
#endif
extern int PKCS5_PBKDF2_HMAC_SHA1(const char *,int,const unsigned char *,int,int,int,unsigned char *);
static void wipe(void *p,size_t n){volatile unsigned char *b=p;while(n--)*b++=0;}
/* Protect the parent directory: a file bind mount loses its name when the
 * firmware atomically replaces resolv.conf.auto during a SIM transition. */
static int private_resolver(const char *source){
 char target[PATH_MAX];char buf[4096];int in=-1,out=-1,rc=-1;ssize_t n;
 if(!realpath(QM_RESOLV_LINK,target)||strcmp(target,QM_RESOLV_FILE)){errno=EINVAL;return -1;}
 in=open(source,O_RDONLY|O_CLOEXEC|O_NOFOLLOW);if(in<0)return -1;
 if(mount(NULL,"/",NULL,MS_REC|MS_PRIVATE,NULL)||
    mount("tmpfs",QM_RESOLV_DIR,"tmpfs",MS_NOSUID|MS_NODEV|MS_NOEXEC,"mode=0700,size=64k"))goto done;
 out=open(QM_RESOLV_FILE,O_WRONLY|O_CREAT|O_EXCL|O_CLOEXEC|O_NOFOLLOW,0600);if(out<0)goto done;
 while((n=read(in,buf,sizeof(buf)))!=0){
  if(n<0){if(errno==EINTR)continue;goto done;}
  for(ssize_t at=0;at<n;){ssize_t w=write(out,buf+at,(size_t)(n-at));if(w<0&&errno==EINTR)continue;if(w<=0)goto done;at+=w;}
 }
 if(close(out)){out=-1;goto done;}out=-1;
 if(mount(NULL,QM_RESOLV_DIR,NULL,MS_REMOUNT|MS_RDONLY|MS_NOSUID|MS_NODEV|MS_NOEXEC,NULL))goto done;
 rc=0;
done:if(in>=0)close(in);if(out>=0)close(out);return rc;
}
int main(int argc,char **argv){
 if(argc>1){
  if(strcmp(argv[1],"--namespace-probe")&&strcmp(argv[1],"--proxy"))return 2;
  if(unshare(CLONE_NEWNS)){perror("private mount namespace");return 3;}
  if(!strcmp(argv[1],"--namespace-probe")){puts("private mount namespace available");return 0;}
  if(argc!=4||private_resolver(argv[2])){perror("private resolver");return 3;}
  execl(QM_TINYPROXY,"tinyproxy","-d","-c",argv[3],(char*)0);return 3;
 }
 char ssid[34]={0},password[66]={0};unsigned char key[32]={0};int rc=2;
 if(!fgets(ssid,sizeof(ssid),stdin)||!strchr(ssid,'\n'))goto out;
 ssid[strcspn(ssid,"\n")]=0;size_t sn=strlen(ssid);
 if(!sn||sn>32)goto out;
 for(size_t i=0;i<sn;i++)if((unsigned char)ssid[i]<32||ssid[i]==127)goto out;
 if(!fgets(password,sizeof(password),stdin)||!strchr(password,'\n'))goto out;
 password[strcspn(password,"\n")]=0;size_t pn=strlen(password);
 if(pn==64){for(size_t i=0;i<pn;i++)if(!isxdigit((unsigned char)password[i]))goto out;for(size_t i=0;i<pn;i++)putchar(tolower((unsigned char)password[i]));putchar('\n');rc=0;goto out;}
 if(pn<8||pn>63)goto out;
 for(size_t i=0;i<pn;i++)if((unsigned char)password[i]<32||(unsigned char)password[i]>126)goto out;
 if(PKCS5_PBKDF2_HMAC_SHA1(password,(int)pn,(unsigned char*)ssid,(int)sn,4096,32,key)!=1)goto out;
 for(size_t i=0;i<sizeof(key);i++)printf("%02x",key[i]);putchar('\n');rc=0;
out:wipe(password,sizeof(password));wipe(key,sizeof(key));return rc;
}
