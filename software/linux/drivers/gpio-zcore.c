// SPDX-License-Identifier: GPL-2.0-only
/* Map the GPIO page at 0x04001000. Userspace bit-bangs I2C on it. */
#include <linux/fs.h>
#include <linux/miscdevice.h>
#include <linux/mm.h>
#include <linux/module.h>
#include <linux/platform_device.h>
#include <linux/of.h>

#define GPIO_PHYS 0x04001000UL

static int gpio_mmap(struct file *filp, struct vm_area_struct *vma)
{
	(void)filp;
	(void)vma;
	return 0;
}

#ifndef CONFIG_MMU
static unsigned gpio_caps(struct file *filp)
{
	(void)filp;
	return NOMMU_MAP_DIRECT | NOMMU_MAP_READ | NOMMU_MAP_WRITE;
}

static unsigned long gpio_area(struct file *filp, unsigned long addr,
			       unsigned long len, unsigned long pgoff,
			       unsigned long flags)
{
	(void)filp;
	(void)addr;
	(void)flags;
	if (pgoff != 0 || len != PAGE_SIZE)
		return (unsigned long)-EINVAL;
	return GPIO_PHYS;
}
#endif

static const struct file_operations gpio_fops = {
	.owner = THIS_MODULE,
	.mmap = gpio_mmap,
#ifndef CONFIG_MMU
	.get_unmapped_area = gpio_area,
	.mmap_capabilities = gpio_caps,
#endif
};

static struct miscdevice gpio_dev = {
	.minor = MISC_DYNAMIC_MINOR,
	.name = "zcore-gpio",
	.fops = &gpio_fops,
	.mode = 0600,
};

static int gpio_probe(struct platform_device *pdev)
{
	struct resource *res = platform_get_resource(pdev, IORESOURCE_MEM, 0);
	if (!res || res->start != GPIO_PHYS)
		return -ENODEV;
	return misc_register(&gpio_dev);
}

static const struct of_device_id gpio_ids[] = {
	{ .compatible = "zcore,gpio" },
	{}
};

static struct platform_driver gpio_driver = {
	.probe = gpio_probe,
	.driver = {
		.name = "zcore-gpio",
		.of_match_table = gpio_ids,
	},
};
builtin_platform_driver(gpio_driver);
