#!/usr/bin/env python3
"""Check the final no-MMU build contract before packaging board images."""
import gzip, argparse
from pathlib import Path
import struct
import re
import subprocess

def config(path):
    return dict(line.split("=", 1) for line in path.read_text().splitlines()
                if line and not line.startswith("#") and "=" in line)

def require(values, expected, path):
    for key, value in expected.items():
        actual = values.get(key, "n")
        if actual != value:
            raise ValueError(f"{path}: {key}={actual}, expected {value}")

def check(output):
    br = output / ".config"
    require(config(br), {
        "BR2_RISCV_32": "y", "BR2_RISCV_USE_MMU": "n",
        "BR2_RISCV_ISA_RVM": "y", "BR2_RISCV_ISA_RVA": "y",
        "BR2_RISCV_ISA_RVC": "y", "BR2_RISCV_ISA_RVF": "n",
        "BR2_RISCV_ISA_RVD": "n", "BR2_RISCV_ISA_RVV": "n",
        "BR2_RISCV_ABI_ILP32": "y", "BR2_BINFMT_FLAT": "y",
        "BR2_TARGET_ROOTFS_INITRAMFS": "y",
    }, br)
    kernel = output / "build/linux-6.12.10/.config"
    values = config(kernel)
    require(values, {
        "CONFIG_MMU": "n", "CONFIG_ARCH_RV32I": "y", "CONFIG_RISCV_M_MODE": "y",
        "CONFIG_SMP": "n", "CONFIG_FPU": "n", "CONFIG_RISCV_ISA_C": "y",
        "CONFIG_RISCV_ISA_V": "n", "CONFIG_SOC_ZCORE": "y",
        "CONFIG_PAGE_OFFSET": "0x10000000", "CONFIG_SERIAL_ZCORE": "y",
        "CONFIG_BINFMT_FLAT": "y", "CONFIG_HIGH_RES_TIMERS": "y",
        "CONFIG_ARCH_FORCE_MAX_ORDER": "13",
        "CONFIG_INPUT": "y", "CONFIG_INPUT_EVDEV": "y", "CONFIG_INPUT_TOUCHSCREEN": "y",
    }, kernel)
    if values.get("CONFIG_INITRAMFS_SOURCE", '""') == '""':
        raise ValueError("kernel configuration has no embedded initramfs")
    elf = output / "build/linux-6.12.10/vmlinux"
    data = elf.read_bytes()
    if data[:7] != b"\x7fELF\x01\x01\x01" or not struct.unpack_from("<I", data, 36)[0] & 1:
        raise ValueError("kernel ELF must advertise the RVC instruction extension")
    if b'zcore-lcd' not in data:
        raise ValueError('kernel is missing the LCD driver; run prepare-kernel.py and linux-rebuild')
    if b'zcore-touch' not in data:
        raise ValueError('kernel is missing onboard ADC touch input; run prepare-kernel.py and linux-reconfigure')
    for name in ('doom', 'touch-demo', 'arcade', 'wolf3d-bin', 'opentyrian-bin',
                 'mage-embler', 'prince-bin', 'cavestory-bin', 'pokeemerald-bin',
                 'pokeyellow-bin', 'pokesilver-bin'):
        program = output / 'target/usr/bin' / name
        if program.exists() and b'/dev/zcore-lcd' not in program.read_bytes():
            raise ValueError(f'{name}: missing LCD backend; rebuild against updated SDL/runtime')
    print('Verified LCD kernel driver and display application backends')
    cross = output / "host/bin/riscv32-buildroot-linux-uclibc-objdump"
    disassembly = subprocess.run([str(cross), "-d", "-j", ".text", str(elf)],
                                 check=True, capture_output=True, text=True).stdout
    compressed = len(re.findall(r"^\s*[0-9a-f]+:\s+[0-9a-f]{4}\s", disassembly, re.M))
    if not compressed:
        raise ValueError("kernel .text has no compressed instructions")
    print(f"Verified {compressed} compressed instructions in kernel .text")
    libc = output / 'host/riscv32-buildroot-linux-uclibc/sysroot/usr/lib/libc.a'
    libc_code = subprocess.run([str(cross), '-d', str(libc)], check=True,
                               capture_output=True, text=True).stdout
    libc_compressed = len(re.findall(r"^\s*[0-9a-f]+:\s+[0-9a-f]{4}\s", libc_code, re.M))
    if not libc_compressed:
        raise ValueError("libc.a has no compressed instructions; clean and rebuild the toolchain")
    print(f"Verified {libc_compressed} compressed instructions in libc.a")
    busybox_elf = next((output / 'build').glob('busybox-*/busybox_unstripped.gdb'), None)
    if busybox_elf is None:
        raise ValueError('missing BusyBox ELF disassembly input')
    busybox_code = subprocess.run([str(cross), '-d', '-j', '.text', str(busybox_elf)],
                                  check=True, capture_output=True, text=True).stdout
    busybox_compressed = len(re.findall(r"^\s*[0-9a-f]+:\s+[0-9a-f]{4}\s", busybox_code, re.M))
    if not busybox_compressed:
        raise ValueError("BusyBox has no compressed instructions; clean and rebuild userspace")
    print(f"Verified {busybox_compressed} compressed instructions in BusyBox")
    busybox = (output / "target/bin/busybox").read_bytes()
    if len(busybox) < 64 or busybox[:4] != b"bFLT":
        raise ValueError("BusyBox must be bFLT, not an ordinary glibc ELF executable")
    revision, = struct.unpack_from(">I", busybox, 4)
    if revision != 4:
        raise ValueError("unexpected bFLT revision")
    init = output / "target/init"
    if not init.is_file() or not init.stat().st_mode & 0o111:
        raise ValueError("missing executable /init")
    cpio = (output / "images/rootfs.cpio").read_bytes()
    if not cpio.startswith((b"070701", b"070702")) or busybox not in cpio:
        raise ValueError("rootfs.cpio does not contain the built BusyBox")
    if config(br).get("BR2_PACKAGE_ZCORE_APPS") == "y":
        demo = (output / "target/usr/bin/touch-demo").read_bytes()
        if len(demo) < 64 or demo[:4] != b"bFLT" or struct.unpack_from(">I", demo, 4)[0] != 4:
            raise ValueError("touch demo must be bFLT revision 4")
        if not struct.unpack_from(">I", demo, 36)[0] & 1:
            raise ValueError("touch demo needs RAM-loaded text/data")
        if demo not in cpio:
            raise ValueError("rootfs.cpio does not contain the built touch demo")
        for removed in ('sdl-demo', 'lavat', 'fpga-stream', 'lmbench-bw_mem'):
            if (output / 'target/usr/bin' / removed).exists():
                raise ValueError(f'{removed} was removed from the image but is still in the target')
        print(f"Verified static SDL2 touch demo bFLT ({len(demo)} bytes) in initramfs")
        arcade = (output / 'target/usr/bin/arcade').read_bytes()
        if len(arcade) < 64 or arcade[:4] != b'bFLT' or struct.unpack_from('>I', arcade, 4)[0] != 4:
            raise ValueError('Arcade must be bFLT revision 4')
        if not struct.unpack_from('>I', arcade, 36)[0] & 1 or struct.unpack_from('>I', arcade, 24)[0] != 65536:
            raise ValueError('Arcade needs RAM-loaded text/data and a 64 KiB stack')
        if arcade not in cpio:
            raise ValueError('rootfs.cpio does not contain the built arcade games')
        for alias in ('snake', 'tetris'):
            path = output / 'target/usr/bin' / alias
            if not path.is_symlink() or path.readlink() != Path('arcade'):
                raise ValueError(f'{alias} must link to arcade')
        print(f'Verified Snake/Tetris shared bFLT ({len(arcade)} bytes) in initramfs')
    if config(br).get("BR2_PACKAGE_ZCORE_DOOM") == "y":
        binary = (output / 'target/usr/bin/doom').read_bytes()
        if binary[:4] != b'bFLT' or not struct.unpack_from('>I', binary, 36)[0] & 1:
            raise ValueError('Doom must be RAM-loaded bFLT')
        if binary not in cpio or (output / 'target/usr/share/doom/doom1.wad').read_bytes() not in cpio:
            raise ValueError('Doom executable/WAD absent from compact image')
        print('Verified standalone Doom and shareware WAD in initramfs')
    if config(br).get("BR2_PACKAGE_ZCORE_PERF") == "y":
        for name in ("perf", "zcore-counters", "zcore-membench"):
            binary = (output / "target/usr/bin" / name).read_bytes()
            if binary[:4] != b"bFLT" or struct.unpack_from(">I", binary, 4)[0] != 4:
                raise ValueError(f"{name}: expected bFLT revision 4")
            if not struct.unpack_from(">I", binary, 36)[0] & 1:
                raise ValueError(f"{name}: bFLT must load text and data together in RAM")
            if binary not in cpio:
                raise ValueError(f"{name} is absent from the initramfs")
        print("Verified perf/zcore-counters/zcore-membench bFLT in initramfs")
    if config(br).get("BR2_PACKAGE_ZCORE_OLEDMON") == "y":
        binary = (output / "target/usr/bin/oledmon").read_bytes()
        if binary[:4] != b"bFLT" or struct.unpack_from(">I", binary, 4)[0] != 4:
            raise ValueError("oledmon: expected bFLT revision 4")
        if not struct.unpack_from(">I", binary, 36)[0] & 1:
            raise ValueError("oledmon: bFLT must load text and data together in RAM")
        if binary not in cpio:
            raise ValueError("oledmon is absent from the initramfs")
        script = output / "target/etc/init.d/S50oledmon"
        if not script.is_file() or not script.stat().st_mode & 0o111:
            raise ValueError("missing executable /etc/init.d/S50oledmon")
        if script.read_bytes() not in cpio:
            raise ValueError("S50oledmon is absent from the initramfs")
        print(f"Verified oledmon bFLT ({len(binary)} bytes) and boot script in initramfs")
    ports = {
        'ZCORE_WOLF3D': ('wolf3d-bin',131072,'wolf3d'),
        'ZCORE_TYRIAN': ('opentyrian-bin',262144,'opentyrian'),
        'ZCORE_MAGE': ('mage-embler',65536,None),
        'ZCORE_POP': ('prince-bin',131072,'prince'),
        'ZCORE_CAVE': ('cavestory-bin',262144,'cavestory'),
        'ZCORE_POKE': ('pokeemerald-bin',1048576,'pokeemerald'),
        'ZCORE_POKEYELLOW': ('pokeyellow-bin',65536,'pokeyellow'),
        'ZCORE_POKESILVER': ('pokesilver-bin',65536,'pokesilver'),
    }
    gb_roms = {'ZCORE_POKEYELLOW': ('pokeyellow', 1 << 20), 'ZCORE_POKESILVER': ('pokesilver', 2 << 20)}
    for setting,(name,stack,wrapper) in ports.items():
        if config(br).get('BR2_PACKAGE_'+setting) != 'y': continue
        binary=(output/'target/usr/bin'/name).read_bytes()
        if setting in gb_roms:
            # One 4 MiB buddy block: text+data+bss+stack (ROM is a separate file).
            game, rom_size = gb_roms[setting]
            footprint = struct.unpack_from('>I', binary, 20)[0] + stack
            packed = (output/'target/usr/share/games/gb'/(game+'.gbc.gz')).read_bytes()
            rom = gzip.decompress(packed)
            if footprint > 4 << 20 or len(rom) != rom_size or packed not in cpio:
                raise ValueError(f'{name}: footprint {footprint} or ROM file invalid')
        if binary[:4]!=b'bFLT' or struct.unpack_from('>I',binary,4)[0]!=4:
            raise ValueError(f'{name}: expected bFLT revision 4')
        if struct.unpack_from('>I',binary,36)[0]!=3 or struct.unpack_from('>I',binary,24)[0]!=stack:
            raise ValueError(f'{name}: expected RAM/PIC bFLT and {stack} byte stack')
        if binary not in cpio: raise ValueError(f'{name} is absent from the initramfs')
        if wrapper:
            script=(output/'target/usr/bin'/wrapper)
            if not script.stat().st_mode & 0o111 or script.read_bytes() not in cpio:
                raise ValueError(f'{wrapper}: missing executable wrapper in initramfs')
        print(f'Verified {name} bFLT ({len(binary)} bytes; {stack//1024} KiB stack)')
    for setting,name in (('ZCORE_WOLFDATA','wolf3d'),('ZCORE_TYRIANDATA','tyrian'),('ZCORE_POP','sdlpop'),('ZCORE_CAVE','nxengine')):
        archive=output/'target/usr/share/zcore/game-data'/(name+'.tar.gz')
        if config(br).get('BR2_PACKAGE_'+setting)=='y':
            if not archive.is_file() or archive.read_bytes() not in cpio:
                raise ValueError(f'{name}: game archive is absent from initramfs')
            for tool in ('bin/tar','bin/gunzip','bin/mktemp'):
                if not (output/'target'/tool).exists():raise ValueError(f'{tool}: required by game launchers')
    if config(br).get('BR2_PACKAGE_ZCORE_CAVE')=='y':
        menu=output/'target/usr/bin/games'
        if not menu.stat().st_mode & 0o111 or menu.read_bytes() not in cpio:raise ValueError('missing games menu')
    print(f"Verified RV32IMAC/ILP32 no-MMU kernel, BusyBox bFLT ({len(busybox)} bytes), and rootfs.cpio")

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    try:
        check(args.output)
    except (ValueError, OSError, subprocess.CalledProcessError) as exc:
        parser.error(str(exc))
if __name__ == "__main__":
    main()
