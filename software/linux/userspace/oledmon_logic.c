/* SPDX-License-Identifier: GPL-2.0-only */
#define _GNU_SOURCE
#include "oledmon_logic.h"

#include <stdio.h>
#include <string.h>
#include <unistd.h>

/* 5x7 glyphs, column-major, bit 0 at the top. Index is ASCII minus 32. */
#include "oledmon_font.inc"

#define SDA (1u << OLED_SDA_BIT)
#define SCL (1u << OLED_SCL_BIT)
#define BUS (SDA | SCL)

static void pixel(struct oled_frame *frame, int x, int y)
{
	if ((unsigned)x >= OLED_W || (unsigned)y >= OLED_H)
		return;
	frame->page[y / 8][x] |= (uint8_t)(1u << (y % 8));
}

static void draw_glyph(struct oled_frame *frame, int x, int y, unsigned char ch)
{
	const uint8_t *cols;
	int c, r;
	if (ch < 32 || ch > 127)
		ch = '?';
	cols = font5x7[ch - 32];
	for (c = 0; c < 5; c++)
		for (r = 0; r < 7; r++)
			if (cols[c] & (1u << r))
				pixel(frame, x + c, y + r);
}

static void draw_text(struct oled_frame *frame, int x, int y, const char *text)
{
	for (; text && *text; text++) {
		if (x > OLED_W - 6)
			break;
		draw_glyph(frame, x, y, *text);
		x += 6;
	}
}

static void draw_bar(struct oled_frame *frame, int y, int percent)
{
	int width, x, row;
	if (percent < 0)
		percent = 0;
	if (percent > 100)
		percent = 100;
	width = percent * OLED_W / 100;
	for (x = 0; x < width; x++)
		for (row = 0; row < 6; row++)
			pixel(frame, x, y + row);
}

void oled_clear(struct oled_frame *frame)
{
	memset(frame, 0, sizeof(*frame));
}

void oled_format_cpu(char *out, int percent)
{
	if (percent < 0)
		percent = 0;
	if (percent > 100)
		percent = 100;
	sprintf(out, "CPU %3d%%", percent);
}

void oled_format_mem(char *out, int percent)
{
	if (percent < 0)
		percent = 0;
	if (percent > 100)
		percent = 100;
	sprintf(out, "MEM %3d%%", percent);
}

void oled_format_ipc(char *out, int thousandths)
{
	unsigned whole, frac;
	if (thousandths < 0) {
		sprintf(out, "IPC --");
		return;
	}
	if (thousandths > 99999)
		thousandths = 99999;
	whole = (unsigned)thousandths / 1000;
	frac = ((unsigned)thousandths % 1000) / 10;
	sprintf(out, "IPC %u.%02u", whole, frac);
}

void oled_compose(struct oled_frame *frame, int cpu, int mem,
		  int ipc_thousandths, const char *proc)
{
	char line[24];
	oled_clear(frame);
	oled_format_cpu(line, cpu);
	draw_text(frame, 0, 0, line);
	draw_bar(frame, 8, cpu);
	oled_format_mem(line, mem);
	draw_text(frame, 0, 16, line);
	draw_bar(frame, 24, mem);
	oled_format_ipc(line, ipc_thousandths);
	draw_text(frame, 0, 32, line);
	draw_text(frame, 0, 48, (proc && proc[0]) ? proc : "-");
}

int oled_dirty(const struct oled_frame *prev, const struct oled_frame *next,
	       uint8_t dirty[OLED_PAGES])
{
	int page, n = 0;
	for (page = 0; page < OLED_PAGES; page++) {
		dirty[page] = memcmp(prev->page[page], next->page[page], OLED_W) != 0;
		n += dirty[page];
	}
	return n;
}

/* Custom character definitions: 5x8 pixels (top 7 rows used, row 7 margin) */
static const uint8_t lcd_custom_chars[7][8] = {
	/* 1: Bar 1/5 */
	{ 0x10, 0x10, 0x10, 0x10, 0x10, 0x10, 0x10, 0x00 },
	/* 2: Bar 2/5 */
	{ 0x18, 0x18, 0x18, 0x18, 0x18, 0x18, 0x18, 0x00 },
	/* 3: Bar 3/5 */
	{ 0x1C, 0x1C, 0x1C, 0x1C, 0x1C, 0x1C, 0x1C, 0x00 },
	/* 4: Bar 4/5 */
	{ 0x1E, 0x1E, 0x1E, 0x1E, 0x1E, 0x1E, 0x1E, 0x00 },
	/* 5: Bar 5/5 (Solid) */
	{ 0x1F, 0x1F, 0x1F, 0x1F, 0x1F, 0x1F, 0x1F, 0x00 },
	/* 6: CPU / Chip Icon */
	{ 0x0E, 0x15, 0x1F, 0x11, 0x1F, 0x15, 0x0E, 0x00 },
	/* 7: Pokéball Icon */
	{ 0x0E, 0x1F, 0x1B, 0x15, 0x1B, 0x11, 0x0E, 0x00 }
};

