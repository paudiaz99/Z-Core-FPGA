#!/usr/bin/env python3
"""Test native LCD DMA and shared SDRAM transport without board access."""
from pathlib import Path
import hashlib
import json
import os
import subprocess
import argparse
ROOT=Path(__file__).resolve().parents[1]
p=argparse.ArgumentParser(description=__doc__)
p.add_argument('--output',type=Path,default=ROOT/'build/lcd-dma-tests')
a=p.parse_args();a.output.mkdir(parents=True,exist_ok=True)
from fpga_root import fpga_root
r=fpga_root(ROOT)/'rtl';t=ROOT/'hardware/tests'
transport=[r/x for x in ('bst_cdc.v','sdram_axi_top_stream16.v','sdram_burst_engine.v',
    'axil_cdc_bridge.v','axi_sdram_bridge.v','Sdram_Control/Sdram_Control.v',
    'Sdram_Control/control_interface.v','Sdram_Control/command.v','Sdram_Control/sdr_data_path.v')]
core=[r/'z_core_lcd_dma.v',r/'z_core_lcd_stream.v']
suites=[('formatter','lcd_dma_tb',[t/'lcd-dma.sv',*core],'LCD_DMA_PASS'),
    ('gpio','lcd_dma_gpio_tb',[t/'lcd-dma-gpio.sv',r/'axil_gpio.v',*core],'LCD_DMA_GPIO_PASS'),
    ('cdc','tb_r3_cdc_matrix',[t/'lcd-dma-cdc.v',r/'bst_cdc.v'],'RESULT: PASS'),
    ('timeout','lcd_dma_timeout_tb',[t/'lcd-dma-timeout.sv',r/'sdram_burst_engine.v'],'LCD_DMA_TIMEOUT_PASS'),
    ('sdram','lcd_dma_sdram_tb',[t/'lcd-dma-sdram.sv',*core,*transport,*sorted((t/'sdram-models').glob('*.v'))],'LCD_DMA_SDRAM_PASS'),
    ('cpu-queue','sdram_queue_tb',[t/'sdram-queue.sv',r/'axi_bst_adapter.v',r/'bst_arb2.v',*transport,*sorted((t/'sdram-models').glob('*.v'))],'SDRAM_QUEUE_PASS')]
identity={}
for name,top,files,marker in suites:
    binary=a.output/(name+'.vvp')
    for f in files:identity[os.path.relpath(f,ROOT)]=hashlib.sha256(f.read_bytes()).hexdigest()
    with (a.output/(name+'-compile.log')).open('w') as log:
        subprocess.run(['iverilog','-g2012','-I',str(r/'Sdram_Control'),'-s',top,'-o',str(binary),*map(str,files)],stdout=log,stderr=subprocess.STDOUT,check=True)
    with (a.output/(name+'.log')).open('w') as log:
        subprocess.run(['stdbuf','-oL','vvp',str(binary)],stdout=log,stderr=subprocess.STDOUT,check=True,timeout=900)
    result=(a.output/(name+'.log')).read_text()
    if marker not in result or any(x in result for x in ('FATAL:','RESULT: FAIL','ERROR:')):
        raise SystemExit(f'{name} failed: {a.output/(name+".log")}')
    print(result.splitlines()[-1],flush=True)
(a.output/'source-manifest.json').write_text(json.dumps(identity,indent=2)+'\n')
