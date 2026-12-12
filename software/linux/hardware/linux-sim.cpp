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
static std::string stop_on;
static bool matched = false;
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
    if (addr < 16384 || (addr >= 0x10000000 && addr < 0x14000000)) {
        auto &word = addr < 16384 ? rom[addr/4] : ram[(addr-0x10000000)/4];
        for (unsigned i=0;i<4;i++) if (strb & (1<<i))
            word = (word & ~(255u<<(8*i))) | (value & (255u<<(8*i)));
    } else if (addr == 0x04000000) {
        putchar(value & 255); fflush(stdout); last_output = cycle;
        tx_ready_cycle = cycle + 4320;
        output_tail += char(value & 255);
        size_t tail_size = stop_on.size() > 80 ? stop_on.size() : 80;
        if (output_tail.size() > tail_size) output_tail.erase(0, output_tail.size()-tail_size);
        if (!stop_on.empty() && output_tail.find(stop_on) != std::string::npos) matched = true;
        bool prompt = output_tail.size() >= 3 && output_tail.substr(output_tail.size()-3) == " # ";
        bool login = output_tail.size() >= 13 && output_tail.substr(output_tail.size()-13) == "zcore login: ";
        if ((prompt || login) && input_line.empty() && command_index < commands.size()) {
            input_line = commands[command_index++] + "\r";
            input_index = 0;
            next_rx_cycle = cycle + 1500000;
        }
    } else if (addr == 0x04002008) control = value;
    else if (addr == 0x0400200c) compare = (compare & 0xffffffff00000000ull) | value;
    else if (addr == 0x04002010) compare = (compare & 0xffffffffull) | (uint64_t(value)<<32);
}
static void load(const std::string &path, uint32_t address) {
    std::ifstream file(path, std::ios::binary | std::ios::ate);
    if (!file) { fprintf(stderr,"Cannot open %s\n",path.c_str()); exit(1); }
    bool bram = address < 16384;
    uint32_t offset = bram ? address : address - 0x10000000;
    auto &memory = bram ? rom : ram;
    auto size = file.tellg();
    if (size <= 0 || offset >= memory.size()*4 || uint64_t(size) > memory.size()*4-offset) {
        fprintf(stderr,"Image exceeds memory or is empty: %s\n",path.c_str()); exit(1);
    }
    file.seekg(0);
    if (!file.read(reinterpret_cast<char *>(memory.data())+offset, size)) {
        fprintf(stderr,"Cannot read %s\n",path.c_str()); exit(1);
    }
}
int main(int argc, char **argv) {
    Verilated::commandArgs(argc, argv);
    if (argc < 2) return 1;
    bool baremetal = std::string(argv[1]) == "--binary";
    if (baremetal && argc < 8) return 1;
    std::string dir = baremetal ? "." : argv[1];
    uint32_t entry = 0x13fe0000;
    if (baremetal) {
        load(argv[2], std::strtoul(argv[3],nullptr,0));
        entry = std::strtoul(argv[4],nullptr,0);
        stop_on = argv[7];
    } else {
        load(dir+"/Image",0x10000000);
        load(dir+"/entry.bin",0x13fe0000);
        load(dir+"/zcore.dtb",0x13ff0000);
        if (argc > 5) stop_on = argv[5];
    }
    if (entry) {
        rom[0] = ((entry + 0x800) & 0xfffff000) | 0x2b7;
        rom[1] = ((entry & 0xfff) << 20) | 0x28067;
    }
    Vlinux_sim cpu;
    cpu.clk=0; cpu.rstn=0; cpu.mtip=0;
    cpu.awready=0;cpu.wready=0;cpu.bvalid=0;cpu.arready=0;cpu.rvalid=0;cpu.rdata=0;
    for(int i=0;i<10;i++) { cpu.clk=0;cpu.eval();cpu.clk=1;cpu.eval(); }
    cpu.rstn=1;
    bool have_aw=false, have_w=false, pending_read=false;
    uint32_t aw=0, wd=0, ws=0, rd=0;
    unsigned read_delay=0;
    unsigned latency = baremetal ? std::strtoul(argv[5],nullptr,0) :
                       argc>2 ? std::strtoul(argv[2],nullptr,0) : 3;
    uint64_t limit = baremetal ? std::strtoull(argv[6],nullptr,0) :
                     argc>3 ? std::strtoull(argv[3],nullptr,0) : 2000000000;
    if (!baremetal && argc > 4 && argv[4][0]) {
        std::ifstream input(argv[4]);
        if (!input) { fprintf(stderr,"Cannot open command file\n"); return 1; }
        std::string line;
        while (std::getline(input,line)) commands.push_back(line);
    }
    const char *idle_env=std::getenv("ZCORE_SIM_IDLE_CYCLES");
    uint64_t idle_limit=idle_env ? std::strtoull(idle_env,nullptr,0) : 1000000000;
    FILE *trace=fopen((dir+"/sim-trace.log").c_str(),"w");
    if (!trace) { fprintf(stderr,"Cannot create sim-trace.log in %s\n",dir.c_str()); return 1; }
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
        if (cycle%1000000==0 || (cycle-last_output>5000000 && cycle%10000==0)) {
            fprintf(trace,"%llu pc=%08x ex=%08x ir=%08x addr=%08x st=%02x cause=%08x epc=%08x ra=%08x sp=%08x a0=%08x a1=%08x a2=%08x debug=%08x\n",
                (unsigned long long)cycle,cpu.pc,cpu.ex_pc,cpu.ir,cpu.mem_addr,cpu.state,cpu.cause,cpu.epc,cpu.ra,cpu.sp,cpu.a0,cpu.a1,cpu.a2,cpu.debug);
            fflush(trace);
        }
        cpu.clk=1;cpu.eval();
        if (control & 1) ++timer;
        if(take_b) cpu.bvalid=0;
        if(take_r) cpu.rvalid=0;
        if(take_aw) { aw=new_aw;have_aw=true; }
        if(take_w) { wd=new_wd;ws=new_ws;have_w=true; }
        if(have_aw && have_w) { write_word(aw,wd,ws);have_aw=have_w=false;cpu.bvalid=1; }
        if(take_ar) { rd=read_word(new_ar);pending_read=true;read_delay=latency; }
        if(pending_read && read_delay-- == 0) { cpu.rdata=rd;cpu.rvalid=1;pending_read=false; }
        if (matched) break;
        if(cycle-last_output>idle_limit) { fprintf(stderr,"\nUART idle limit reached; inspect sim-trace.log\n");break; }
    }
    fclose(trace);cpu.final();
    fprintf(stderr,"\nSimulation stopped at cycle %llu.\n",(unsigned long long)cycle);
    if (!stop_on.empty() && !matched) {
        fprintf(stderr,"Expected UART text not seen: %s\n",stop_on.c_str()); return 1;
    }
    return 0;
}