void lcd_format_bar(char *bar, int max_cells, int percent)
{
	int total_dots, dots, i;
	if (max_cells <= 0)
		return;
	if (percent < 0)
		percent = 0;
	if (percent > 100)
		percent = 100;
	total_dots = max_cells * 5;
	dots = (percent * total_dots + 50) / 100;
	if (dots > total_dots)
		dots = total_dots;
	for (i = 0; i < max_cells; i++) {
		if (dots >= (i + 1) * 5) {
			bar[i] = (char)LCD_CHAR_BAR5;
		} else if (dots <= i * 5) {
			bar[i] = ' ';
		} else {
			int rem = dots - (i * 5);
			bar[i] = (char)(LCD_CHAR_BAR1 + rem - 1);
		}
	}
	bar[max_cells] = '\0';
}

void lcd_compose_screen0(struct lcd_frame *frame, int cpu, int mem)
{
	char bar_cpu[LCD_BAR_CELLS + 1];
	char bar_mem[LCD_BAR_CELLS + 1];
	if (cpu < 0) cpu = 0;
	if (cpu > 100) cpu = 100;
	if (mem < 0) mem = 0;
	if (mem > 100) mem = 100;
	lcd_format_bar(bar_cpu, LCD_BAR_CELLS, cpu);
	lcd_format_bar(bar_mem, LCD_BAR_CELLS, mem);
	snprintf(frame->text[0], sizeof(frame->text[0]), "CPU %3d%% [%s]", cpu, bar_cpu);
	snprintf(frame->text[1], sizeof(frame->text[1]), "MEM %3d%% [%s]", mem, bar_mem);
}

void lcd_compose_screen1(struct lcd_frame *frame, int ipc_thousandths, const char *proc)
{
	/* Row 0: Active process */
	if (proc && strcmp(proc, "pokeemerald") == 0) {
		snprintf(frame->text[0], sizeof(frame->text[0]), "%c pokeemerald   ", (char)LCD_CHAR_POKE);
	} else if (proc && proc[0] && strcmp(proc, "-") != 0) {
		snprintf(frame->text[0], sizeof(frame->text[0]), "APP: %-11.11s", proc);
	} else {
		snprintf(frame->text[0], sizeof(frame->text[0]), "APP: (idle)     ");
	}

	/* Row 1: IPC */
	if (ipc_thousandths < 0) {
		snprintf(frame->text[1], sizeof(frame->text[1]), "IPC --    Z-CORE");
	} else {
		unsigned whole, frac;
		if (ipc_thousandths > 99999)
			ipc_thousandths = 99999;
		whole = (unsigned)ipc_thousandths / 1000;
		frac = ((unsigned)ipc_thousandths % 1000) / 10;
		if (whole < 10)
			snprintf(frame->text[1], sizeof(frame->text[1]), "IPC %u.%02u  Z-CORE", whole, frac);
		else
			snprintf(frame->text[1], sizeof(frame->text[1]), "IPC %2u.%01u Z-CORE", whole, frac / 10);
	}
}

void lcd_compose_greeting(struct lcd_frame *frame, const char *line1, const char *line2)
{
	snprintf(frame->text[0], sizeof(frame->text[0]), "%-16.16s", line1 ? line1 : "");
	snprintf(frame->text[1], sizeof(frame->text[1]), "%-16.16s", line2 ? line2 : "");
}

static int lcd_write_nibble(struct i2c_gpio *bus, uint8_t addr7, uint8_t nibble, int rs)
{
	uint8_t data = (uint8_t)(((nibble & 0x0F) << 4) | PCF_BL | (rs ? PCF_RS : 0));
	uint8_t pkt[3];
	pkt[0] = (uint8_t)(addr7 << 1);
	pkt[1] = (uint8_t)(data | PCF_EN);
	pkt[2] = data;
	return i2c_write(bus, pkt, 3);
}

