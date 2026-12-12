/* SPDX-License-Identifier: GPL-2.0-only */
#include <stdio.h>
#include <string.h>
#include "../userspace/oledmon_logic.h"

static int failures;

static void expect(int cond, const char *msg)
{
	if (!cond) {
		fprintf(stderr, "FAIL %s\n", msg);
		failures++;
	}
}

static void test_metrics(void)
{
	char buf[32];

	expect(cpu_percent(0, 0, 25, 100) == 25, "cpu 25%");
	expect(cpu_percent(0, 0, 1, 3) == 33, "cpu truncates");
	expect(cpu_percent(0, 0, 0, 0) == 0, "cpu idle interval");
	expect(cpu_percent(10, 100, 10, 100) == 0, "cpu no delta");
	expect(cpu_percent(0, 0, 150, 100) == 100, "cpu caps at 100");
	expect(mem_percent(1000, 250) == 75, "mem used");
	expect(mem_percent(0, 0) == 0, "mem empty");
	expect(mem_percent(100, 150) == 0, "mem available above total");
	expect(ipc_thousandths(100, 200) == 500, "ipc 0.50");
	expect(ipc_thousandths(1, 0) == -1, "ipc zero cycles");
	oled_format_cpu(buf, 7);
	expect(strcmp(buf, "CPU   7%") == 0, "cpu text");
	oled_format_cpu(buf, 100);
	expect(strcmp(buf, "CPU 100%") == 0, "cpu text 100");
	oled_format_mem(buf, 48);
	expect(strcmp(buf, "MEM  48%") == 0, "mem text");
	oled_format_ipc(buf, 500);
	expect(strcmp(buf, "IPC 0.50") == 0, "ipc text");
	oled_format_ipc(buf, 1050);
	expect(strcmp(buf, "IPC 1.05") == 0, "ipc text above 1");
	oled_format_ipc(buf, -1);
	expect(strcmp(buf, "IPC --") == 0, "ipc unknown");
}

static struct oled_proc proc(int pid, const char *comm, unsigned long long ticks, int kernel)
{
	struct oled_proc p;
	memset(&p, 0, sizeof(p));
	p.pid = pid;
	snprintf(p.comm, sizeof(p.comm), "%s", comm);
	p.ticks = ticks;
	p.kernel = kernel;
	return p;
}

static void test_proc_text(void)
{
	unsigned long long busy = 0, total = 0, mem = 0, avail = 0, ticks = 0;
	char comm[16];
	int pid = 0;
	expect(oled_parse_cpu("cpu  10 20 30 40 5 6 7 8\n", &busy, &total) == 0,
	       "cpu line");
	expect(total == 126 && busy == 81, "cpu busy excludes idle and iowait");
	expect(oled_parse_cpu("cpu0 10 20 30 40\n", &busy, &total) == -1,
	       "per-cpu line is not the aggregate");
	expect(oled_parse_mem("MemTotal:       65536 kB\nMemFree: 1000 kB\n"
			      "MemAvailable:   16384 kB\n", &mem, &avail) == 0,
	       "meminfo");
	expect(mem == 65536 && avail == 16384, "meminfo values");
	expect(oled_parse_stat("12 (poke emerald) S 1 1 1 0 -1 0 0 0 0 0 15 25\n",
			       &pid, comm, (int)sizeof(comm), &ticks) == 0,
	       "stat line");
	expect(pid == 12 && ticks == 40 && strcmp(comm, "poke emerald") == 0,
	       "stat fields");
}

