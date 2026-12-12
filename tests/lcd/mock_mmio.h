// SPDX-License-Identifier: MIT
#include <stdint.h>
uint32_t mock_read(unsigned offset);
void mock_write(unsigned offset, uint32_t value);
void mock_pause(void);
uint32_t mock_cycles(void);
#define LCD_MMIO_READ(off) mock_read(off)
#define LCD_MMIO_WRITE(off, value) mock_write(off, value)
#define LCD_BUS_PAUSE() mock_pause()
#define LCD_CYCLES() mock_cycles()