static int lcd_write_byte(struct i2c_gpio *bus, uint8_t addr7, uint8_t byte, int rs)
{
	uint8_t hi = (uint8_t)(byte & 0xF0);
	uint8_t lo = (uint8_t)((byte << 4) & 0xF0);
	uint8_t ctrl = (uint8_t)(PCF_BL | (rs ? PCF_RS : 0));
	uint8_t pkt[5];
	pkt[0] = (uint8_t)(addr7 << 1);
	pkt[1] = (uint8_t)(hi | ctrl | PCF_EN);
	pkt[2] = (uint8_t)(hi | ctrl);
	pkt[3] = (uint8_t)(lo | ctrl | PCF_EN);
	pkt[4] = (uint8_t)(lo | ctrl);
	return i2c_write(bus, pkt, 5);
}

int lcd_write_cmd(struct i2c_gpio *bus, uint8_t addr7, uint8_t cmd)
{
	return lcd_write_byte(bus, addr7, cmd, 0);
}

int lcd_write_data(struct i2c_gpio *bus, uint8_t addr7, uint8_t data)
{
	return lcd_write_byte(bus, addr7, data, 1);
}

int lcd_load_custom_chars(struct i2c_gpio *bus, uint8_t addr7)
{
	int i, row;
	for (i = 0; i < 7; i++) {
		uint8_t cgram_cmd = (uint8_t)(0x40 | ((i + 1) * 8));
		if (lcd_write_cmd(bus, addr7, cgram_cmd) != 0)
			return -1;
		for (row = 0; row < 8; row++) {
			if (lcd_write_data(bus, addr7, lcd_custom_chars[i][row]) != 0)
				return -1;
		}
	}
	return lcd_write_cmd(bus, addr7, 0x80);
}

int lcd_init(struct i2c_gpio *bus, uint8_t addr7)
{
	if (i2c_recover_bus(bus) != 0)
		return -1;

	usleep(50000);

	if (lcd_write_nibble(bus, addr7, 0x03, 0) != 0)
		return -1;
	usleep(5000);

	if (lcd_write_nibble(bus, addr7, 0x03, 0) != 0)
		return -1;
	usleep(200);

	if (lcd_write_nibble(bus, addr7, 0x03, 0) != 0)
		return -1;
	usleep(200);

	if (lcd_write_nibble(bus, addr7, 0x02, 0) != 0)
		return -1;
	usleep(200);

	if (lcd_write_cmd(bus, addr7, 0x28) != 0)
		return -1;
	usleep(50);

	if (lcd_write_cmd(bus, addr7, 0x08) != 0)
		return -1;
	usleep(50);

	if (lcd_write_cmd(bus, addr7, 0x01) != 0)
		return -1;
	usleep(2000);

	if (lcd_write_cmd(bus, addr7, 0x06) != 0)
		return -1;
	usleep(50);

	if (lcd_write_cmd(bus, addr7, 0x0C) != 0)
		return -1;
	usleep(50);

	if (lcd_load_custom_chars(bus, addr7) != 0)
		return -1;

	return 0;
}

int lcd_write_line(struct i2c_gpio *bus, uint8_t addr7, int row, const char *text)
{
	uint8_t pkt[1 + 4 + (LCD_COLS * 4)];
	int idx = 0;
	int col;
	uint8_t ddr_cmd = (uint8_t)(row == 0 ? 0x80 : 0xC0);
	uint8_t hi, lo;

	pkt[idx++] = (uint8_t)(addr7 << 1);

	/* DDRAM address command */
	hi = (uint8_t)(ddr_cmd & 0xF0);
	lo = (uint8_t)((ddr_cmd << 4) & 0xF0);
	pkt[idx++] = (uint8_t)(hi | PCF_BL | PCF_EN);
	pkt[idx++] = (uint8_t)(hi | PCF_BL);
	pkt[idx++] = (uint8_t)(lo | PCF_BL | PCF_EN);
	pkt[idx++] = (uint8_t)(lo | PCF_BL);

	/* 16 character data bytes */
	for (col = 0; col < LCD_COLS; col++) {
		uint8_t ch = text ? (uint8_t)text[col] : ' ';
		if (ch == 0)
			ch = ' ';
		hi = (uint8_t)(ch & 0xF0);
		lo = (uint8_t)((ch << 4) & 0xF0);
		pkt[idx++] = (uint8_t)(hi | PCF_RS | PCF_BL | PCF_EN);
		pkt[idx++] = (uint8_t)(hi | PCF_RS | PCF_BL);
		pkt[idx++] = (uint8_t)(lo | PCF_RS | PCF_BL | PCF_EN);
		pkt[idx++] = (uint8_t)(lo | PCF_RS | PCF_BL);
	}

	return i2c_write(bus, pkt, idx);
}