static void test_process_and_perf(void)
{
	struct oled_proc prev[4], now[4];
	char name[32];

	prev[0] = proc(1, "init", 10, 0);
	prev[1] = proc(2, "pokeemerald", 10, 0);
	prev[2] = proc(3, "oledmon", 10, 0);
	prev[3] = proc(4, "kworker", 10, 1);
	now[0] = proc(1, "init", 12, 0);
	now[1] = proc(2, "pokeemerald", 40, 0);
	now[2] = proc(3, "oledmon", 1000, 0);
	now[3] = proc(4, "kworker", 1000, 1);
	expect(oled_pick_main(prev, 4, now, 4, name, sizeof(name)) == 0, "pick ok");
	expect(strcmp(name, "pokeemerald") == 0, "busiest userspace process");

	now[1] = proc(9, "newborn", 500, 0);
	expect(oled_pick_main(prev, 4, now, 4, name, sizeof(name)) == 0, "known pid still wins");
	expect(strcmp(name, "init") == 0, "process without a baseline is ignored");

	now[0] = proc(1, "init", 10, 0);
	expect(oled_pick_main(prev, 4, now, 1, name, sizeof(name)) == -1, "no delta");
	expect(strcmp(name, "-") == 0, "quiet name");

	now[0] = proc(8, "perf", 1, 0);
	now[1] = proc(2, "performance", 1, 0);
	expect(oled_perf_running(now, 2) == 1, "perf is running");
	now[0] = proc(8, "vperf", 1, 0);
	expect(oled_perf_running(now, 1) == 0, "name must be exactly perf");
}

static int column_lit(const struct oled_frame *frame, int page, int bit, int x)
{
	return (frame->page[page][x] & (1u << bit)) != 0;
}

static void test_frame(void)
{
	struct oled_frame a, b;
	uint8_t dirty[OLED_PAGES];
	int x, lit;

	oled_compose(&a, 0, 0, -1, "-");
	for (x = 0, lit = 0; x < OLED_W; x++)
		lit += column_lit(&a, 1, 0, x);
	expect(lit == 0, "zero cpu bar is empty");

	oled_compose(&a, 50, 0, -1, "-");
	for (x = 0, lit = 0; x < OLED_W; x++)
		lit += column_lit(&a, 1, 0, x);
	expect(lit == 64, "50% bar covers half the width");
	expect(!column_lit(&a, 1, 0, 64), "bar stops at the midpoint");
	expect(column_lit(&a, 1, 5, 0), "bar is six pixels tall");
	expect(!column_lit(&a, 1, 6, 0), "bar stays inside its row");

	oled_compose(&a, 100, 100, 500, "pokeemerald");
	oled_compose(&b, 100, 100, 1050, "pokeemerald");
	expect(oled_dirty(&a, &b, dirty) == 1, "one page changed");
	expect(dirty[4] == 1, "ipc lives on page 4");
	expect(dirty[0] == 0, "cpu page stayed put");

	oled_compose(&b, 100, 100, 500, "pokeemerald-and-more-than-width");
	expect(!column_lit(&b, 6, 0, 126), "name stops before the last columns");
	expect(!column_lit(&b, 6, 0, 127), "last column stays clear");
}

struct payload {
	uint8_t bytes[8][160];
	int len[8];
	int n;
	int fail;
};

static int capture_xfer(void *ctx, const uint8_t *bytes, int n)
{
	struct payload *p = ctx;
	if (p->fail)
		return -1;
	if (p->n < 8 && n < 160) {
		memcpy(p->bytes[p->n], bytes, (size_t)n);
		p->len[p->n] = n;
		p->n++;
	}
	return 0;
}

static int payload_has(const struct payload *p, uint8_t a, uint8_t b)
{
	int i, j;
	for (i = 0; i < p->n; i++)
		for (j = 0; j + 1 < p->len[i]; j++)
			if (p->bytes[i][j] == a && p->bytes[i][j + 1] == b)
				return 1;
	return 0;
}

