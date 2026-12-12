/* SPDX-License-Identifier: GPL-2.0-only */
/* Small no-MMU counting frontend to Linux perf_event_open, not upstream perf. */
#define _GNU_SOURCE
#include <errno.h>
#include <linux/perf_event.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

static const struct { const char *name; unsigned csr; } events[] = {
    {"cycles",0}, {"instructions",2}, {"icache-hits",3}, {"dcache-hits",4},
    {"load-requests",5}, {"store-requests",6}, {"branch-misses",7},
    {"pipeline-flushes",8}, {"icache-misses",9}, {"memory-fetches",10},
    {"uncached-accesses",11}, {"dcache-misses",12},
    /* Memory system: occupancy events add the loads or lines in use every cycle */
    {"mshr-load-occupancy",13}, {"mshr-full-stalls",14},
    {"mshr-line-occupancy",15}, {"mshr-filled",16}, {"mshr-store-waits",17},
    {"mshr-wb-waits",18}, {"mshr-bus-waits",19},
    {"bus-lfb-inflight",20}, {"bus-lfb-requests",21},
    {"bus-ifetch-inflight",22}, {"bus-ifetch-requests",23},
    {"bus-dread-inflight",24}, {"bus-dread-requests",25},
    {"bus-write-inflight",26}, {"bus-write-requests",27},
    {"bus-ar-stalls",28}, {"bus-single-waits",29},
    {"sdram-full-waits",30}, {"sdram-lcd-waits",31}
};
#define MEM_EVENTS "cycles,instructions,mshr-load-occupancy,mshr-full-stalls,mshr-line-occupancy," \
    "mshr-filled,mshr-store-waits,mshr-wb-waits,mshr-bus-waits,bus-lfb-inflight," \
    "bus-lfb-requests,bus-ifetch-inflight,bus-ifetch-requests,bus-dread-inflight," \
    "bus-dread-requests,bus-write-inflight,bus-write-requests,bus-ar-stalls," \
    "bus-single-waits,sdram-full-waits,sdram-lcd-waits"

/* Means per cycle (occupancy) and per request (Little's law: in flight /
 * requests = mean cycles each request spends on the bus). */
