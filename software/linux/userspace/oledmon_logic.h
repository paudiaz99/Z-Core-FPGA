/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef OLEDMON_LOGIC_H
#define OLEDMON_LOGIC_H

#include <stdint.h>

#define OLED_W 128
#define OLED_H 64
#define OLED_PAGES 8
#define OLED_SDA_BIT 10
#define OLED_SCL_BIT 9
#define OLED_ADDR_WR 0x78

/* 1602A LCD parameters */
#define LCD_COLS 16
#define LCD_ROWS 2
#define LCD_BAR_CELLS 5
#define LCD_SDA_BIT 10
#define LCD_SCL_BIT 9

#define LCD_ADDR_DEFAULT 0x27
#define LCD_ADDR_ALT     0x3F

/* PCF8574 backpack pin mapping */
#define PCF_RS (1u << 0)
#define PCF_RW (1u << 1)
#define PCF_EN (1u << 2)
#define PCF_BL (1u << 3)
#define PCF_D4 (1u << 4)
#define PCF_D5 (1u << 5)
#define PCF_D6 (1u << 6)
#define PCF_D7 (1u << 7)

/* Custom character indices (1 to 7) */
#define LCD_CHAR_BAR1 1
#define LCD_CHAR_BAR2 2
#define LCD_CHAR_BAR3 3
#define LCD_CHAR_BAR4 4
#define LCD_CHAR_BAR5 5
#define LCD_CHAR_CPU  6
#define LCD_CHAR_POKE 7

struct lcd_frame {
	char text[LCD_ROWS][LCD_COLS + 1];
};

struct oled_frame {
	uint8_t page[OLED_PAGES][OLED_W];
};

struct oled_proc {
	int pid;
	char comm[16];
	unsigned long long ticks;
	int kernel;
};

struct i2c_gpio {
	uint32_t data;
	uint32_t dir;
	void (*commit)(void *ctx, uint32_t data, uint32_t dir);
	uint32_t (*sample)(void *ctx);
	void (*delay)(void *ctx);
	void *ctx;
};

/* LCD functions */
void lcd_format_bar(char *bar, int max_cells, int percent);
void lcd_compose_screen0(struct lcd_frame *frame, int cpu, int mem);
void lcd_compose_screen1(struct lcd_frame *frame, int ipc_thousandths, const char *proc);
void lcd_compose_greeting(struct lcd_frame *frame, const char *line1, const char *line2);

int lcd_write_cmd(struct i2c_gpio *bus, uint8_t addr7, uint8_t cmd);
int lcd_write_data(struct i2c_gpio *bus, uint8_t addr7, uint8_t data);
int lcd_write_line(struct i2c_gpio *bus, uint8_t addr7, int row, const char *text);
int lcd_load_custom_chars(struct i2c_gpio *bus, uint8_t addr7);
int lcd_init(struct i2c_gpio *bus, uint8_t addr7);
int lcd_refresh(struct i2c_gpio *bus, uint8_t addr7, const struct lcd_frame *frame);
int lcd_refresh_delta(struct i2c_gpio *bus, uint8_t addr7,
		      const struct lcd_frame *prev, const struct lcd_frame *next);
int lcd_probe(struct i2c_gpio *bus, uint8_t *found_addr);
int lcd_backlight(struct i2c_gpio *bus, uint8_t addr7, int on);

/* Metrics and parsing */
int cpu_percent(unsigned long long busy0, unsigned long long total0,
		unsigned long long busy1, unsigned long long total1);
int mem_percent(unsigned long long total, unsigned long long available);
int ipc_thousandths(unsigned long long inst, unsigned long long cycles);

void oled_format_cpu(char *out, int percent);
void oled_format_mem(char *out, int percent);
void oled_format_ipc(char *out, int thousandths);

int oled_pick_main(const struct oled_proc *prev, int nprev,
		   const struct oled_proc *now, int nnow,
		   char *name, int name_len);
int oled_perf_running(const struct oled_proc *now, int n);

int oled_parse_cpu(const char *text, unsigned long long *busy,
		   unsigned long long *total);
int oled_parse_mem(const char *text, unsigned long long *total,
		   unsigned long long *available);
int oled_parse_stat(const char *text, int *pid, char *comm, int comm_len,
		    unsigned long long *ticks);

/* I2C transport */
void i2c_release_bus(struct i2c_gpio *bus);
int i2c_recover_bus(struct i2c_gpio *bus);
int i2c_write(struct i2c_gpio *bus, const uint8_t *bytes, int n);

/* Legacy OLED functions preserved */
void oled_clear(struct oled_frame *frame);
void oled_compose(struct oled_frame *frame, int cpu, int mem,
		  int ipc_thousandths, const char *proc);
int oled_dirty(const struct oled_frame *prev, const struct oled_frame *next,
	       uint8_t dirty[OLED_PAGES]);
int ssd1306_init_payload(uint8_t *dst, int cap);
int ssd1306_enable(int (*xfer)(void *ctx, const uint8_t *bytes, int n), void *ctx);
int ssd1306_refresh(const struct oled_frame *prev, const struct oled_frame *next,
		    int (*xfer)(void *ctx, const uint8_t *bytes, int n), void *ctx);

#endif