static void test_panel_bytes(void)
{
	uint8_t init[64];
	struct oled_frame a, b;
	struct payload got;
	int n, i;

	n = ssd1306_init_payload(init, (int)sizeof(init));
	expect(n > 4 && init[0] == 0x00, "init is a command stream");
	for (i = 0; i + 1 < n; i++)
		if (init[i] == 0xA8 && init[i + 1] == 0x3F)
			break;
	expect(i + 1 < n, "64-row multiplex");
	for (i = 0; i + 1 < n; i++)
		if (init[i] == 0x8D && init[i + 1] == 0x14)
			break;
	expect(i + 1 < n, "charge pump on");
	for (i = 0; i + 1 < n; i++)
		if (init[i] == 0xDB && init[i + 1] == 0x20)
			break;
	expect(i + 1 < n, "documented VCOMH reset level");
	expect(memchr(init, 0xAF, (size_t)n) == NULL, "init keeps display off until RAM is ready");
	memset(&got, 0, sizeof(got));
	expect(ssd1306_enable(capture_xfer, &got) == 0, "enable after RAM upload");
	expect(got.n == 1 && got.len[0] == 2 && got.bytes[0][0] == 0 &&
	       got.bytes[0][1] == 0xAF, "enable sends display-on command");

	oled_compose(&a, 10, 10, 500, "init");
	memset(&got, 0, sizeof(got));
	expect(ssd1306_refresh(&a, &a, capture_xfer, &got) == 0, "clean refresh");
	expect(got.n == 0, "unchanged frame sends nothing");

	oled_compose(&b, 10, 10, 250, "init");
	memset(&got, 0, sizeof(got));
	expect(ssd1306_refresh(&a, &b, capture_xfer, &got) == 0, "ipc refresh");
	expect(payload_has(&got, 0x00, 0xB4), "programs page 4");
	expect(payload_has(&got, 0x40, b.page[4][0]), "page data follows the data control byte");

	got.fail = 1;
	expect(ssd1306_refresh(&a, &b, capture_xfer, &got) == -1, "xfer failure");
}

struct sim {
	uint32_t data, dir, pin;
	int slave_pull;
	int in_frame;
	int bit;
	int ack_phase;
	int will_ack;
	int ack_done;
	int addressed;
	int ack_all;
	int stuck_sda;
	int stuck_scl;
	int recover_pulses;
	uint8_t seen[16];
	int nseen;
	int sample_bits[8];
	int sample_n;
};

static uint32_t sim_level(struct sim *s)
{
	uint32_t pin = 0;
	uint32_t bit;
	for (bit = 0; bit < 32; bit++) {
		uint32_t mask = 1u << bit;
		int driven = (s->dir & mask) != 0;
		int high = driven ? (s->data & mask) != 0 : 1;
		if (bit == OLED_SDA_BIT && s->slave_pull)
			high = 0;
		if (bit == OLED_SDA_BIT && s->stuck_sda)
			high = 0;
		if (bit == OLED_SCL_BIT && s->stuck_scl)
			high = 0;
		if (high)
			pin |= mask;
	}
	return pin;
}

static int want_ack(struct sim *s, int byte)
{
	if (s->ack_all)
		return 1;
	if (!s->addressed)
		return byte == OLED_ADDR_WR;
	return 1;
}

static void sim_react(struct sim *s, uint32_t prev)
{
	int scl = (s->pin & (1u << OLED_SCL_BIT)) != 0;
	int sda = (s->pin & (1u << OLED_SDA_BIT)) != 0;
	int pscl = (prev & (1u << OLED_SCL_BIT)) != 0;
	int psda = (prev & (1u << OLED_SDA_BIT)) != 0;
	if (scl && psda && !sda) {
		s->in_frame = 1;
		s->bit = 0;
		s->ack_phase = 0;
		s->will_ack = 0;
		s->ack_done = 0;
		s->addressed = 0;
		s->slave_pull = 0;
		s->sample_n = 0;
	}
	if (scl && !psda && sda) {
		s->in_frame = 0;
		s->slave_pull = 0;
	}
	if (!pscl && scl && s->recover_pulses > 0 && --s->recover_pulses == 0)
		s->stuck_sda = 0;
	if (s->in_frame && !pscl && scl) {
		if (!s->ack_phase) {
			s->sample_bits[s->bit] = sda;
			s->bit++;
			if (s->bit == 8) {
				int byte = 0, i;
				for (i = 0; i < 8; i++)
					byte = (byte << 1) | (s->sample_bits[i] ? 1 : 0);
				if (s->nseen < 16)
					s->seen[s->nseen++] = (uint8_t)byte;
				s->will_ack = want_ack(s, byte);
				if (s->will_ack && !s->addressed)
					s->addressed = 1;
				s->ack_phase = 1;
				s->sample_n = 8;
			}
		} else {
			s->ack_phase = 0;
			s->bit = 0;
			s->ack_done = 1;
		}
	}
	if (s->in_frame && pscl && !scl) {
		if (s->ack_phase && s->bit == 8)
			s->slave_pull = s->will_ack;
		if (s->ack_done) {
			s->slave_pull = 0;
			s->ack_done = 0;
		}
	}
}

