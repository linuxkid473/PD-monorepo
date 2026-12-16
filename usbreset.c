#include <libusb-1.0/libusb.h>
#include <stdio.h>
#include <stdlib.h>
int main(int argc,char**argv){int v=strtol(argv[1],0,16),p=strtol(argv[2],0,16);libusb_context*c;libusb_init(&c);libusb_device_handle*h=libusb_open_device_with_vid_pid(c,v,p);if(!h){puts("nodev");return 1;}
int r=libusb_reset_device(h);printf("reset %d\n",r);libusb_close(h);libusb_exit(c);return 0;}
