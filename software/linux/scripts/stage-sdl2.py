#!/usr/bin/env python3
"""Stage a validated SDL2 candidate without replacing the canonical release."""
from pathlib import Path
import argparse
import hashlib
import json
import os
import shutil
import subprocess
import re
from datetime import date

ROOT = Path(__file__).resolve().parents[1]
from fpga_root import fpga_root
FPGA_SOURCE = fpga_root(ROOT)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    store = Path(os.environ.get("BUILD_OUT", ROOT / "build"))
    parser.add_argument('--output', type=Path, default=store / "buildroot")
    parser.add_argument('--canonical-images', type=Path, default=store / "images")
    parser.add_argument('--images', type=Path, help='candidate directory (default: build/sdl2-images or build/games-images)')
    parser.add_argument('--ports', action='store_true', help='stage all five ports with the rebuilt cache-fix FPGA')
    parser.add_argument('--fpga', type=Path, help='rebuilt FPGA project directory')
    parser.add_argument('--games', action='store_true', help='record Snake/Tetris candidate metadata')
    args = parser.parse_args()
    output = args.output.resolve()
    if args.ports: args.games=True
    images = (args.images or ROOT / ('build/ports-images' if args.ports else 'build/games-images' if args.games else 'build/sdl2-images')).resolve()
    canonical = args.canonical_images.resolve()
    if images == canonical:
        parser.error('choose a candidate directory separate from build/images')
    subprocess.run(['python3', str(ROOT / 'scripts/verify-build.py'), str(output)], check=True)
    manifest = json.loads((canonical / 'manifest.json').read_text())
    manifest.setdefault('kernel_includes', 'RV32IMAC kernel and initramfs')
    bitstream = canonical / 'Z-Core.sof'
    if args.ports and args.fpga is None: args.fpga=ROOT/'build/fpga'
    if args.fpga:
        fpga=args.fpga.resolve()
        sources=json.loads((fpga/'source-manifest.json').read_text())
        for name,digest in sources.items():
            if hashlib.sha256((FPGA_SOURCE/name).read_bytes()).hexdigest()!=digest:
                parser.error(f'FPGA build is stale: {name}')
        bitstream=fpga/'output_files/Z-Core.sof'
        manifest['fpga_source_sha256']=sources
        manifest['fpga_source_repository']=str(FPGA_SOURCE)
        reports=fpga/'output_files'
        fit=(reports/'Z-Core.fit.summary').read_text()
        logic=re.search(r'Total logic elements : ([\d,]+) / ([\d,]+)',fit)
        blocks=re.search(r'; M9Ks\s*; ([\d,]+) / ([\d,]+)',(reports/'Z-Core.fit.rpt').read_text(encoding='latin1'))
        slack=min(float(x) for x in re.findall(r"Type\s*:.* Setup[^\n]*\nSlack\s*: ([-\d.]+)",(reports/'Z-Core.sta.summary').read_text()))
        fmax=re.findall(r'; ([\d.]+) MHz ; [\d.]+ MHz\s*; MAX10_CLK1_50',(reports/'Z-Core.sta.rpt').read_text(encoding='latin1'))
        if not logic or not blocks or not fmax: parser.error('incomplete FPGA resource/timing reports')
        manifest.update(logic_elements=int(logic[1].replace(',','')),logic_elements_available=int(logic[2].replace(',','')),
                        m9k_blocks=int(blocks[1].replace(',','')),m9k_blocks_available=int(blocks[2].replace(',','')),
                        worst_setup_slack_ns=slack,reported_fmax_mhz=min(map(float,fmax)),timing_closed=slack>=0)
        manifest.pop('quartus_warnings',None)
    elif hashlib.sha256(bitstream.read_bytes()).hexdigest() != manifest['sha256']['Z-Core.sof']:
        parser.error('canonical FPGA bitstream does not match its manifest')
    if 'BR2_PACKAGE_ZCORE_SDL2=y' not in (output / '.config').read_text().splitlines():
        parser.error('the configured build does not enable Z-Core SDL2')
    images.mkdir(parents=True, exist_ok=True)
    for name in ('Image', 'rootfs.cpio'):
        shutil.copy2(output / 'images' / name, images / name)
    shutil.copy2(output / 'build/linux-6.12.10/vmlinux', images / 'vmlinux')
    shutil.copy2(bitstream, images / 'Z-Core.sof')
    subprocess.run(['dtc', '-I', 'dts', '-O', 'dtb', '-o', str(images / 'zcore.dtb'),
                    str(ROOT / 'board/zcore/zcore.dts')], check=True)
    cross = str(output / 'host/bin/riscv32-buildroot-linux-uclibc-')
    subprocess.run([cross + 'gcc', '-march=rv32imac_zicsr_zifencei', '-mabi=ilp32',
                    '-nostdlib', '-nostartfiles', '-Wl,--build-id=none,--discard-all',
                    '-T', str(ROOT / 'board/zcore/entry.ld'), '-o', str(images / 'entry.elf'),
                    str(ROOT / 'board/zcore/entry.S')], check=True)
    subprocess.run([cross + 'objcopy', '-O', 'binary', str(images / 'entry.elf'),
                    str(images / 'entry.bin')], check=True)
    manifest.update(date=date.today().isoformat(), verified_on_hardware=False,
                    verified_in_simulation=False, image_bytes=(images / 'Image').stat().st_size)
    manifest['kernel_includes'] += '; static SDL2 2.30.12 Z-Core VGA/input backend and sdl-demo'
    manifest['rootfs_bytes']=(images/'rootfs.cpio').stat().st_size
    manifest['sha256']['rootfs.cpio']=''
    manifest['sha256'] = {name: hashlib.sha256((images / name).read_bytes()).hexdigest()
                          for name in manifest['sha256']}
    manifest['sdl2'] = {'version': '2.30.12', 'video_driver': 'zcore', 'renderer': 'software',
                        'demo_bytes': (output / 'target/usr/bin/sdl-demo').stat().st_size,
                        'physical_vga_verified': False}
    manifest['sdl2']['source_sha256'] = {
        name: hashlib.sha256((ROOT / name).read_bytes()).hexdigest()
        for name in ('userspace/sdl-demo.c', 'userspace/sdl2/SDL_zcorevideo.c', 'scripts/prepare-sdl2.py')
    }
    if args.games:
        manifest['kernel_includes'] += '; Snake/Tetris shared arcade executable and launcher'
        manifest['games'] = {
            'commands': ['arcade', 'snake', 'tetris'],
            'binary_bytes': (output / 'target/usr/bin/arcade').stat().st_size,
            'physical_vga_verified': False,
            'source_sha256': {name: hashlib.sha256((ROOT / name).read_bytes()).hexdigest()
                              for name in ('userspace/arcade/arcade.c', 'userspace/arcade/logic.c',
                                           'userspace/arcade/logic.h', 'userspace/arcade/LICENSE')}
        }
    if args.ports:
        manifest['kernel_includes'] += '; Wolfenstein shareware, OpenTyrian, Mage Embler, SDLPoP, Cave Story; compressed game data with temporary extraction'
        manifest['ports']={}
        for command,binary,assets in (
            ('wolf3d','wolf3d-bin','wolf3d'),('opentyrian','opentyrian-bin','tyrian'),
            ('mage-embler','mage-embler',None),('prince','prince-bin','sdlpop'),('cavestory','cavestory-bin','nxengine')):
            binary_path=output/'target/usr/bin'/binary
            record={'binary_bytes':binary_path.stat().st_size,'binary_sha256':hashlib.sha256(binary_path.read_bytes()).hexdigest(),
                    'physical_vga_verified':False,'simulation_passed':False,'audio':False}
            if assets:record['compressed_data_bytes']=(output/'target/usr/share/zcore/game-data'/(assets+'.tar.gz')).stat().st_size
            manifest['ports'][command]=record
        manifest['port_source_sha256']={str(p.relative_to(ROOT)):hashlib.sha256(p.read_bytes()).hexdigest()
                                      for p in sorted((ROOT/'userspace/ports').glob('*')) if p.is_file()}
        manifest['cache_fix']='Held cache lookup receives refill/forward metadata while a younger division stalls EX'
    manifest['simulation_checks'] = 'Candidate requires validation; original release checks are in build/images/manifest.json'
    (images / 'manifest.json').write_text(json.dumps(manifest, indent=2) + '\n')
    (images / 'SHA256SUMS').write_text(''.join(f'{digest}  {name}\n' for name, digest in manifest['sha256'].items()))
    subprocess.run(['python3', str(ROOT / 'scripts/boot.py'), '--images', str(images)], check=True)
    print('Staged games candidate:' if args.games else 'Staged SDL2 candidate:', images)


if __name__ == '__main__':
    main()