int lcd_refresh_delta(struct i2c_gpio *bus, uint8_t addr7,
		      const struct lcd_frame *prev, const struct lcd_frame *next)
{
	int row;
	for (row = 0; row < LCD_ROWS; row++) {
		if (prev && memcmp(prev->text[row], next->text[row], LCD_COLS) == 0)
			continue;
		if (lcd_write_line(bus, addr7, row, next->text[row]) != 0)
			return -1;
	}
	return 0;
}

int lcd_refresh(struct i2c_gpio *bus, uint8_t addr7, const struct lcd_frame *frame)
{
	return lcd_refresh_delta(bus, addr7, NULL, frame);
}

int lcd_backlight(struct i2c_gpio *bus, uint8_t addr7, int on)
{
	uint8_t pkt[2];
	pkt[0] = (uint8_t)(addr7 << 1);
	pkt[1] = (uint8_t)(on ? PCF_BL : 0);
	return i2c_write(bus, pkt, 2);
}

int lcd_probe(struct i2c_gpio *bus, uint8_t *found_addr)
{
	static const uint8_t candidates[] = {
		0x27, 0x3F,
		0x20, 0x21, 0x22, 0x23, 0x24, 0x25, 0x26,
		0x38, 0x39, 0x3A, 0x3B, 0x3C, 0x3D, 0x3E
	};
	int i;
	uint8_t addr;

	for (i = 0; i < (int)(sizeof(candidates) / sizeof(candidates[0])); i++) {
		addr = candidates[i];
		uint8_t byte = (uint8_t)(addr << 1);
		if (i2c_write(bus, &byte, 1) == 0) {
			*found_addr = addr;
			return 0;
		}
	}
	for (addr = 0x08; addr <= 0x77; addr++) {
		uint8_t byte = (uint8_t)(addr << 1);
		if (i2c_write(bus, &byte, 1) == 0) {
			*found_addr = addr;
			return 0;
		}
	}
	return -1;
}

int cpu_percent(unsigned long long busy0, unsigned long long total0,
		unsigned long long busy1, unsigned long long total1)
{
	unsigned long long busy, total;
	if (total1 < total0 || busy1 < busy0)
		return 0;
	total = total1 - total0;
	busy = busy1 - busy0;
	if (total == 0)
		return 0;
	if (busy >= total)
		return 100;
	return (int)(busy * 100 / total);
}

int mem_percent(unsigned long long total, unsigned long long available)
{
	if (total == 0 || available >= total)
		return 0;
	return (int)((total - available) * 100 / total);
}

int ipc_thousandths(unsigned long long inst, unsigned long long cycles)
{
	unsigned long long value;
	if (cycles == 0)
		return -1;
	if (inst > ~0ull / 1000)
		return 99999;
	value = inst * 1000 / cycles;
	if (value > 99999)
		return 99999;
	return (int)value;
}

static const struct oled_proc *find_pid(const struct oled_proc *list, int n, int pid)
{
	int i;
	for (i = 0; i < n; i++)
		if (list[i].pid == pid)
			return &list[i];
	return NULL;
}

int oled_pick_main(const struct oled_proc *prev, int nprev,
		   const struct oled_proc *now, int nnow,
		   char *name, int name_len)
{
	int i, best = -1;
	unsigned long long best_delta = 0;
	if (name_len < 2)
		return -1;
	for (i = 0; i < nnow; i++) {
		const struct oled_proc *was;
		unsigned long long delta;
		if (now[i].kernel || strcmp(now[i].comm, "oledmon") == 0 ||
		    strcmp(now[i].comm, "lcdmon") == 0)
			continue;
		was = find_pid(prev, nprev, now[i].pid);
		if (!was || now[i].ticks < was->ticks)
			continue;
		delta = now[i].ticks - was->ticks;
		if (delta == 0)
			continue;
		if (best < 0 || delta > best_delta) {
			best = i;
			best_delta = delta;
		}
	}
	if (best < 0) {
		snprintf(name, (size_t)name_len, "-");
		return -1;
	}
	snprintf(name, (size_t)name_len, "%s", now[best].comm);
	return 0;
}

