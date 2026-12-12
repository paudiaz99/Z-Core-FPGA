#!/usr/bin/env python3
"""Translate pinned RARS syntax; retain the original Mage Embler engine."""
from pathlib import Path
import argparse,re
p=argparse.ArgumentParser(description=__doc__)
p.add_argument('source',type=Path);p.add_argument('output',type=Path)
a=p.parse_args();source=a.source.resolve();output=a.output.resolve();output.mkdir(parents=True,exist_ok=True)

def expand(path):
    # Original includes are relative to the repository's working directory.
    text=path.read_text(errors='replace')
    return re.sub(r'^\s*\.include\s+"([^"]+)"\s*$',lambda m: expand(source/'src'/m[1]),text,flags=re.M)

names=['data','macros','player','video','input','cursor','map','utils','menu','combat','dialog','game_render','game_logic']
text='\n'.join((('\n.text\n' if name=='player' else '')+expand(source/'src'/(name+'.s'))) for name in names)
text=re.sub(r'\.eqv\s+(\w+)\s+([^\n#]+)',r'.equ \1, \2',text)
text=text.replace('.end_macro','.endm')
text=re.sub(r'\.macro\s+(\w+)\(([^)]*)\)',lambda m: '.macro '+m[1]+' '+m[2].replace('%',''),text)
text=re.sub(r'%(\w+)',r'\\\1',text)
text=re.sub(r'^(\s*)(GET_BUFFER_TO_DRAW|INIT_PLAYER|DE1)\((.*?)\)',r'\1\2 \3',text,flags=re.M)
text=re.sub(r'^(\s*[a-z][a-z0-9_.]*),\s+',r'\1 ',text,flags=re.M)
text=re.sub(r'\bli (\w+),\s*BUFFER_ADRESS',r'la \1, zcore_mage_buffers',text)
text=re.sub(r'\bli (\w+),\s*(?:CURRENT_DISPLAY_FRAME_ADRESS|KBD_CONTROL|0xFF200000)',lambda m: 'la '+m[1]+', '+('zcore_mage_display' if 'CURRENT_DISPLAY' in m[0] else 'zcore_mage_keyboard'),text)
text=re.sub(r'\bcsrr\s+(\w+),\s*time',r'la \1, zcore_mage_ticks\n\tlw \1, 0(\1)',text)
# These calls occur only in upstream debugging print routines, not game logic.
text=re.sub(r'\becall\b','nop',text)
# Normalize RARS multiline integer lists without adding padding between rows.
rows=[];directive=None
for line in text.splitlines():
    code=line.split('#',1)[0].rstrip()
    match=re.search(r'\.(byte|half|word)\b',code)
    if match: directive='.'+match[1]
    elif re.match(r'^\s*(?:-?\d)',code): code=directive+' '+code.strip()
    if code.strip() in ('.byte','.word','.half'): continue
    rows.append(code.rstrip().rstrip(','))
text='\n'.join(rows)
text=re.sub(r'\b(sw|lw)\s+(\w+)\s+(-?\d+\()',r'\1 \2, \3',text)
text=re.sub(r'\b(blt)\s+(\w+),\s*(\w+)\s+(\w+)',r'\1 \2, \3, \4',text)
# GNU as requires escaped newline character constants to be numeric immediates.
text=text.replace("'\\n'",'10')
text=re.sub(r'^\s*#.*$', '', text, flags=re.M)
text='.option norelax\n.option pic\n'+text
# RARS aligns integer data automatically unless .align 0 disabled it.
lines=[];auto_align=True
for line in text.splitlines():
    if '.data' in line: auto_align=True
    m=re.search(r'\.align\s+(\d+)',line)
    if m: auto_align=int(m[1])!=0
    if auto_align and ('.word' in line or '.half' in line):
        lines.append('.balign '+('4' if '.word' in line else '2'))
    lines.append(line)
text='\n'.join(lines)+'\n'
# The original engine predates the Linux ABI. Preserve every callee-saved register,
# gp and tp around a single complete logic/render update, using an aligned stack.
regs=['ra','gp','tp','s0','s1','s2','s3','s4','s5','s6','s7','s8','s9','s10','s11']
text+='\n.text\n.globl zcore_mage_step\nzcore_mage_step:\n\taddi sp,sp,-64\n'
text+=''.join(f'\tsw {reg},{i*4}(sp)\n' for i,reg in enumerate(regs))
text+='\tcall RUN_GAME_LOGIC\n\tcall RUN_GAME_RENDER\n'
text+=''.join(f'\tlw {reg},{i*4}(sp)\n' for i,reg in enumerate(regs))
text+='\taddi sp,sp,64\n\tret\n'
text+='\n.globl GAME_STATE, CURSOR_POS, MAP_NUM, N_PLAYERS, FRAME_TO_DRAW\n'
(output/'mage-engine.S').write_text(text)
