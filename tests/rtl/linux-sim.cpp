#include "Vlinux_sim.h"
#include "verilated.h"
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <string>
#include <vector>

static std::vector<uint32_t> ram(64*1024*1024/4), rom(16384/4);
static uint64_t timer = 0, compare = ~uint64_t(0);
static uint32_t control = 0;
static uint64_t last_output = 0, cycle = 0;
static uint64_t tx_ready_cycle = 0;
static int rx_byte = -1;
static uint64_t next_rx_cycle = 0;
static std::vector<std::string> commands;
static std::string output_tail, input_line;
static bool commands_finished = false;
static size_t command_index = 0, input_index = 0;
static uint32_t read_word(uint32_t addr) {
    if (addr < 16384) return rom[addr/4];
    if (addr >= 0x10000000 && addr < 0x14000000) return ram[(addr-0x10000000)/4];
    if (addr == 0x04000008) return (cycle >= tx_ready_cycle ? 1 : 0) | (rx_byte >= 0 ? 4 : 0);
    if (addr == 0x04000004) { int c = rx_byte; rx_byte = -1; return c < 0 ? 0 : c; }
    if (addr == 0x04002000) return timer;
    if (addr == 0x04002004) return timer >> 32;
    if (addr == 0x04002008) return control;
    return 0;
}
static void write_word(uint32_t addr, uint32_t value, uint32_t strb) {
    if (addr >= 0x10000000 && addr < 0x14000000) {
        auto &word = ram[(addr-0x10000000)/4];
        for (unsigned i=0;i<4;i++) if (strb & (1<<i))
            word = (word & ~(255u<<(8*i))) | (value & (255u<<(8*i)));
    } else if (addr == 0x04000000) {
        putchar(value & 255); fflush(stdout); last_output = cycle;
        tx_ready_cycle = cycle + 4320;
        output_tail += char(value & 255);
        if (output_tail.size() > 80) output_tail.erase(0, output_tail.size()-80);
        bool prompt = output_tail.size() >= 3 && output_tail.substr(output_tail.size()-3) == " # ";
        bool login = output_tail.size() >= 13 && output_tail.substr(output_tail.size()-13) == "zcore login: ";
        if (prompt && !commands.empty() && input_line.empty() && command_index == commands.size())
            commands_finished = true;
        if ((prompt || login) && input_line.empty() && command_index < commands.size()) {
            input_line = commands[command_index++] + "\r";
            input_index = 0;
            next_rx_cycle = cycle + 1500000;
        }
    } else if (addr == 0x04002008) control = value;
    else if (addr == 0x0400200c) compare = (compare & 0xffffffff00000000ull) | value;
    else if (addr == 0x04002010) compare = (compare & 0xffffffffull) | (uint64_t(value)<<32);
}
static void load(const std::string &path, uint32_t offset) {
    std::ifstream file(path, std::ios::binary);
    if (!file) { fprintf(stderr,"Cannot open %s\n",path.c_str()); exit(1); }
    file.read(reinterpret_cast<char *>(ram.data())+offset, ram.size()*4-offset);
}
int main(int argc, char **argv) {
    Verilated::commandArgs(argc, argv);
    if (argc < 2) return 1;
    std::string dir = argv[1];
    load(dir+"/Image",0); load(dir+"/entry.bin",0x3fe0000); load(dir+"/zcore.dtb",0x3ff0000);
    rom[0] = 0x13fe02b7; rom[1] = 0x00028067;
    Vlinux_sim cpu;
    cpu.clk=0; cpu.rstn=0; cpu.mtip=0;
    cpu.awready=0;cpu.wready=0;cpu.bvalid=0;cpu.bid=0;cpu.arready=0;cpu.rvalid=0;cpu.rlast=0;cpu.rdata=0;cpu.rid=0;
    for(int i=0;i<10;i++) { cpu.clk=0;cpu.eval();cpu.clk=1;cpu.eval(); }
    cpu.rstn=1;
    bool have_aw=false, have_w=false, pending_read=false;
    uint32_t aw=0, wd=0, ws=0, read_addr=0;
    unsigned read_delay=0, read_left=0, write_left=0;
    uint8_t read_id=0, write_id=0;
    bool write_last=false;
    unsigned latency = argc>2 ? std::strtoul(argv[2],nullptr,0) : 3;
    uint64_t limit = argc>3 ? std::strtoull(argv[3],nullptr,0) : 2000000000;
    if (argc > 4) {
        std::ifstream input(argv[4]);
        if (!input) { fprintf(stderr,"Cannot open command file\n"); return 1; }
        std::string line;
        while (std::getline(input,line)) commands.push_back(line);
    }
    FILE *trace=fopen("sim-trace.log","w");
    for(cycle=0;cycle<limit;cycle++) {
        if (!input_line.empty() && rx_byte < 0 && cycle >= next_rx_cycle) {
            rx_byte = (unsigned char)input_line[input_index++];
            next_rx_cycle = cycle + 1500000;
            if (input_index == input_line.size()) input_line.clear();
        }
        cpu.clk=0;
        cpu.awready=!have_aw && !cpu.bvalid;
        cpu.wready=!have_w && !cpu.bvalid;
        cpu.arready=!pending_read && !cpu.rvalid;
        cpu.mtip=(control & 8) && timer>=compare;
        cpu.eval();
        bool take_aw=cpu.awvalid && cpu.awready, take_w=cpu.wvalid && cpu.wready;
        bool take_ar=cpu.arvalid && cpu.arready, take_r=cpu.rvalid && cpu.rready;
        bool take_b=cpu.bvalid && cpu.bready;
        uint32_t new_aw=cpu.awaddr,new_wd=cpu.wdata,new_ws=cpu.wstrb,new_ar=cpu.araddr;
        unsigned new_awlen=cpu.awlen,new_arlen=cpu.arlen;
        uint8_t new_awid=cpu.awid,new_arid=cpu.arid;
        bool new_wlast=cpu.wlast;
        if (cycle%1000000==0 || (cycle-last_output>5000000 && cycle%10000==0)) {
            fprintf(trace,"%llu pc=%08x ex=%08x ir=%08x addr=%08x st=%02x cause=%08x epc=%08x ra=%08x sp=%08x a0=%08x a1=%08x a2=%08x debug=%08x\n",
                (unsigned long long)cycle,cpu.pc,cpu.ex_pc,cpu.ir,cpu.mem_addr,cpu.state,cpu.cause,cpu.epc,cpu.ra,cpu.sp,cpu.a0,cpu.a1,cpu.a2,cpu.debug);
            fflush(trace);
        }
        cpu.clk=1;cpu.eval();
        if (control & 1) ++timer;
        if(take_b) cpu.bvalid=0;
        if(take_r) {
            cpu.rvalid=0;cpu.rlast=0;
            if (--read_left == 0) pending_read=false;
            else { read_addr+=4;read_delay=latency; }
        }
        if(take_aw) { aw=new_aw;write_id=new_awid;write_left=new_awlen+1;have_aw=true; }
        if(take_w) { wd=new_wd;ws=new_ws;write_last=new_wlast;have_w=true; }
        if(have_aw && have_w) {
            if (write_last != (write_left == 1)) {
                fprintf(stderr,"WLAST does not match AWLEN at %08x\n",aw);
                return 1;
            }
            write_word(aw,wd,ws);have_w=false;
            if (--write_left == 0) { have_aw=false;cpu.bid=write_id;cpu.bvalid=1; }
            else aw+=4;
        }
        if(take_ar) { read_addr=new_ar;read_id=new_arid;read_left=new_arlen+1;pending_read=true;read_delay=latency; }
        if(pending_read && !cpu.rvalid) {
            if (read_delay) --read_delay;
            else { cpu.rdata=read_word(read_addr);cpu.rid=read_id;cpu.rvalid=1;cpu.rlast=(read_left == 1); }
        }
        if (commands_finished) break;
        if(cycle-last_output>1000000000) { fprintf(stderr,"\nNo UART output for 1B cycles; inspect sim-trace.log\n");break; }
    }
    fclose(trace);cpu.final();
    if (!commands.empty() && !commands_finished) {
        fprintf(stderr, "Command sequence did not finish before the cycle limit\n");
        return 1;
    }
}