static const char *skip_ws(const char *s)
{
	while (*s == ' ' || *s == '\t')
		s++;
	return s;
}

static int take_u64(const char **cursor, unsigned long long *out)
{
	const char *s = skip_ws(*cursor);
	unsigned long long value = 0;
	if (*s < '0' || *s > '9')
		return -1;
	while (*s >= '0' && *s <= '9') {
		value = value * 10 + (unsigned)(*s - '0');
		s++;
	}
	*out = value;
	*cursor = s;
	return 0;
}

int oled_parse_cpu(const char *text, unsigned long long *busy,
		   unsigned long long *total)
{
	unsigned long long field[10];
	int n = 0;
	const char *s;
	if (strncmp(text, "cpu", 3) != 0 || (text[3] != ' ' && text[3] != '\t'))
		return -1;
	s = text + 3;
	while (n < 10 && take_u64(&s, &field[n]) == 0)
		n++;
	if (n < 4)
		return -1;
	*total = 0;
	for (int i = 0; i < n; i++)
		*total += field[i];
	*busy = *total - field[3];
	if (n > 4)
		*busy -= field[4];
	return 0;
}

int oled_parse_mem(const char *text, unsigned long long *total,
		   unsigned long long *available)
{
	const char *line = text;
	int saw_total = 0, saw_avail = 0;
	*total = 0;
	*available = 0;
	while (*line) {
		const char *next = strchr(line, '\n');
		const char *cursor;
		unsigned long long value;
		if (strncmp(line, "MemTotal:", 9) == 0) {
			cursor = line + 9;
			if (take_u64(&cursor, &value) == 0) {
				*total = value;
				saw_total = 1;
			}
		} else if (strncmp(line, "MemAvailable:", 13) == 0) {
			cursor = line + 13;
			if (take_u64(&cursor, &value) == 0) {
				*available = value;
				saw_avail = 1;
			}
		}
		if (!next)
			break;
		line = next + 1;
	}
	return (saw_total && saw_avail) ? 0 : -1;
}

int oled_parse_stat(const char *text, int *pid, char *comm, int comm_len,
		    unsigned long long *ticks)
{
	const char *open, *close, *cursor;
	unsigned long long field[16], value;
	int n = 0, len;
	if (comm_len < 2 || take_u64(&text, &value) != 0)
		return -1;
	*pid = (int)value;
	open = strchr(text, '(');
	close = strrchr(text, ')');
	if (!open || !close || close < open)
		return -1;
	len = (int)(close - open - 1);
	if (len < 0)
		return -1;
	if (len >= comm_len)
		len = comm_len - 1;
	memcpy(comm, open + 1, (size_t)len);
	comm[len] = 0;
	cursor = skip_ws(close + 1);
	while (*cursor && *cursor != ' ' && *cursor != '\t' && *cursor != '\n')
		cursor++;
	while (n < 16) {
		const char *num = skip_ws(cursor);
		if (*num == '-')
			num++;
		cursor = num;
		if (take_u64(&cursor, &field[n]) != 0)
			break;
		n++;
	}
	if (n < 12)
		return -1;
	*ticks = field[10] + field[11];
	return 0;
}

int oled_perf_running(const struct oled_proc *now, int n)
{
	int i;
	for (i = 0; i < n; i++)
		if (strcmp(now[i].comm, "perf") == 0)
			return 1;
	return 0;
}

static void touch(struct i2c_gpio *bus)
{
	bus->commit(bus->ctx, bus->data, bus->dir);
	if (bus->delay)
		bus->delay(bus->ctx);
}

static void release_bit(struct i2c_gpio *bus, uint32_t mask)
{
	bus->dir &= ~mask;
	bus->data &= ~mask;
	touch(bus);
}

static void low_bit(struct i2c_gpio *bus, uint32_t mask)
{
	bus->data &= ~mask;
	bus->dir |= mask;
	touch(bus);
}

void i2c_release_bus(struct i2c_gpio *bus)
{
	bus->dir &= ~BUS;
	bus->data &= ~BUS;
	touch(bus);
}

