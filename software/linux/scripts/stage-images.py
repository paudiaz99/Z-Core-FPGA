#!/usr/bin/env python3
"""Stage a complete RV32IMAC Linux/FPGA bundle from verified build outputs."""
import argparse
from datetime import datetime
import hashlib
import json
import os
import re
from pathlib import Path
import shutil
import subprocess
from zoneinfo import ZoneInfo

ROOT = Path(__file__).resolve().parents[1]
STORE = Path(os.environ.get("BUILD_OUT", ROOT / "build"))
from fpga_root import fpga_root
FPGA_SOURCE = fpga_root(ROOT)

def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def stage(output, images, fpga, touch_adc=False):
    subprocess.run(['python3', str(ROOT / 'scripts/verify-build.py'), str(output)], check=True)
    sources = json.loads((fpga / 'source-manifest.json').read_text())
    for name, digest in sources.items():
        if sha(FPGA_SOURCE / name) != digest:
            raise ValueError(f'FPGA build is stale: {name}; run make fpga')
    bitstream = fpga / 'output_files/Z-Core.sof'
    # Complete all dependency checks before replacing the upload files.
    if not bitstream.is_file():
        raise ValueError(f'missing compressed-capable bitstream: {bitstream}')
    hardware_metadata = fpga / 'source-repository.json'
    hardware_options = json.loads(hardware_metadata.read_text()) if hardware_metadata.exists() else {}
    if touch_adc and not hardware_options.get('touch_adc', False):
        raise ValueError('--touch-adc requires a bitstream built with build-fpga.py --touch-adc')
    images.mkdir(parents=True, exist_ok=True)
    for name in ('Image', 'rootfs.cpio'):
        shutil.copy2(output / 'images' / name, images / name)
    shutil.copy2(output / 'build/linux-6.12.10/vmlinux', images / 'vmlinux')
    shutil.copy2(bitstream, images / 'Z-Core.sof')
    dts = (ROOT / 'board/zcore/zcore.dts').read_text()
    if touch_adc:
        anchor = 'status = "disabled";'
        if dts.count(anchor) != 1:
            raise ValueError('touch DT enable anchor changed')
        dts = dts.replace(anchor, 'status = "okay";', 1)
    subprocess.run(['dtc', '-I', 'dts', '-O', 'dtb', '-o', str(images / 'zcore.dtb'), '-'],
                    input=dts, text=True, check=True)
    cross = str(output / 'host/bin/riscv32-buildroot-linux-uclibc-')
    subprocess.run([cross + 'gcc', '-march=rv32imac_zicsr_zifencei', '-mabi=ilp32',
                    '-nostdlib', '-nostartfiles', '-Wl,--build-id=none,--discard-all',
                    '-T', str(ROOT / 'board/zcore/entry.ld'), '-o', str(images / 'entry.elf'),
                    str(ROOT / 'board/zcore/entry.S')], check=True)
    subprocess.run([cross + 'objcopy', '-O', 'binary', str(images / 'entry.elf'),
                    str(images / 'entry.bin')], check=True)
    subprocess.run(['python3', str(ROOT / 'scripts/boot.py'), '--images', str(images)], check=True)
    names = ('Image', 'vmlinux', 'rootfs.cpio', 'entry.elf', 'entry.bin', 'zcore.dtb', 'Z-Core.sof')
    manifest = dict(date=datetime.now(ZoneInfo('Europe/Madrid')).isoformat(),
                    isa='rv32imac_zicsr_zifencei', abi='ilp32', compressed_instructions=True,
                    buildroot_output=str(output), fpga_output=str(fpga),
                    fpga_source_repository=str(FPGA_SOURCE),
                    buildroot_config_sha256=sha(output / '.config'),
                    kernel_config_sha256=sha(output / 'build/linux-6.12.10/.config'),
                    verified_on_hardware=False, verified_in_simulation=False,
                    image_bytes=(images / 'Image').stat().st_size,
                    fpga_source_sha256=sources,
                    sha256={name: sha(images / name) for name in names})
    manifest['touch'] = dict(hardware_present=hardware_options.get('touch_adc', False),
                            enabled_in_dtb=touch_adc, adc='MAX10 ADC1 channels 1/2',
                            transport='shared-LCD-pins', input='evdev single-touch',
                            wiring_verified=False, performance_measured=False,
                            source_sha256={name: sha(ROOT/name) for name in (
                                'drivers/touch-zcore.c','userspace/include/zcore_touch_input.h',
                                'userspace/sdl2/zcore_evdev.h','userspace/sdl2/SDL_zcorevideo.c',
                                'userspace/touch-events.c','userspace/touch-demo.c')})
    if 'rtl/z_core_lcd_stream.v' in sources:
        manifest['display'] = dict(preferred='lcd', fallback='vga', width=320, height=240,
                                   engine='LCD1+LDM1', transport='sdram-burst-dma', dma=True,
                                   conversion='hardware-native-formats', publication='zcore-full-fence-i',
                                   staging_framebuffer=False, completion='physical-busy-clear')
        manifest['display']['source_sha256'] = {
            name: sha(ROOT / name) for name in (
                'drivers/lcd-zcore.c', 'drivers/lcd-zcore-stream.h', 'drivers/lcd-zcore-dma.h', 'drivers/lcd-zcore-profile.h',
                'userspace/include/zcore_lcd.h', 'userspace/sdl2/SDL_zcorevideo.c',
                'userspace/doom/linux/i_video.c', 'userspace/ports/poke-runtime.c',
                'userspace/ports/mage.c')}
    reports = fpga / 'output_files' 
    summary = (reports / 'Z-Core.sta.summary').read_text()
    slacks = re.findall(r"Type\s*:.* Setup[^\n]*\nSlack\s*: ([-\d.]+)", summary)
    if slacks:
        manifest['worst_setup_slack_ns'] = min(map(float, slacks))
        manifest['timing_closed'] = manifest['worst_setup_slack_ns'] >= 0
    fit = (reports / 'Z-Core.fit.summary').read_text()
    logic = re.search(r'Total logic elements : ([\d,]+) / ([\d,]+)', fit)
    if logic:
        manifest['logic_elements'] = int(logic[1].replace(',', ''))
        manifest['logic_elements_available'] = int(logic[2].replace(',', ''))
    (images / 'manifest.json').write_text(json.dumps(manifest, indent=2) + '\n')
    (images / 'SHA256SUMS').write_text(''.join(f'{digest}  {name}\n' for name, digest in manifest['sha256'].items()))
    # Keep the documented in-project upload paths pointing at the active bundles.
    if images in (STORE / 'images', STORE / 'poke-images'):
        local = ROOT / 'build' / images.name
        local.mkdir(parents=True, exist_ok=True)
        for name in (*names, 'manifest.json', 'SHA256SUMS'):
            link = local / name
            link.unlink(missing_ok=True)
            link.symlink_to(images / name)
    print(f'Staged RV32IMAC bundle: {images}')

def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--output', type=Path, default=STORE / 'buildroot')
    p.add_argument('--images', type=Path, default=STORE / 'images')
    p.add_argument('--fpga', type=Path, default=STORE / 'fpga-lcd-dma-linux')
    p.add_argument('--touch-adc', action='store_true',
                   help='enable shared-pin touch in the candidate DTB after analog wiring verification')
    a = p.parse_args()
    try:
        stage(a.output.resolve(), a.images.resolve(), a.fpga.resolve(), a.touch_adc)
    except (OSError, ValueError, subprocess.CalledProcessError) as e:
        p.exit(1, f'{e}\n')

if __name__ == '__main__':
    main()
