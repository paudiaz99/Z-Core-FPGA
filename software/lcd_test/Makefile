.DEFAULT_GOAL := all
CROSS ?= riscv32-unknown-elf-
CC = $(CROSS)gcc
OBJCOPY = $(CROSS)objcopy
OUT = ../../build/lcd
ACCEL ?= 0
ARCH = -march=rv32im_zicsr -mabi=ilp32
CFLAGS = $(ARCH) -O2 -Wall -Wextra -Werror -ffreestanding -fno-builtin \
         -fno-pic -msmall-data-limit=0 -I../libs
ifeq ($(ACCEL),1)
CFLAGS += -DLCD_ACCEL
endif
SOURCES = main.c ../libs/lcd.c ../libs/lcd_gpio.c ../libs/uart.c ../libs/crt0.S
.PHONY: all clean
all: $(OUT)/lcd_test.bin
$(OUT):
	mkdir -p $@
$(OUT)/lcd_test.elf: $(SOURCES) ../libs/lcd.h ../libs/lcd_bus.h linker.ld | $(OUT)
	$(CC) $(CFLAGS) -nostdlib -nostartfiles -Wl,--build-id=none \
		-Wl,-Map,$(OUT)/lcd_test.map -T linker.ld $(SOURCES) -o $@
	$(CROSS)size $@
$(OUT)/lcd_test.bin: $(OUT)/lcd_test.elf
	$(OBJCOPY) -O binary $< $@
clean:
	rm -f $(OUT)/lcd_test.elf $(OUT)/lcd_test.bin $(OUT)/lcd_test.map