static void sim_commit(void *ctx, uint32_t data, uint32_t dir)
{
	struct sim *s = ctx;
	uint32_t prev;
	s->data = data;
	s->dir = dir;
	prev = s->pin;
	s->pin = sim_level(s);
	sim_react(s, prev);
	s->pin = sim_level(s);
}

static uint32_t sim_sample(void *ctx)
{
	return ((struct sim *)ctx)->pin;
}

static void sim_init(struct sim *s, struct i2c_gpio *bus)
{
	memset(s, 0, sizeof(*s));
	memset(bus, 0, sizeof(*bus));
	s->pin = sim_level(s);
	bus->commit = sim_commit;
	bus->sample = sim_sample;
	bus->ctx = s;
}

static void test_i2c(void)
{
	struct sim sim;
	struct i2c_gpio bus;
	uint8_t msg[2];
	uint32_t kept = (1u << 4);

	sim_init(&sim, &bus);
	bus.data = kept;
	bus.dir = kept;
	msg[0] = OLED_ADDR_WR;
	msg[1] = 0xAE;
	expect(i2c_write(&bus, msg, 2) == 0, "panel acks");
	expect(sim.nseen == 2 && sim.seen[0] == OLED_ADDR_WR && sim.seen[1] == 0xAE,
	       "address then command");
	expect((bus.dir & ((1u << OLED_SDA_BIT) | (1u << OLED_SCL_BIT))) == 0,
	       "bus released after stop");
	expect((bus.data & kept) == kept && (bus.dir & kept) == kept,
	       "other gpio bits survive");

	sim_init(&sim, &bus);
	msg[0] = (uint8_t)(0x3D << 1);
	expect(i2c_write(&bus, msg, 1) == -1, "missing panel nacks");
	expect((bus.dir & ((1u << OLED_SDA_BIT) | (1u << OLED_SCL_BIT))) == 0,
	       "nack releases both lines");

	sim_init(&sim, &bus);
	sim.stuck_sda = 1;
	sim.pin = sim_level(&sim);
	expect(i2c_write(&bus, msg, 1) == -1, "stuck bus");
	expect(sim.nseen == 0, "stuck bus is not clocked");

	sim_init(&sim, &bus);
	sim.stuck_sda = 1;
	sim.recover_pulses = 3;
	sim.pin = sim_level(&sim);
	expect(i2c_recover_bus(&bus) == 0, "recovery clocks release interrupted slave");
	expect(sim.recover_pulses == 0, "recovery sends enough clocks");
	expect((bus.dir & ((1u << OLED_SDA_BIT) | (1u << OLED_SCL_BIT))) == 0,
	       "recovery leaves lines released");

	sim_init(&sim, &bus);
	sim.stuck_scl = 1;
	sim.pin = sim_level(&sim);
	expect(i2c_recover_bus(&bus) == -1, "clock stuck low times out");
	expect((bus.dir & ((1u << OLED_SDA_BIT) | (1u << OLED_SCL_BIT))) == 0,
	       "clock timeout leaves lines released");

	sim_init(&sim, &bus);
	sim.ack_all = 1;
	msg[0] = 0x80;
	expect(i2c_write(&bus, msg, 1) == 0, "single byte");
	expect(sim.nseen == 1 && sim.seen[0] == 0x80, "data is sent msb first");
}

