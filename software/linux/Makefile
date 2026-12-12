.DEFAULT_GOAL := help
ROOT := $(abspath .)
BUILDROOT := $(ROOT)/sources/buildroot-2025.02.1
LINUX := $(ROOT)/sources/linux-6.12.10
# Buildroot output. Override BUILD_OUT if the tree should live on another disk.
BUILD_OUT ?= $(ROOT)/build
BR_OUT ?= $(BUILD_OUT)/buildroot
CROSS_COMPILE ?= $(BR_OUT)/host/bin/riscv32-buildroot-linux-uclibc-
POKE_BUILDROOT ?= $(BUILD_OUT)/buildroot-poke
POKE_IMAGES ?= $(BUILD_OUT)/poke-images
IMAGES ?= $(BUILD_OUT)/images
FPGA_OUT ?= $(BUILD_OUT)/fpga-lcd-dma-linux
ZCORE_FPGA_DIR ?= $(shell if [ -f ../../Z-Core.qpf ]; then cd ../.. && pwd; else cd ../Z-Core-FPGA && pwd; fi)
export ZCORE_FPGA_DIR
POKE_CROSS_COMPILE ?= $(POKE_BUILDROOT)/host/bin/riscv32-buildroot-linux-uclibc-
BR2_DL_DIR ?= $(BUILD_OUT)/dl
JOBS ?= 4
.PHONY: help fetch configure configure-poke userspace poke-image poke-images kernel-check images sdl-images games-images boot-plan test test-sdl2 test-games sim-games ports-images native-ports test-ports sim-ports poke-rv32 fetch-poke fpga fpga-check test-rtl sim-linux boot boot-poke console flash-status flash-recovery setup-build-disk
help:
	@echo 'setup-build-disk bind-mount a build disk (set SRC and DST)'
	@echo 'fetch        download and verify pinned source archives'
	@echo 'configure    configure Buildroot for RV32IMAC/ILP32 no-MMU'
	@echo 'configure-poke configure Buildroot for the minimal Pokémon Emerald image'
	@echo 'userspace    build toolchain, BusyBox and Linux with initramfs'
	@echo 'poke-image   build the minimal Pokémon Emerald image (SDL2+poke+utils+perf)'
	@echo 'poke-images  stage the minimal Pokémon Emerald image in POKE_IMAGES'
	@echo 'kernel-check compile standalone kernel using CROSS_COMPILE (no rootfs)'
	@echo 'images       stage the regular image in IMAGES (upload with make boot)'
	@echo 'boot         reset/upload IMAGES (default: regular image)'
	@echo 'boot-poke    reset/upload POKE_IMAGES'
	@echo 'sdl-images   stage an SDL2 candidate in build/sdl2-images (no hardware)'
	@echo 'games-images stage Snake/Tetris in build/games-images (no hardware)'
	@echo 'ports-images stage the five ports and rebuilt FPGA in build/ports-images'
	@echo 'native-ports build native copies of all five original game engines'
	@echo 'test-ports   test all five engines with the native SDL backend'
	@echo 'poke-rv32    cross-build the Pokémon Emerald PC port as an RV32 bFLT'
	@echo 'fetch-poke   download and verify the pinned pokeemerald-sdl2pc source'
	@echo 'sim-ports    validate the combined games image on the RTL CPU'
	@echo 'boot-plan    validate images and print upload command (no hardware access)'
	@echo 'test         run host tests'
	@echo 'test-touch   test shared-pin onboard ADC touch arbitration and event mapping'
	@echo 'test-sdl2    build/test the SDL2 LCD/VGA backend and sprite demo on the host'
	@echo 'test-games   test Snake/Tetris rules and SDL/VGA/serial integration'
	@echo 'sim-games    smoke-test the games candidate in the built RTL model'
	@echo 'fpga-check   validate Z-Core-FPGA Quartus dependencies (no hardware)'
	@echo 'fpga         compile Z-Core-FPGA into FPGA_OUT'
	@echo 'test-rtl     run CPU/cache regressions against Z-Core-FPGA'
	@echo 'sim-linux    run the Image on Z-Core-FPGA RTL in Verilator'
	@echo 'boot         reset/upload Linux using the local UART uploader'
	@echo 'console      connect to running Linux (Ctrl-] exits)'
	@echo 'flash-status report internal flash capacity and Linux requirements'
	@echo 'flash-recovery prepare UART recovery POF offline; does not contain Linux'
	@echo "BUILD_OUT=$(BUILD_OUT)  IMAGES=$(IMAGES)  POKE_IMAGES=$(POKE_IMAGES)"
setup-build-disk:
	sh $(ROOT)/scripts/setup-build-disk.sh
fetch:
	python3 scripts/fetch.py
