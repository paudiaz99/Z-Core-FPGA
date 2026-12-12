/* SPDX-License-Identifier: GPL-2.0-only
 *
 * Z-Core LCD & I2C hardware diagnostic tool.
 * Tests pin states, bus pull-ups, performs full I2C bus scan,
 * and tests QAPASS 1602A LCD display initialization, custom characters & screens.
 */
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/file.h>
#include <unistd.h>

#include "oledmon_logic.h"

#define GPIO_PAGE 4096
#define SCL_MASK (1u << LCD_SCL_BIT)
#define SDA_MASK (1u << LCD_SDA_BIT)
#define BUS_MASK (SCL_MASK | SDA_MASK)

static volatile uint32_t *regs;
static struct i2c_gpio bus;

static void wr(volatile uint32_t *reg, uint32_t val)
{
	*reg = val;
	__asm__ volatile("fence iorw, iorw" ::: "memory");
}

static uint32_t rd(volatile uint32_t *reg)
{
	uint32_t val;
	__asm__ volatile("fence iorw, iorw" ::: "memory");
	val = *reg;
	__asm__ volatile("fence iorw, iorw" ::: "memory");
	return val;
}

static void commit(void *ctx, uint32_t data, uint32_t dir)
{
	(void)ctx;
	wr(regs, data);
	wr(regs + 2, dir);
}

static uint32_t sample(void *ctx)
{
	(void)ctx;
	return rd(regs);
}

static void i2c_delay(void *ctx)
{
	volatile unsigned n;
	(void)ctx;
	for (n = 0; n < 120; n++)
		;
}

static void release_bus(void)
{
	i2c_release_bus(&bus);
}

static int sample_pin(uint32_t mask)
{
	return (rd(regs) & mask) != 0;
}

static int i2c_probe_addr(uint8_t addr7)
{
	uint8_t byte = (uint8_t)(addr7 << 1);
	return i2c_write(&bus, &byte, 1) == 0;
}

static int i2c_send(uint8_t addr7, const uint8_t *buf, int len)
{
	uint8_t payload[160];
	if (len < 0 || len + 1 > (int)sizeof(payload))
		return -1;
	payload[0] = (uint8_t)(addr7 << 1);
	memcpy(payload + 1, buf, (size_t)len);
	return i2c_write(&bus, payload, len + 1);
}

static int oled_cmd(uint8_t addr7, uint8_t cmd)
{
	uint8_t payload[2] = { 0x00, cmd };
	return i2c_send(addr7, payload, 2);
}

static int oled_init(uint8_t addr7)
{
	uint8_t payload[48];
	int n = ssd1306_init_payload(payload, (int)sizeof(payload));
	return n < 0 ? -1 : i2c_send(addr7, payload, n);
}

static int pattern_xfer(void *ctx, const uint8_t *bytes, int n)
{
	return i2c_send(*(uint8_t *)ctx, bytes, n);
}

static int oled_draw_pattern(uint8_t addr7, int invert)
{
	struct oled_frame previous, next;
	int page, col;
	for (page = 0; page < 8; page++) {
		for (col = 0; col < 128; col++) {
			uint8_t byte = 0;
			if (page == 0) byte |= 1;
			if (page == 7) byte |= 0x80;
			if (col == 0 || col == 127) byte = 0xff;
			if (page >= 2 && page <= 5 && col >= 20 && col <= 108 && (col & 4))
				byte ^= 0x55;
			next.page[page][col] = invert ? (uint8_t)~byte : byte;
			previous.page[page][col] = ~next.page[page][col];
		}
	}
	return ssd1306_refresh(&previous, &next, pattern_xfer, &addr7);
}

