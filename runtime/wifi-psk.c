/* WPA2 derivation and a private resolver namespace for the Wi-Fi CONNECT proxy. */
#define _GNU_SOURCE
#include <stdio.h>
#include <string.h>
#include <ctype.h>
#include <unistd.h>
#include <sched.h>
#include <sys/mount.h>
extern int PKCS5_PBKDF2_HMAC_SHA1(const char *,int,const unsigned char *,int,int,int,unsigned char *);
static void wipe(void *p,size_t n){volatile unsigned char *b=p;while(n--)*b++=0;}
int main(int argc,char **argv){
 if(argc>1){
  if(strcmp(argv[1],"--namespace-probe")&&strcmp(argv[1],"--proxy"))return 2;
  if(unshare(CLONE_NEWNS)){perror("private mount namespace");return 3;}
  if(!strcmp(argv[1],"--namespace-probe")){puts("private mount namespace available");return 0;}
  if(argc!=4||mount(NULL,"/",NULL,MS_REC|MS_PRIVATE,NULL)||mount(argv[2],"/etc/resolv.conf",NULL,MS_BIND,NULL)){perror("private resolver");return 3;}
  execl("/usr/bin/tinyproxy","tinyproxy","-d","-c",argv[3],(char*)0);return 3;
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