static void test_lcd_logic(void)
{
	char bar[8];
	struct lcd_frame f;

	/* Test bar formatting */
	lcd_format_bar(bar, 5, 0);
	expect(strcmp(bar, "     ") == 0, "lcd bar 0%");

	lcd_format_bar(bar, 5, 20);
	expect(bar[0] == (char)LCD_CHAR_BAR5 && strcmp(bar + 1, "    ") == 0, "lcd bar 20%");

	lcd_format_bar(bar, 5, 24);
	expect(bar[0] == (char)LCD_CHAR_BAR5 && bar[1] == (char)LCD_CHAR_BAR1 && strcmp(bar + 2, "   ") == 0, "lcd bar 24%");

	lcd_format_bar(bar, 5, 50);
	expect(bar[0] == (char)LCD_CHAR_BAR5 && bar[1] == (char)LCD_CHAR_BAR5 && bar[2] == (char)LCD_CHAR_BAR3 && strcmp(bar + 3, "  ") == 0, "lcd bar 50%");

	lcd_format_bar(bar, 5, 100);
	expect(bar[0] == (char)LCD_CHAR_BAR5 && bar[1] == (char)LCD_CHAR_BAR5 && bar[2] == (char)LCD_CHAR_BAR5 && bar[3] == (char)LCD_CHAR_BAR5 && bar[4] == (char)LCD_CHAR_BAR5, "lcd bar 100%");

	/* Test screen 0 (CPU / MEM gauges) */
	lcd_compose_screen0(&f, 25, 48);
	expect(strlen(f.text[0]) == 16, "screen 0 line 0 is 16 chars");
	expect(strlen(f.text[1]) == 16, "screen 0 line 1 is 16 chars");
	expect(strncmp(f.text[0], "CPU  25% [", 10) == 0, "screen 0 line 0 prefix");
	expect(f.text[0][15] == ']', "screen 0 line 0 bracket");
	expect(strncmp(f.text[1], "MEM  48% [", 10) == 0, "screen 0 line 1 prefix");
	expect(f.text[1][15] == ']', "screen 0 line 1 bracket");

	/* Test screen 1 (Pokeemerald) */
	lcd_compose_screen1(&f, 1050, "pokeemerald");
	expect(strlen(f.text[0]) == 16, "screen 1 line 0 is 16 chars");
	expect(strlen(f.text[1]) == 16, "screen 1 line 1 is 16 chars");
	expect(f.text[0][0] == (char)LCD_CHAR_POKE, "screen 1 pokeball icon");
	expect(strstr(f.text[0], "pokeemerald") != NULL, "screen 1 pokeemerald name");
	expect(strcmp(f.text[1], "IPC 1.05  Z-CORE") == 0, "screen 1 ipc text");

	/* Test screen 1 (Doom) */
	lcd_compose_screen1(&f, 500, "doom");
	expect(strlen(f.text[0]) == 16, "screen 1 doom is 16 chars");
	expect(strcmp(f.text[0], "APP: doom       ") == 0, "screen 1 doom line 0");
	expect(strcmp(f.text[1], "IPC 0.50  Z-CORE") == 0, "screen 1 doom ipc");

	/* Test screen 1 (Idle) */
	lcd_compose_screen1(&f, -1, "-");
	expect(strcmp(f.text[0], "APP: (idle)     ") == 0, "screen 1 idle line 0");
	expect(strcmp(f.text[1], "IPC --    Z-CORE") == 0, "screen 1 idle ipc");

	/* Test greeting screen */
	lcd_compose_greeting(&f, "  Z-Core Linux  ", " RV32IMAC SOC   ");
	expect(strcmp(f.text[0], "  Z-Core Linux  ") == 0, "greeting line 0");
	expect(strcmp(f.text[1], " RV32IMAC SOC   ") == 0, "greeting line 1");
}