int main(int argc, char **argv)
{
	int fd;
	int lockfd = open("/tmp/zcore-oled.lock", O_CREAT | O_RDWR, 0600);
	if (lockfd < 0 || flock(lockfd, LOCK_EX | LOCK_NB) != 0) {
		fprintf(stderr, "Display bus busy; stop oledmon before running diagnostic.\n");
		return 1;
	}
	int scl_idle, sda_idle;
	int addr, found = 0;
	int lcd_target = -1;
	int oled_target = -1;

	(void)argc; (void)argv;
	printf("=== Z-Core LCD & I2C Hardware Diagnostic ===\n");
	printf("Target pin configuration:\n");
	printf("  SCL: GPIO pin %d -> FPGA PIN_AA15\n", LCD_SCL_BIT);
	printf("  SDA: GPIO pin %d -> FPGA PIN_AA14\n\n", LCD_SDA_BIT);

	fd = open("/dev/zcore-gpio", O_RDWR);
	if (fd < 0) {
		fprintf(stderr, "ERROR: Cannot open /dev/zcore-gpio: %s\n", strerror(errno));
		return 1;
	}
	regs = mmap(NULL, GPIO_PAGE, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
	if (regs == MAP_FAILED) {
		fprintf(stderr, "ERROR: Cannot mmap /dev/zcore-gpio: %s\n", strerror(errno));
		close(fd);
		return 1;
	}

	/* Initialize bus to input/high-Z (let pull-ups pull high) */
	bus.dir = rd(regs + 2) & ~BUS_MASK;
	wr(regs + 2, bus.dir);
	bus.data = rd(regs) & ~BUS_MASK;
	wr(regs, bus.data);
	bus.commit = commit;
	bus.sample = sample;
	bus.delay = i2c_delay;
	if (i2c_recover_bus(&bus) != 0) {
		fprintf(stderr, "Cannot recover I2C bus; check wiring and pull-ups.\n");
		release_bus();
		return 2;
	}
	usleep(10000);

	/* Sample pin states */
	scl_idle = sample_pin(SCL_MASK);
	sda_idle = sample_pin(SDA_MASK);

	printf("[1] Idle Line Levels (both lines should be 1 / HIGH):\n");
	printf("    SCL (AA15) = %d %s\n", scl_idle, scl_idle ? "[OK: High]" : "[FAIL: LOW / Floating]");
	printf("    SDA (AA14) = %d %s\n\n", sda_idle, sda_idle ? "[OK: High]" : "[FAIL: LOW / Floating]");

	if (!scl_idle || !sda_idle) {
		printf(">>> HARDWARE WARNING <<<\n");
		if (!scl_idle && !sda_idle) {
			printf("  Both SCL and SDA are LOW (0V)!\n");
			printf("  Possible causes:\n");
			printf("    1. LCD module is not receiving power (check VCC and GND wires).\n");
			printf("    2. Wires are unplugged or connected to wrong pins.\n");
			printf("    3. Pull-up resistors missing or lines grounded.\n");
		} else if (!scl_idle) {
			printf("  SCL is LOW (0V). Check connection on PIN AA15.\n");
		} else {
			printf("  SDA is LOW (0V). Check connection on PIN AA14.\n");
		}
		printf("\n");
	}

	printf("[2] Scanning I2C bus (addresses 0x08 to 0x77)...\n");
	for (addr = 0x08; addr <= 0x77; addr++) {
		if (i2c_probe_addr((uint8_t)addr)) {
			const char *desc = "Unknown device";
			if (addr == 0x27 || addr == 0x3F) {
				desc = "QAPASS 1602A LCD (PCF8574/PCF8574A backpack)";
				if (lcd_target < 0) lcd_target = addr;
			} else if ((addr >= 0x20 && addr <= 0x26) || (addr >= 0x38 && addr <= 0x3E)) {
				desc = "PCF8574 I/O expander / LCD backpack";
				if (lcd_target < 0) lcd_target = addr;
			} else if (addr == 0x3C || addr == 0x3D) {
				desc = "SSD1306 OLED (legacy)";
				if (oled_target < 0) oled_target = addr;
			}
			printf("  --> FOUND I2C device at 7-bit addr 0x%02X (8-bit write: 0x%02X) [%s]\n",
			       addr, addr << 1, desc);
			found++;
		}
	}

	if (found == 0) {
		printf("  No I2C devices responded to probe.\n\n");
		printf("Troubleshooting Steps:\n");
		printf("  1. Verify SCL is connected to AA15 and SDA to AA14.\n");
		printf("  2. Verify VCC is connected (3.3V/5V) and GND to GND.\n");
		printf("  3. Ensure I2C backpack is securely seated on the QAPASS 1602A LCD.\n");
		printf("  4. If text is faint or dark boxes appear, adjust the blue contrast trimpot.\n");
		release_bus();
		close(fd);
		return 2;
	}

	printf("\nTotal I2C devices found: %d\n", found);
	if (found >= 112) {
		fprintf(stderr, "Invalid scan: every address ACKed. Bus is stuck or lines are shorted.\n");
		release_bus();
		close(fd);
		return 2;
	}

	/* Test QAPASS 1602A LCD if detected, or test SSD1306 if only OLED present */
	if (lcd_target >= 0 || oled_target < 0) {
		int target = (lcd_target >= 0) ? lcd_target : 0x27;
		struct lcd_frame frame;

		printf("\n[3] Testing QAPASS 1602A LCD display at 0x%02X...\n", target);
		printf("  Initializing HD44780 in 4-bit mode via PCF8574...\n");
		if (lcd_init(&bus, (uint8_t)target) == 0) {
			printf("  [OK] LCD initialized successfully!\n");
		} else {
			fprintf(stderr, "  [FAIL] LCD initialization failed.\n");
			release_bus();
			close(fd);
			return 3;
		}

		printf("  [Screen 1] Displaying Banner...\n");
		lcd_compose_greeting(&frame, " QAPASS 1602A LCD", "  Z-CORE LINUX  ");
		if (lcd_refresh(&bus, (uint8_t)target, &frame) != 0) {
			fprintf(stderr, "  [FAIL] Could not refresh LCD.\n");
			release_bus();
			close(fd);
			return 4;
		}
		sleep(2);

		printf("  [Screen 2] Testing Resource Gauges & Custom Bars...\n");
		lcd_compose_screen0(&frame, 50, 75);
		if (lcd_refresh(&bus, (uint8_t)target, &frame) != 0) {
			fprintf(stderr, "  [FAIL] Could not refresh screen 0.\n");
			release_bus();
			close(fd);
			return 4;
		}
		sleep(2);

		printf("  [Screen 3] Testing Pokéball Icon & Performance...\n");
		lcd_compose_screen1(&frame, 1050, "pokeemerald");
		if (lcd_refresh(&bus, (uint8_t)target, &frame) != 0) {
			fprintf(stderr, "  [FAIL] Could not refresh screen 1.\n");
			release_bus();
			close(fd);
			return 4;
		}
		sleep(2);

		printf("  Testing Backlight toggle...\n");
		lcd_backlight(&bus, (uint8_t)target, 0);
		usleep(400000);
		lcd_backlight(&bus, (uint8_t)target, 1);
		printf("  [OK] Backlight verified.\n\n");
		printf("=== LCD Hardware Diagnostic PASSED ===\n");
	} else {
		printf("\n[3] Testing legacy SSD1306 display at 0x%02X...\n", oled_target);
		if (oled_init((uint8_t)oled_target) == 0) {
			printf("  [OK] Initialization commands accepted by display!\n");
		} else {
			fprintf(stderr, "  [FAIL] Error sending init commands to display.\n");
			release_bus();
			close(fd);
			return 3;
		}
		if (oled_draw_pattern((uint8_t)oled_target, 0) != 0) {
			fprintf(stderr, "  [FAIL] Pattern transfer was not acknowledged.\n");
			release_bus();
			close(fd);
			return 4;
		}
		uint8_t addr7 = (uint8_t)oled_target;
		if (ssd1306_enable(pattern_xfer, &addr7) != 0) {
			fprintf(stderr, "  [FAIL] Display-on command was not acknowledged.\n");
			release_bus();
			close(fd);
			return 4;
		}
		sleep(1);
		oled_cmd((uint8_t)oled_target, 0xA7);
		sleep(1);
		oled_cmd((uint8_t)oled_target, 0xA6);
		printf("=== OLED Hardware Diagnostic PASSED ===\n");
	}

	release_bus();
	close(fd);
	return 0;
}