static int line_high(struct i2c_gpio *bus, uint32_t mask)
{
	return (bus->sample(bus->ctx) & mask) != 0;
}

static int clock_high(struct i2c_gpio *bus)
{
	int tries;
	release_bit(bus, SCL);
	for (tries = 0; tries < 1000; tries++) {
		if (line_high(bus, SCL))
			return 0;
		if (bus->delay)
			bus->delay(bus->ctx);
	}
	return -1;
}

int i2c_recover_bus(struct i2c_gpio *bus)
{
	int pulse;
	i2c_release_bus(bus);
	for (pulse = 0; pulse < 9 && !line_high(bus, SDA); pulse++) {
		low_bit(bus, SCL);
		if (clock_high(bus) != 0) {
			i2c_release_bus(bus);
			return -1;
		}
	}
	low_bit(bus, SCL);
	low_bit(bus, SDA);
	if (clock_high(bus) != 0) {
		i2c_release_bus(bus);
		return -1;
	}
	release_bit(bus, SDA);
	return line_high(bus, SDA) ? 0 : -1;
}

static void i2c_start(struct i2c_gpio *bus)
{
	low_bit(bus, SDA);
	low_bit(bus, SCL);
}

static int i2c_stop(struct i2c_gpio *bus)
{
	low_bit(bus, SDA);
	if (clock_high(bus) != 0) {
		i2c_release_bus(bus);
		return -1;
	}
	release_bit(bus, SDA);
	return 0;
}

static int put_bit(struct i2c_gpio *bus, int one)
{
	if (one)
		release_bit(bus, SDA);
	else
		low_bit(bus, SDA);
	if (clock_high(bus) != 0)
		return -1;
	low_bit(bus, SCL);
	return 0;
}

static int put_byte(struct i2c_gpio *bus, uint8_t byte)
{
	int bit, nack;
	for (bit = 7; bit >= 0; bit--)
		if (put_bit(bus, (byte >> bit) & 1) != 0)
			return -1;
	release_bit(bus, SDA);
	if (clock_high(bus) != 0)
		return -1;
	nack = line_high(bus, SDA);
	low_bit(bus, SCL);
	return nack ? -1 : 0;
}

int i2c_write(struct i2c_gpio *bus, const uint8_t *bytes, int n)
{
	int i;
	if (n <= 0)
		return -1;
	if (!line_high(bus, SDA) || !line_high(bus, SCL)) {
		i2c_release_bus(bus);
		return -1;
	}
	i2c_start(bus);
	for (i = 0; i < n; i++) {
		if (put_byte(bus, bytes[i])) {
			i2c_stop(bus);
			i2c_release_bus(bus);
			return -1;
		}
	}
	return i2c_stop(bus);
}

int ssd1306_init_payload(uint8_t *dst, int cap)
{
	static const uint8_t init[] = {
		0x00,
		0xAE,
		0xD5, 0x80,
		0xA8, 0x3F,
		0xD3, 0x00,
		0x40,
		0x8D, 0x14,
		0x20, 0x02,
		0xA1,
		0xC8,
		0xDA, 0x12,
		0x81, 0xCF,
		0xD9, 0xF1,
		0xDB, 0x20,
		0xA4,
		0xA6
	};
	if (cap < (int)sizeof(init))
		return -1;
	memcpy(dst, init, sizeof(init));
	return (int)sizeof(init);
}

int ssd1306_refresh(const struct oled_frame *prev, const struct oled_frame *next,
		    int (*xfer)(void *ctx, const uint8_t *bytes, int n), void *ctx)
{
	int page;
	for (page = 0; page < OLED_PAGES; page++) {
		uint8_t cmd[4];
		uint8_t data[1 + OLED_W];
		if (memcmp(prev->page[page], next->page[page], OLED_W) == 0)
			continue;
		cmd[0] = 0x00;
		cmd[1] = (uint8_t)(0xB0 | page);
		cmd[2] = 0x00;
		cmd[3] = 0x10;
		if (xfer(ctx, cmd, 4))
			return -1;
		data[0] = 0x40;
		memcpy(data + 1, next->page[page], OLED_W);
		if (xfer(ctx, data, 1 + OLED_W))
			return -1;
	}
	return 0;
}

int ssd1306_enable(int (*xfer)(void *ctx, const uint8_t *bytes, int n), void *ctx)
{
	static const uint8_t on[] = {0x00, 0xAF};
	return xfer(ctx, on, sizeof(on));
}