static void test_lcd_i2c(void)
{
	struct sim sim;
	struct i2c_gpio bus;
	struct lcd_frame f;
	uint8_t found_addr = 0;

	sim_init(&sim, &bus);
	sim.ack_all = 1;

	/* Command 0x80 (Set DDRAM address 0x00) */
	expect(lcd_write_cmd(&bus, 0x27, 0x80) == 0, "lcd write cmd acks");
	expect(sim.nseen == 5, "5 bytes sent for 4-bit cmd");
	expect(sim.seen[0] == (0x27 << 1), "i2c addr byte");
	/* High nibble 0x80 */
	expect(sim.seen[1] == (0x80 | PCF_BL | PCF_EN), "high nibble en pulse");
	expect(sim.seen[2] == (0x80 | PCF_BL), "high nibble en low");
	/* Low nibble 0x00 */
	expect(sim.seen[3] == (0x00 | PCF_BL | PCF_EN), "low nibble en pulse");
	expect(sim.seen[4] == (0x00 | PCF_BL), "low nibble en low");

	/* Data byte 'A' (0x41) */
	sim_init(&sim, &bus);
	sim.ack_all = 1;
	expect(lcd_write_data(&bus, 0x27, 0x41) == 0, "lcd write data acks");
	expect(sim.nseen == 5, "5 bytes sent for data");
	expect(sim.seen[1] == (0x40 | PCF_RS | PCF_BL | PCF_EN), "data high nibble with RS");
	expect(sim.seen[2] == (0x40 | PCF_RS | PCF_BL), "data high nibble en low");
	expect(sim.seen[3] == (0x10 | PCF_RS | PCF_BL | PCF_EN), "data low nibble with RS");
	expect(sim.seen[4] == (0x10 | PCF_RS | PCF_BL), "data low nibble en low");

	/* Line write test */
	sim_init(&sim, &bus);
	sim.ack_all = 1;
	expect(lcd_write_line(&bus, 0x27, 0, "1234567890123456") == 0, "lcd write line acks");
	expect(sim.seen[0] == (0x27 << 1), "i2c addr byte");

	/* Full screen refresh */
	sim_init(&sim, &bus);
	sim.ack_all = 1;
	lcd_compose_screen0(&f, 100, 50);
	expect(lcd_refresh(&bus, 0x27, &f) == 0, "lcd refresh acks");

	/* Refresh delta test - identical frames send 0 bytes */
	{
		struct lcd_frame f2;
		sim_init(&sim, &bus);
		sim.ack_all = 1;
		lcd_compose_screen0(&f2, 100, 50);
		expect(lcd_refresh_delta(&bus, 0x27, &f, &f2) == 0, "lcd delta refresh identical");
		expect(sim.nseen == 0, "no bytes sent for identical frames");

		/* Refresh delta test - row 0 changed sends bytes */
		lcd_compose_screen0(&f2, 50, 50);
		expect(lcd_refresh_delta(&bus, 0x27, &f, &f2) == 0, "lcd delta refresh 1 row");
		expect(sim.nseen > 0, "bytes sent for modified row");
	}

	/* Probe test */
	sim_init(&sim, &bus);
	sim.ack_all = 1;
	expect(lcd_probe(&bus, &found_addr) == 0, "lcd probe finds addr");
	expect(found_addr == 0x27, "lcd probe detected 0x27 first candidate");
}

int main(void)
{
	test_metrics();
	test_proc_text();
	test_process_and_perf();
	test_frame();
	test_panel_bytes();
	test_i2c();
	test_lcd_logic();
	test_lcd_i2c();
	if (failures) {
		fprintf(stderr, "%d failure(s)\n", failures);
		return 1;
	}
	puts("ok");
	return 0;
}