configure:
	@test -d "$(BUILD_OUT)" || { echo "missing BUILD_OUT=$(BUILD_OUT)"; exit 1; }
	$(MAKE) -C $(BUILDROOT) O="$(BR_OUT)" BR2_EXTERNAL=$(ROOT) BR2_DL_DIR="$(BR2_DL_DIR)" zcore_defconfig
configure-poke:
	@test -d "$(BUILD_OUT)" || { echo "missing BUILD_OUT=$(BUILD_OUT)"; exit 1; }
	$(MAKE) -C $(BUILDROOT) O="$(POKE_BUILDROOT)" BR2_EXTERNAL=$(ROOT) BR2_DL_DIR="$(BR2_DL_DIR)" zcore_poke_defconfig
userspace:
	@test -d "$(BUILD_OUT)" || { echo "missing BUILD_OUT=$(BUILD_OUT)"; exit 1; }
	$(MAKE) -C $(BUILDROOT) O="$(BR_OUT)" BR2_DL_DIR="$(BR2_DL_DIR)" -j$(JOBS)
poke-image:
	@test -d "$(BUILD_OUT)" || { echo "missing BUILD_OUT=$(BUILD_OUT)"; exit 1; }
	$(MAKE) -C $(BUILDROOT) O="$(POKE_BUILDROOT)" BR2_EXTERNAL=$(ROOT) BR2_DL_DIR="$(BR2_DL_DIR)" -j$(JOBS)
	python3 scripts/verify-build.py "$(POKE_BUILDROOT)"
poke-images:
	python3 scripts/stage-images.py --output "$(POKE_BUILDROOT)" --images "$(POKE_IMAGES)" --fpga "$(FPGA_OUT)"
kernel-check:
	@test -d "$(BUILD_OUT)" || { echo "missing BUILD_OUT=$(BUILD_OUT)"; exit 1; }
	python3 scripts/prepare-kernel.py $(LINUX)
	mkdir -p "$(BUILD_OUT)/linux"
	cp configs/linux.config "$(BUILD_OUT)/linux/.config"
	$(MAKE) -C $(LINUX) O="$(BUILD_OUT)/linux" ARCH=riscv CROSS_COMPILE=$(CROSS_COMPILE) olddefconfig
	$(MAKE) -C $(LINUX) O="$(BUILD_OUT)/linux" ARCH=riscv CROSS_COMPILE=$(CROSS_COMPILE) -j$(JOBS) Image
images:
	python3 scripts/stage-images.py --output "$(BR_OUT)" --images "$(IMAGES)" --fpga "$(FPGA_OUT)"
boot-plan:
	python3 scripts/boot.py --images "$(IMAGES)"
sdl-images:
	python3 scripts/stage-sdl2.py --canonical-images "$(IMAGES)" --output "$(BR_OUT)" --fpga "$(FPGA_OUT)"
games-images:
	python3 scripts/stage-sdl2.py --canonical-images "$(IMAGES)" --output "$(BR_OUT)" --fpga "$(FPGA_OUT)" --games --images build/games-images
ports-images:
	python3 scripts/stage-sdl2.py --canonical-images "$(IMAGES)" --output "$(BR_OUT)" --fpga "$(FPGA_OUT)" --ports --images build/ports-images
test-ports:
	python3 scripts/test-ports.py
native-ports:
	python3 scripts/build-native-ports.py
sim-ports:
	python3 scripts/sim-ports.py
fetch-poke:
	python3 scripts/fetch-poke.py
poke-rv32:
	sh scripts/build-rv32-linux.sh --source games/pokeemerald-sdl2pc --prepare \
		--cross "$(CROSS_COMPILE)"
test:
	python3 -m unittest discover -s tests -v
test-sdl2:
	python3 scripts/test-sdl2.py
test-games:
	python3 scripts/test-games.py
sim-games:
	python3 scripts/sim-games.py
fpga-check:
	python3 scripts/build-fpga.py
fpga:
	$(MAKE) -C "$(ZCORE_FPGA_DIR)/software/bootloader" all
	python3 scripts/build-fpga.py --action build --output "$(FPGA_OUT)"
test-lcd-dma:
	python3 scripts/test-lcd-dma.py
test-touch:
	python3 scripts/test-touch.py
test-rtl:
	python3 scripts/test-rtl.py
sim-linux:
	python3 hardware/run-linux-sim.py --stop-on 'zcore login:'
boot:
	python3 scripts/reboot.py --images "$(IMAGES)" --reprogram
boot-poke:
	python3 scripts/reboot.py --images "$(POKE_IMAGES)" --reprogram
console:
	python3 scripts/console.py --interactive
flash-status:
	python3 scripts/flash.py status
flash-recovery:
	python3 scripts/flash.py prepare-recovery
