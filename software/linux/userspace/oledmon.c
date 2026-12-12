/* SPDX-License-Identifier: GPL-2.0-only */
/* Status LCD (QAPASS 1602A HD44780 over PCF8574 I2C backpack).
 * Silent if the panel is absent. Idle priority, and it
 * leaves the bus alone while a process named perf is running. */
#define _GNU_SOURCE
#include "oledmon_logic.h"

#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <sched.h>
#include <stdint.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/file.h>
#include <time.h>
#include <unistd.h>

#define GPIO_PAGE 4096
#define BUS_MASK ((1u << LCD_SDA_BIT) | (1u << LCD_SCL_BIT))

static volatile uint32_t *regs;
static struct i2c_gpio bus;

static void wr(volatile uint32_t *reg, uint32_t value)
{
	*reg = value;
	__asm__ volatile("fence iorw, iorw" ::: "memory");
}

static uint32_t rd(volatile uint32_t *reg)
{
	uint32_t value;
	__asm__ volatile("fence iorw, iorw" ::: "memory");
	value = *reg;
	__asm__ volatile("fence iorw, iorw" ::: "memory");
	return value;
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

static int gpio_open(void)
{
	int fd = open("/dev/zcore-gpio", O_RDWR);
	void *map;
	uint32_t dir, data;
	if (fd < 0)
		return -1;
	map = mmap(NULL, GPIO_PAGE, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
	if (map == MAP_FAILED) {
		close(fd);
		return -1;
	}
	regs = map;
	dir = rd(regs + 2) & ~BUS_MASK;
	wr(regs + 2, dir);
	data = rd(regs) & ~BUS_MASK;
	wr(regs, data);
	memset(&bus, 0, sizeof(bus));
	bus.data = data;
	bus.dir = dir;
	bus.commit = commit;
	bus.sample = sample;
	bus.delay = i2c_delay;
	return 0;
}

static void sleep_sec(unsigned seconds)
{
	struct timespec ts = { .tv_sec = seconds, .tv_nsec = 0 };
	while (nanosleep(&ts, &ts) != 0 && errno == EINTR)
		;
}

static void idle_priority(void)
{
	nice(10);
}

static unsigned long long counter(unsigned index)
{
	unsigned hi, lo, again;
	switch (index) {
	case 0:
		do {
			__asm__ volatile("csrr %0, %1" : "=r"(hi) : "i"(0xc80));
			__asm__ volatile("csrr %0, %1" : "=r"(lo) : "i"(0xc00));
			__asm__ volatile("csrr %0, %1" : "=r"(again) : "i"(0xc80));
		} while (hi != again);
		break;
	case 2:
		do {
			__asm__ volatile("csrr %0, %1" : "=r"(hi) : "i"(0xc82));
			__asm__ volatile("csrr %0, %1" : "=r"(lo) : "i"(0xc02));
			__asm__ volatile("csrr %0, %1" : "=r"(again) : "i"(0xc82));
		} while (hi != again);
		break;
	default:
		return 0;
	}
	return ((unsigned long long)hi << 32) | lo;
}

static int read_file(const char *path, char *buf, int cap)
{
	int fd, n;
	if (cap < 2)
		return -1;
	fd = open(path, O_RDONLY);
	if (fd < 0)
		return -1;
	n = (int)read(fd, buf, (size_t)(cap - 1));
	close(fd);
	if (n < 0)
		return -1;
	buf[n] = 0;
	return n;
}

static int proc_path(char *out, int cap, const char *pid, const char *leaf)
{
	int n = 0;
	const char *part;
	const char *parts[] = { "/proc/", pid, "/", leaf, NULL };
	int i;
	for (i = 0; parts[i]; i++)
		for (part = parts[i]; *part; part++) {
			if (n + 1 >= cap)
				return -1;
			out[n++] = *part;
		}
	out[n] = 0;
	return 0;
}

static int read_cpu(unsigned long long *busy, unsigned long long *total)
{
	char text[256];
	if (read_file("/proc/stat", text, (int)sizeof(text)) < 0)
		return -1;
	return oled_parse_cpu(text, busy, total);
}

static int read_mem(unsigned long long *total, unsigned long long *available)
{
	char text[512];
	if (read_file("/proc/meminfo", text, (int)sizeof(text)) < 0)
		return -1;
	return oled_parse_mem(text, total, available);
}

static int read_procs(struct oled_proc *out, int cap)
{
	DIR *dir = opendir("/proc");
	struct dirent *ent;
	int n = 0;
	if (!dir)
		return 0;
	while (n < cap && (ent = readdir(dir)) != NULL) {
		char path[64], text[384];
		int pid = 0, cmd = 0;
		unsigned long long ticks = 0;
		if (ent->d_name[0] < '1' || ent->d_name[0] > '9')
			continue;
		if (proc_path(path, (int)sizeof(path), ent->d_name, "stat") != 0)
			continue;
		if (read_file(path, text, (int)sizeof(text)) < 0)
			continue;
		if (oled_parse_stat(text, &pid, out[n].comm, (int)sizeof(out[n].comm),
				    &ticks) != 0)
			continue;
		out[n].pid = pid;
		out[n].ticks = ticks;
		out[n].kernel = 0;
		if (proc_path(path, (int)sizeof(path), ent->d_name, "cmdline") == 0) {
			cmd = read_file(path, text, (int)sizeof(text));
			if (cmd <= 0)
				out[n].kernel = 1;
		}
		n++;
	}
	closedir(dir);
	return n;
}

int main(void)
{
	struct lcd_frame prev_frame, next_frame;
	int have_prev = 0;
	struct oled_proc base[96], now[96];
	int panel = 0, have_base = 0, nbase = 0;
	uint8_t lcd_addr = LCD_ADDR_DEFAULT;
	unsigned long long busy0 = 0, total0 = 0, inst0 = 0, cyc0 = 0;
	unsigned screen_tick = 0;
	char name[16] = "-";

	int lockfd = open("/tmp/zcore-oled.lock", O_CREAT | O_RDWR, 0600);
	if (lockfd < 0 || flock(lockfd, LOCK_EX | LOCK_NB) != 0)
		return 0;
	idle_priority();

	memset(&prev_frame, 0, sizeof(prev_frame));

	for (;;) {
		unsigned long long busy1, total1, mem_total, mem_avail, inst1, cyc1;
		int cpu = 0, mem = 0, ipc = -1;

		if (!regs && gpio_open() != 0) {
			sleep_sec(5);
			continue;
		}
		if (!panel) {
			if (lcd_probe(&bus, &lcd_addr) != 0) {
				i2c_release_bus(&bus);
				sleep_sec(5);
				continue;
			}
			if (lcd_init(&bus, lcd_addr) != 0) {
				i2c_release_bus(&bus);
				sleep_sec(5);
				continue;
			}
			panel = 1;
			lcd_compose_greeting(&next_frame, "  Z-Core Linux  ", " RV32IMAC SOC   ");
			if (lcd_refresh(&bus, lcd_addr, &next_frame) != 0) {
				panel = 0;
				i2c_release_bus(&bus);
				sleep_sec(5);
				continue;
			}
			sleep_sec(2);
			have_base = 0;
			have_prev = 0;
			screen_tick = 0;
		}
		if (!have_base) {
			read_cpu(&busy0, &total0);
			inst0 = counter(2);
			cyc0 = counter(0);
			nbase = read_procs(base, 96);
			have_base = 1;
			have_prev = 0;
			sleep_sec(1);
			continue;
		}
		if (read_cpu(&busy1, &total1) == 0)
			cpu = cpu_percent(busy0, total0, busy1, total1);
		if (read_mem(&mem_total, &mem_avail) == 0)
			mem = mem_percent(mem_total, mem_avail);
		inst1 = counter(2);
		cyc1 = counter(0);
		if (inst1 >= inst0 && cyc1 >= cyc0)
			ipc = ipc_thousandths(inst1 - inst0, cyc1 - cyc0);

		/* Scan processes every 3s to pick the most active process and check perf */
		if ((screen_tick % 3) == 0) {
			int nnow = read_procs(now, 96);
			if (oled_perf_running(now, nnow)) {
				have_base = 0;
				have_prev = 0;
				sleep_sec(1);
				continue;
			}
			if (oled_pick_main(base, nbase, now, nnow, name, (int)sizeof(name)) != 0)
				name[0] = 0;
			memcpy(base, now, (size_t)nnow * sizeof(now[0]));
			nbase = nnow;
		}

		/* Changing screens every 3 seconds:
		 * Screen 0: Resource meters (CPU & MEM % with custom bar graphs)
		 * Screen 1: Active application + IPC + Pokéball / Z-CORE tag
		 */
		if (((screen_tick / 3) % 2) == 0)
			lcd_compose_screen0(&next_frame, cpu, mem);
		else
			lcd_compose_screen1(&next_frame, ipc, name);

		if (lcd_refresh_delta(&bus, lcd_addr, have_prev ? &prev_frame : NULL, &next_frame) != 0) {
			panel = 0;
			have_base = 0;
			have_prev = 0;
			i2c_release_bus(&bus);
			sleep_sec(5);
			continue;
		}

		memcpy(&prev_frame, &next_frame, sizeof(prev_frame));
		have_prev = 1;
		busy0 = busy1;
		total0 = total1;
		inst0 = inst1;
		cyc0 = cyc1;
		screen_tick++;
		sleep_sec(1);
	}
}
