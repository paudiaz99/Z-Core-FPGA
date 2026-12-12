/* SPDX-License-Identifier: MIT */
#include <errno.h>
#include <fcntl.h>
#include <linux/input.h>
#include <poll.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/ioctl.h>
#include <unistd.h>
#include "include/zcore_touch_input.h"

int main(int argc, char **argv)
{
    int fd,limit=0,count=0;
    struct input_absinfo x,y;
    struct zcore_touch_input s={0};
    struct input_event events[32];
    char name[128]={0};
    if(argc<2 || argc>3) {
        fprintf(stderr,"usage: touch-events /dev/input/eventN [report-count]\n");return 1;
    }
    if(argc==3) limit=atoi(argv[2]);
    fd=open(argv[1],O_RDONLY|O_NONBLOCK);
    if(fd<0) {perror(argv[1]);return 1;}
    if(ioctl(fd,EVIOCGABS(ABS_X),&x)<0 || ioctl(fd,EVIOCGABS(ABS_Y),&y)<0) {
        perror("touch axes");close(fd);return 1;
    }
    ioctl(fd,EVIOCGNAME(sizeof(name)),name);
    printf("%s: X=%d..%d Y=%d..%d; press panel corners/center to inspect calibration\n",
           name,x.minimum,x.maximum,y.minimum,y.maximum);
    while(!limit || count<limit) {
        struct pollfd p={.fd=fd,.events=POLLIN};
        ssize_t n;
        int i,r=poll(&p,1,30000);
        if(r<0 && errno==EINTR) continue;
        if(r<=0) {fprintf(stderr,"no touch report within 30 seconds\n");break;}
        n=read(fd,events,sizeof(events));
        if(n<0 && (errno==EINTR || errno==EAGAIN)) continue;
        if(n<=0 || n%sizeof(events[0])) {fprintf(stderr,"touch device disconnected\n");break;}
        for(i=0;i<n/(ssize_t)sizeof(events[0]);i++) {
            r=zcore_touch_feed(&s,&events[i]);
            if(r==2) {
                fprintf(stderr,"SYN_DROPPED: restart capture for a fresh calibrated trace\n");
                close(fd);return 1;
            }
            if(r==1) {printf("x=%d y=%d down=%d\n",s.x,s.y,s.down);fflush(stdout);count++;}
            if(limit && count>=limit) break;
        }
    }
    close(fd);return (limit && count<limit)?1:0;
}