static double ratio(uint64_t a, uint64_t b) { return b ? (double)a / (double)b : 0.0; }
static void mem_summary(const uint64_t *v) {
    double c = (double)v[0];
    static const char *src[] = {"line fills (MSHR)", "I-side fetches", "D-side single", "writes"};
    if (!v[0]) return;
    fprintf(stderr, "\nMemory system, means over %llu cycles\n", (unsigned long long)v[0]);
    fprintf(stderr, "  MSHR      %.3f of 4 lines in use, %.3f with data waiting to be installed;\n"
                    "            %.3f of 16 loads waiting; a miss waited for an entry %.2f%% of cycles\n",
            v[15] / c, v[16] / c, v[13] / c, 100.0 * v[14] / c);
    fprintf(stderr, "            store waited behind a load %.2f%%, read held by the write buffer %.2f%%,\n"
                    "            read refused by the bus port %.2f%% of cycles\n",
            100.0 * v[17] / c, 100.0 * v[18] / c, 100.0 * v[19] / c);
    fprintf(stderr, "  Bus       %-18s %10s %12s %12s\n", "source", "in flight", "requests", "mean cycles");
    for (int i = 0; i < 4; i++)
        fprintf(stderr, "            %-18s %10.3f %12llu %12.1f\n", src[i], v[20 + 2*i] / c,
                (unsigned long long)v[21 + 2*i], ratio(v[20 + 2*i], v[21 + 2*i]));
    fprintf(stderr, "            %-18s %10.3f %12llu\n", "total", (v[20] + v[22] + v[24] + v[26]) / c,
            (unsigned long long)(v[21] + v[23] + v[25] + v[27]));
    fprintf(stderr, "            AR stalled %.2f%% of cycles; single-port request held back %.2f%%\n",
            100.0 * v[28] / c, 100.0 * v[29] / c);
    fprintf(stderr, "  SDRAM     CPU request waited: queue full %.2f%%, LCD request queued %.2f%% of cycles\n",
            100.0 * v[30] / c, 100.0 * v[31] / c);
}
static volatile sig_atomic_t interrupted;
static void on_signal(int sig) { interrupted = sig; }
static void usage(void) {
    puts("Z-Core count-only perf frontend (Linux perf_event_open)\n"
         "  perf list\n  perf stat [-a] [-u] [-e events | --mem] [--timeout milliseconds] -- command [args]\n"
         "Events: cycles,instructions,icache-hits,dcache-hits,load-requests,\n"
         "store-requests,branch-misses,pipeline-flushes,icache-misses,\n"
         "memory-fetches,uncached-accesses,dcache-misses and the memory-system\n"
         "events 13-31 listed by perf list (or cpu/event=N/, rHEX).\n"
         "--mem counts all memory-system events and prints occupancy, requests\n"
         "in flight per source and mean bus cycles per request.\n"
         "-u counts User-mode only (events 0-12); no hardware sampling. Without\n"
         "-a, the task measurement includes this frontend's launch/wait overhead.");
}
int main(int argc, char **argv) {
    int selected[32], fds[32], n=0, all=0, user_only=0, timeout=0, pos=2, status=0, mem=0;
    uint64_t values[32]={0};
    char *spec=NULL;
    if (argc<2 || !strcmp(argv[1],"--help")) { usage(); return argc<2; }
    if (!strcmp(argv[1],"list")) {
        for (unsigned i=0;i<sizeof(events)/sizeof(events[0]);i++)
            printf("%-20s cpu/event=%u/\n",events[i].name,events[i].csr);
        return 0;
    }
    if (strcmp(argv[1],"stat")) { usage(); return 1; }
    while (pos<argc) {
        if (!strcmp(argv[pos],"--")) { pos++; break; }
        if (!strcmp(argv[pos],"-a")) { all=1; pos++; }
        else if (!strcmp(argv[pos],"-u") || !strcmp(argv[pos],"--user")) { user_only=1; pos++; }
        else if (!strcmp(argv[pos],"-e") && pos+1<argc) { spec=argv[pos+1]; pos+=2; }
        else if (!strcmp(argv[pos],"--mem")) { spec=MEM_EVENTS; mem=1; pos++; }
        else if (!strcmp(argv[pos],"--timeout") && pos+1<argc) { timeout=atoi(argv[pos+1]); pos+=2; }
        else if (argv[pos][0]=='-') { usage(); return 1; }
        else break;
    }
    if (pos==argc && timeout<=0) { usage(); return 1; }
    char *copy=strdup(spec?spec:"cycles,instructions,branch-misses"), *save;
    for (char *s=strtok_r(copy,",",&save);s;s=strtok_r(NULL,",",&save)) {
        int found=-1; unsigned raw;
        for (unsigned i=0;i<sizeof(events)/sizeof(events[0]);i++)
            if (!strcmp(s,events[i].name)) found=i;
        if (sscanf(s,"cpu/event=%u/",&raw)==1 || (s[0]=='r' && sscanf(s+1,"%x",&raw)==1))
            for (unsigned i=0;i<sizeof(events)/sizeof(events[0]);i++)
                if (events[i].csr==raw) found=i;
        if (found<0 || n==32) { fprintf(stderr,"Unsupported event: %s\n",s); free(copy); return 1; }
        selected[n++]=found;
    }
    free(copy);
    if (!n) return 1;
    int opened=0;
    for (int i=0;i<n;i++) {
        struct perf_event_attr attr={0};
        attr.size=sizeof(attr); attr.type=PERF_TYPE_RAW;
        attr.config=events[selected[i]].csr; attr.disabled=1;
        attr.inherit=!all; attr.exclude_kernel=user_only;
        attr.read_format=PERF_FORMAT_TOTAL_TIME_ENABLED|PERF_FORMAT_TOTAL_TIME_RUNNING;
        fds[i]=syscall(__NR_perf_event_open,&attr,all?-1:0,all?0:-1,-1,0);
        if (fds[i]<0) {
            fprintf(stderr,"perf_event_open(%s): %s\n",events[selected[i]].name,strerror(errno));
            for (int j=0;j<opened;j++) close(fds[j]);
            return 1;
        }
        opened++;
    }
    struct timespec begin,end;
    clock_gettime(CLOCK_MONOTONIC,&begin);
    signal(SIGINT,on_signal); signal(SIGTERM,on_signal);
    for (int i=0;i<n;i++)
        if (ioctl(fds[i],PERF_EVENT_IOC_ENABLE,0)<0) { perror("enable"); return 1; }
    if (pos<argc) {
        pid_t child=vfork();
        if (child==0) { execvp(argv[pos],argv+pos); _exit(127); }
        if (child<0) { perror("vfork"); status=1; }
        else while (waitpid(child,&status,0)<0 && errno==EINTR) {
            if (interrupted) kill(child,interrupted);
        }
    } else {
        struct timespec delay={timeout/1000,(timeout%1000)*1000000L};
        while (!interrupted && nanosleep(&delay,&delay)<0 && errno==EINTR) {}
    }
    clock_gettime(CLOCK_MONOTONIC,&end);
    int failed=0;
    /* Stop every event before printing, so UART output cannot inflate
     * the counters that happen to be printed later. */
    for (int i=0;i<n;i++)
        if (ioctl(fds[i],PERF_EVENT_IOC_DISABLE,0)<0) {
            perror("disable"); failed=1;
        }
    for (int i=0;i<n;i++) {
        struct { uint64_t count,enabled,running; } result;
        if (read(fds[i],&result,sizeof(result))!=sizeof(result)) {
            perror("counter read"); failed=1;
        } else {
            fprintf(stderr,"%20llu  %-20s (running %llu / enabled %llu ns)\n",
                (unsigned long long)result.count,events[selected[i]].name,
                (unsigned long long)result.running,(unsigned long long)result.enabled);
            values[events[selected[i]].csr]=result.count;
        }
        close(fds[i]);
    }
    long long ns=(end.tv_sec-begin.tv_sec)*1000000000LL+end.tv_nsec-begin.tv_nsec;
    fprintf(stderr,"%lld.%03lld seconds elapsed\n",ns/1000000000LL,(ns/1000000LL)%1000);
    if (mem && !failed) mem_summary(values);
    if (failed) return 1;
    if (pos<argc) return WIFEXITED(status)?WEXITSTATUS(status):128+WTERMSIG(status);
    return status;
}
