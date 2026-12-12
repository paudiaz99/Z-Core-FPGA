// SPDX-License-Identifier: GPL-2.0-only
/* One-shot FPGA four-wire sampling using the DE10-Lite onboard ADC.
 * The FPGA owns LCD arbitration; Linux never changes electrode directions.
 */
#include <linux/input.h>
#include <linux/input/touchscreen.h>
#include <linux/io.h>
#include <linux/jiffies.h>
#include <linux/module.h>
#include <linux/of.h>
#include <linux/platform_device.h>

#define TOUCH_ID 0x54534331
#define START 4
#define STATUS 8
#define XY 12
#define Z 16

struct zcore_touch {
	void __iomem *base;
	void __iomem *lcd_control;
	struct touchscreen_properties props;
	u32 rail, threshold;
	bool failed;
	bool pending;
	unsigned long deadline;
};

static ssize_t raw_sample_show(struct device *dev,
			      struct device_attribute *attr, char *buf)
{
	struct zcore_touch *ts = dev_get_drvdata(dev);
	u32 before, after, xy, z;
	int attempt;
	/* Observation only: reading sysfs never starts sampling. */
	for (attempt = 0; attempt < 3; attempt++) {
		before = readl(ts->base + 20);
		xy = readl(ts->base + XY);
		z = readl(ts->base + Z);
		after = readl(ts->base + 20);
		if (before == after)
			return sysfs_emit(buf, "sequence=%u x=%u y=%u z1=%u z2=%u status=%u\n",
				after, xy & 0xfff, (xy >> 16) & 0xfff,
				z & 0xfff, (z >> 16) & 0xfff, readl(ts->base + STATUS));
	}
	return -EAGAIN;
}
static DEVICE_ATTR_RO(raw_sample);
static struct attribute *touch_attrs[] = { &dev_attr_raw_sample.attr, NULL };
ATTRIBUTE_GROUPS(touch);

static void touch_up(struct input_dev *input)
{
	input_report_key(input, BTN_TOUCH, 0);
	input_report_abs(input, ABS_PRESSURE, 0);
	input_sync(input);
}

static void touch_poll(struct input_dev *input)
{
	struct zcore_touch *ts = input_get_drvdata(input);
	u32 status, xy, z, z1, z2;

	if (ts->failed || readl(ts->lcd_control) != 3) {
		ts->pending = false;
		touch_up(input);
		return;
	}
	status = readl(ts->base + STATUS);
	if (status & 2)
		goto failed;
	/* Check once per poll: never wake repeatedly waiting for DMA/ADC.
	 * The FPGA owns a scan between polls and restores pins independently.
	 */
	if (status & 1) {
		if (ts->pending && time_after_eq(jiffies, ts->deadline))
			goto failed;
		return;
	}
	if (!ts->pending)
		goto start;
	xy = readl(ts->base + XY);
	z = readl(ts->base + Z);
	z1 = z & 0xfff;
	z2 = (z >> 16) & 0xfff;
	/* Untouched: XM is near ground, YP near the driven 3.3 V rail.
	 * Use the header's measured full-scale code, not the ADC's 4095.
	 */
	if (z1 < ts->threshold || z2 > ts->rail - ts->threshold || z2 < z1) {
		touch_up(input);
		goto start;
	}
	input_report_key(input, BTN_TOUCH, 1);
	touchscreen_report_pos(input, &ts->props, xy & 0xfff,
			       (xy >> 16) & 0xfff, false);
	input_report_abs(input, ABS_PRESSURE, ts->rail - (z2 - z1));
	input_sync(input);
start:
	/* No other owner may start a scan through this device's registers. */
	writel(1, ts->base + START);
	ts->pending = true;
	ts->deadline = jiffies + msecs_to_jiffies(100);
	return;
failed:
	/* A late ADC reply must never be mistaken for a later scan. FPGA faults
	 * are sticky until reset. Stop this consumer and always release contact.
	 */
	ts->failed = true;
	touch_up(input);
	dev_err(input->dev.parent, "touch acquisition stopped; inspect ADC/LCD status before reset\n");
}

static int touch_open(struct input_dev *input)
{
	struct zcore_touch *ts = input_get_drvdata(input);
	/* Discard any result from the previous consumer, including held contact. */
	ts->pending = false;
	return 0;
}

static void touch_close(struct input_dev *input)
{
	struct zcore_touch *ts = input_get_drvdata(input);
	ts->pending = false;
	touch_up(input);
}

static int touch_probe(struct platform_device *pdev)
{
	struct device *dev = &pdev->dev;
	struct zcore_touch *ts;
	struct input_dev *input;
	int err;

	ts = devm_kzalloc(dev, sizeof(*ts), GFP_KERNEL);
	if (!ts)
		return -ENOMEM;
	ts->base = devm_platform_ioremap_resource(pdev, 0);
	if (IS_ERR(ts->base))
		return PTR_ERR(ts->base);
	if (readl(ts->base) != TOUCH_ID)
		return -ENODEV;
	ts->lcd_control = devm_ioremap(dev, 0x04001010, 4);
	if (!ts->lcd_control)
		return -ENOMEM;
	ts->rail = 2703; /* 3.3/5 * 4095; measure actual supply/ADC calibration */
	ts->threshold = 32;
	device_property_read_u32(dev, "zcore,rail-code", &ts->rail);
	device_property_read_u32(dev, "zcore,contact-threshold", &ts->threshold);
	if (ts->rail < 2 || ts->rail > 4095 || !ts->threshold ||
	    ts->threshold >= DIV_ROUND_UP(ts->rail, 2))
		return -EINVAL;
	input = devm_input_allocate_device(dev);
	if (!input)
		return -ENOMEM;
	input->name = "Z-Core resistive touchscreen";
	input->id.bustype = BUS_HOST;
	input_set_drvdata(input, ts);
	input->open = touch_open;
	input->close = touch_close;
	input_set_capability(input, EV_KEY, BTN_TOUCH);
	__set_bit(INPUT_PROP_DIRECT, input->propbit);
	input_set_abs_params(input, ABS_X, 0, ts->rail, 4, 0);
	input_set_abs_params(input, ABS_Y, 0, ts->rail, 4, 0);
	input_set_abs_params(input, ABS_PRESSURE, 0, ts->rail, 0, 0);
	touchscreen_parse_properties(input, false, &ts->props);
	err = input_setup_polling(input, touch_poll);
	if (err)
		return err;
	/* Polling exists only while an evdev consumer has this input open. */
	input_set_poll_interval(input, 20);
	input_set_min_poll_interval(input, 20);
	input_set_max_poll_interval(input, 100);
	platform_set_drvdata(pdev, ts);
	return input_register_device(input);
}

static const struct of_device_id touch_ids[] = {
	{ .compatible = "zcore,touch-adc" }, {}
};
MODULE_DEVICE_TABLE(of, touch_ids);
static struct platform_driver touch_driver = {
	.probe = touch_probe,
	.driver = { .name = "zcore-touch", .of_match_table = touch_ids,
		    .dev_groups = touch_groups },
};
builtin_platform_driver(touch_driver);
