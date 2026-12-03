/* Read-only NAS/UIM QRTR transport. Only the public query IDs listed below exist.
 * Protocol: Linux qrtr.h and libqmi data/qmi-service-nas.json.
 * No register/indication request, arbitrary message, setter or NV operation.
 */
#include <sys/socket.h>
#include <sys/types.h>
#include <poll.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <errno.h>
#include <time.h>
#ifndef AF_QIPCRTR
#define AF_QIPCRTR 42
#endif
struct qrtr_address { unsigned short family; uint32_t node; uint32_t port; };
static unsigned u16(const unsigned char *p) { return (unsigned)p[0] | ((unsigned)p[1]<<8); }
static int number(const char *text, uint32_t *value) {
    if (!*text) return 0;
    for (const char *p=text; *p; ++p) if (*p<'0'||*p>'9') return 0;
    errno=0; char *end; unsigned long n=strtoul(text,&end,10);
    if (errno||*end||n>0xffffffffUL) return 0;
    *value=(uint32_t)n; return 1;
}
static int fail(const char *reason) { fprintf(stderr,"qmi-read: %s\n",reason); return 1; }
int main(int argc,char **argv) {
    if (argc!=4 || getuid()!=0) return fail("root query NODE PORT required");
    unsigned id,radio=0;
    if (!strcmp(argv[1],"rf")) id=0x31;
    else if (!strcmp(argv[1],"signal")) id=0x4f;
    else if (!strcmp(argv[1],"cell")) id=0x43;
    else if (!strcmp(argv[1],"ca")) id=0xac;
    else if (!strcmp(argv[1],"rx-lte")) {id=0x5a;radio=8;}
    else if (!strcmp(argv[1],"nr-ca")) id=0x15c;
    else if (!strcmp(argv[1],"arfcn")) id=0xd2;
    else if (!strcmp(argv[1],"uim-slots")) id=0x47;
    else if (!strcmp(argv[1],"uim-mapping")) id=0x63;
    else if (!strcmp(argv[1],"rx-nr")) {id=0x5a;radio=12;}
    else return fail("query is not in the read-only allowlist");
    struct qrtr_address target={.family=AF_QIPCRTR};
    if (!number(argv[2],&target.node)||!number(argv[3],&target.port)||!target.port||target.port==0xfffffffeU) return fail("invalid endpoint");
    int fd=socket(AF_QIPCRTR,SOCK_DGRAM|SOCK_CLOEXEC,0);
    if (fd<0) return fail("socket unavailable");
    if (connect(fd,(struct sockaddr*)&target,sizeof(target))) {close(fd);return fail("endpoint unavailable");}
    unsigned char request[11]={0,1,0,(unsigned char)id,(unsigned char)(id>>8),0,0,1,1,0,0};
    size_t size=7;
    if (radio) {request[5]=4;request[10]=(unsigned char)radio;size=11;}
    if (send(fd,request,size,0)!=(ssize_t)size) {close(fd);return fail("request not sent");}
    unsigned char response[16384]; ssize_t length=-1;
    struct timespec started,now; clock_gettime(CLOCK_MONOTONIC,&started);
    for (;;) {
        clock_gettime(CLOCK_MONOTONIC,&now);
        long elapsed=(now.tv_sec-started.tv_sec)*1000+(now.tv_nsec-started.tv_nsec)/1000000;
        if (elapsed>=2000) {close(fd);return fail("query timeout");}
        struct pollfd ready={.fd=fd,.events=POLLIN};
        int status=poll(&ready,1,(int)(2000-elapsed));
        if (status<0&&errno==EINTR) continue;
        if (status<=0||!(ready.revents&POLLIN)) {close(fd);return fail("query timeout or socket error");}
        length=recv(fd,response,sizeof(response),MSG_TRUNC);
        if (length<0&&errno==EINTR) continue;
        if (length<7 || length>(ssize_t)sizeof(response)) {close(fd);return fail("invalid packet size");}
        if (response[0]!=2||u16(response+1)!=1||u16(response+3)!=id) continue;
        break;
    }
    close(fd);
    if ((size_t)length!=7+u16(response+5)) return fail("invalid payload length");
    unsigned result=0xffff,error=0xffff; size_t offset=7;
    /* Validate the entire packet before emitting any JSON. */
    while (offset<(size_t)length) {
        if (offset+3>(size_t)length) return fail("truncated TLV");
        unsigned type=response[offset],n=u16(response+offset+1);offset+=3;
        if (offset+n>(size_t)length) return fail("truncated TLV value");
        if (type==2) {if(n!=4||result!=0xffff)return fail("invalid result TLV");result=u16(response+offset);error=u16(response+offset+2);}
        offset+=n;
    }
    if (result==0xffff) return fail("missing QMI result");
    printf("{\"success\":%s,\"message_id\":%u,\"qmi_result\":%u,\"qmi_error\":%u,\"tlvs\":[",result==0?"true":"false",id,result,error);
    offset=7; int first=1;
    while (offset<(size_t)length) {
        unsigned type=response[offset],n=u16(response+offset+1);offset+=3;
        if (!first) putchar(',');first=0;
        printf("{\"type\":%u,\"data\":[",type);
        for (unsigned i=0;i<n;++i) {if(i)putchar(',');printf("%u",response[offset+i]);}
        printf("]}");offset+=n;
    }
    printf("]}\n");return 0;
}
