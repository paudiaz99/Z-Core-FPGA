/* SPDX-License-Identifier: Zlib
 * Host-only RV32IM executor for testing the original assembly engine. The board
 * build executes that assembly directly; this file is never installed there. */
#include <elf.h>
#include <assert.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#define BASE 0x0ffff000u
#define SIZE (4u*1024*1024)
static unsigned char memory[SIZE];
static uint32_t registers_[32],pc,step,buffer,display,keyboard,ticks,state,cursor,map,players;
unsigned char GAME_STATE,CURSOR_POS[2],MAP_NUM,N_PLAYERS;
extern unsigned char zcore_mage_buffers[];
extern uint32_t zcore_mage_display,zcore_mage_keyboard[2],zcore_mage_ticks;
static unsigned char *at(uint32_t address,unsigned size) {
    if(address<BASE||address-BASE>SIZE-size){fprintf(stderr,"Mage address=%08x pc=%08x\n",address,pc);abort();}
    return memory+(address-BASE);
}
static uint32_t load(uint32_t addr,unsigned size){uint32_t value=0;memcpy(&value,at(addr,size),size);return value;}
static void store(uint32_t addr,uint32_t value,unsigned size){memcpy(at(addr,size),&value,size);}
static int32_t signed_(uint32_t v,unsigned bits){return (int32_t)(v<<(32-bits))>>(32-bits);}
static void init(void) {
    const char *name=getenv("ZCORE_MAGE_ELF");assert(name);
    FILE *f=fopen(name,"rb");assert(f);fseek(f,0,SEEK_END);long length=ftell(f);rewind(f);
    unsigned char *file=malloc(length);assert(file);assert(fread(file,1,length,f)==(size_t)length);fclose(f);
    Elf32_Ehdr *e=(Elf32_Ehdr*)file;assert(!memcmp(e->e_ident,ELFMAG,4)&&e->e_machine==EM_RISCV&&e->e_ident[EI_CLASS]==ELFCLASS32);
    for(unsigned i=0;i<e->e_phnum;i++) {
        Elf32_Phdr *p=(Elf32_Phdr*)(file+e->e_phoff+i*e->e_phentsize);
        if(p->p_type==PT_LOAD){assert(p->p_offset+p->p_filesz<=(unsigned long)length);memcpy(at(p->p_vaddr,p->p_memsz),file+p->p_offset,p->p_filesz);}
    }
    Elf32_Shdr *sections=(Elf32_Shdr*)(file+e->e_shoff);
    struct {const char *name;uint32_t *addr;} symbols[]={
      {"zcore_mage_step",&step},{"zcore_mage_buffers",&buffer},{"zcore_mage_display",&display},
      {"zcore_mage_keyboard",&keyboard},{"zcore_mage_ticks",&ticks},{"GAME_STATE",&state},
      {"CURSOR_POS",&cursor},{"MAP_NUM",&map},{"N_PLAYERS",&players}};
    for(unsigned i=0;i<e->e_shnum;i++)if(sections[i].sh_type==SHT_SYMTAB) {
        Elf32_Sym *sym=(Elf32_Sym*)(file+sections[i].sh_offset);
        char *strings=(char*)file+sections[sections[i].sh_link].sh_offset;
        for(unsigned j=0;j<sections[i].sh_size/sizeof(*sym);j++)for(unsigned k=0;k<sizeof(symbols)/sizeof(*symbols);k++)
          if(!strcmp(strings+sym[j].st_name,symbols[k].name))*symbols[k].addr=sym[j].st_value;
    }
    for(unsigned i=0;i<sizeof(symbols)/sizeof(*symbols);i++)assert(*symbols[i].addr);
    free(file);registers_[2]=BASE+SIZE-16;
}
void zcore_mage_step(void) {
    if(!step)init();
    store(keyboard,zcore_mage_keyboard[0],4);store(keyboard+4,zcore_mage_keyboard[1],4);store(ticks,zcore_mage_ticks,4);
    registers_[1]=0xfffffffc;pc=step;
    uint32_t saved[32];memcpy(saved,registers_,sizeof(saved));
    unsigned count=0;
    while(pc!=0xfffffffc) {
        assert(++count<10000000);uint32_t ins=load(pc,4),next=pc+4;
        unsigned op=ins&127,rd=(ins>>7)&31,f3=(ins>>12)&7,r1=(ins>>15)&31,r2=(ins>>20)&31,f7=ins>>25;
        uint32_t a=registers_[r1],b=registers_[r2],result=0;int write=1;
        int32_t imm=(int32_t)ins>>20;
        switch(op) {
          case 0x37:result=ins&0xfffff000;break;
          case 0x17:result=pc+(ins&0xfffff000);break;
          case 0x6f:result=next;next=pc+signed_(((ins>>31)<<20)|(((ins>>12)&255)<<12)|(((ins>>20)&1)<<11)|(((ins>>21)&1023)<<1),21);break;
          case 0x67:result=next;next=(a+imm)&~1u;break;
          case 0x63: {
            write=0;int taken=0;
            switch(f3){case 0:taken=a==b;break;case 1:taken=a!=b;break;case 4:taken=(int32_t)a<(int32_t)b;break;case 5:taken=(int32_t)a>=(int32_t)b;break;case 6:taken=a<b;break;case 7:taken=a>=b;break;default:abort();}
            if(taken)next=pc+signed_(((ins>>31)<<12)|(((ins>>7)&1)<<11)|(((ins>>25)&63)<<5)|(((ins>>8)&15)<<1),13);break;
          }
          case 0x03:
            switch(f3){case 0:result=(int8_t)load(a+imm,1);break;case 1:result=(int16_t)load(a+imm,2);break;case 2:result=load(a+imm,4);break;case 4:result=load(a+imm,1);break;case 5:result=load(a+imm,2);break;default:abort();}break;
          case 0x23:write=0;imm=signed_(((ins>>25)<<5)|((ins>>7)&31),12);assert(f3<=2);store(a+imm,b,1u<<f3);break;
          case 0x13:
            switch(f3){case 0:result=a+imm;break;case 1:result=a<<(r2&31);break;case 2:result=(int32_t)a<imm;break;case 3:result=a<(uint32_t)imm;break;case 4:result=a^imm;break;case 5:result=f7?(uint32_t)((int32_t)a>>(r2&31)):a>>(r2&31);break;case 6:result=a|imm;break;case 7:result=a&imm;break;}break;
          case 0x33:
            if(f7==1) {
                switch(f3){
                  case 0:result=a*b;break;case 1:result=((int64_t)(int32_t)a*(int32_t)b)>>32;break;
                  case 2:result=((int64_t)(int32_t)a*(int64_t)b)>>32;break;case 3:result=((uint64_t)a*b)>>32;break;
                  case 4:result=!b?UINT32_MAX:(a==0x80000000&&b==UINT32_MAX)?a:(uint32_t)((int32_t)a/(int32_t)b);break;
                  case 5:result=b?a/b:UINT32_MAX;break;
                  case 6:result=!b?a:(a==0x80000000&&b==UINT32_MAX)?0:(uint32_t)((int32_t)a%(int32_t)b);break;
                  case 7:result=b?a%b:a;break;
                }
            } else switch(f3){case 0:result=f7?a-b:a+b;break;case 1:result=a<<(b&31);break;case 2:result=(int32_t)a<(int32_t)b;break;case 3:result=a<b;break;case 4:result=a^b;break;case 5:result=f7?(uint32_t)((int32_t)a>>(b&31)):a>>(b&31);break;case 6:result=a|b;break;case 7:result=a&b;break;}break;
          default:fprintf(stderr,"Mage unsupported instruction %08x at %08x\n",ins,pc);abort();
        }
        if(write&&rd)registers_[rd]=result;registers_[0]=0;pc=next;
    }
    for(unsigned i=2;i<32;i++)if(i==2||i==3||i==4||i==8||i==9||i>=18&&i<=27)assert(registers_[i]==saved[i]);
    zcore_mage_display=load(display,4);memcpy(zcore_mage_buffers,at(buffer,1048576+76800),1048576+76800);
    GAME_STATE=load(state,1);CURSOR_POS[0]=load(cursor,1);CURSOR_POS[1]=load(cursor+1,1);MAP_NUM=load(map,1);N_PLAYERS=load(players,1);
}
