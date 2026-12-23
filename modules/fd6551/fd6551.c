// SPDX-License-Identifier: GPL-2.0-only
/*
 * FD6551 front-panel LED display controller driver
 *
 * The FD6551 is a 5-grid x 7-segment LED controller using a 2-wire
 * I2C-like interface (CLK/DAT, open-drain with idle-high lines).
 * On the T95 Max (AXP313) the panel is wired to PI11 (CLK) and PI12 (DAT)
 * and the 4 digit grids are at command bytes 0x68..0x6e (7-bit I2C
 * addresses 0x34..0x37), the icon grid at 0x66 (7-bit 0x33) and the
 * status/brightness register at 0x48 (7-bit 0x24).
 *
 * The panel on this board is mounted rotated 180 degrees, so the segment
 * bits are rotated in software.
 */

#include <linux/module.h>
#include <linux/kernel.h>
#include <linux/platform_device.h>
#include <linux/of.h>
#include <linux/gpio/consumer.h>
#include <linux/delay.h>
#include <linux/mutex.h>
#include <linux/slab.h>
#include <linux/ctype.h>
#include <linux/leds.h>

#define FD6551_NUM_DIGITS	4
#define FD6551_MAX_BRIGHTNESS	8

#define FD6551_CMD_STATUS	0x48
#define FD6551_CMD_ICONS	0x66
#define FD6551_CMD_DIGIT0	0x68

struct fd6551_priv;

/* Icon grid (command 0x66) bit assignment measured on this board */
static const struct {
	const char *name;
	unsigned int bit;
} fd6551_icon_map[] = {
	{ "alarm",    0 }, /* bit0 */
	{ "usb",      1 }, /* bit1 */
	{ "play",     2 }, /* bit2 */
	{ "pause",    3 }, /* bit3 */
	{ "colon",    4 }, /* bit4 */
	{ "ethernet", 5 }, /* bit5 */
	{ "wifi",     6 }, /* bit6; bit7 unused */
};

struct fd6551_led {
	struct led_classdev cdev;
	struct fd6551_priv *priv;
	unsigned int bit;
};

struct fd6551_priv {
	struct device *dev;
	struct mutex lock;
	struct gpio_desc *clk_gpio;
	struct gpio_desc *dat_gpio;
	int brightness;
	int icons;
	char text[FD6551_NUM_DIGITS + 1];
	struct fd6551_led leds[ARRAY_SIZE(fd6551_icon_map)];
};

/* 7-segment ASCII table, bit0=A .. bit5=F, bit6=G, bit7=DP */
static const u8 ascii_to_seven[96] = {
	0x00, /* (space) */
	0x86, /* ! */
	0x22, /* " */
	0x7e, /* # */
	0x6d, /* $ */
	0xd2, /* % */
	0x46, /* & */
	0x20, /* ' */
	0x29, /* ( */
	0x0b, /* ) */
	0x21, /* * */
	0x70, /* + */
	0x10, /* , */
	0x40, /* - */
	0x80, /* . */
	0x52, /* / */
	0x3f, /* 0 */
	0x06, /* 1 */
	0x5b, /* 2 */
	0x4f, /* 3 */
	0x66, /* 4 */
	0x6d, /* 5 */
	0x7d, /* 6 */
	0x07, /* 7 */
	0x7f, /* 8 */
	0x6f, /* 9 */
	0x09, /* : */
	0x0d, /* ; */
	0x61, /* < */
	0x48, /* = */
	0x43, /* > */
	0xd3, /* ? */
	0x5f, /* @ */
	0x77, /* A */
	0x7c, /* B */
	0x39, /* C */
	0x5e, /* D */
	0x79, /* E */
	0x71, /* F */
	0x3d, /* G */
	0x76, /* H */
	0x30, /* I */
	0x1e, /* J */
	0x75, /* K */
	0x38, /* L */
	0x15, /* M */
	0x37, /* N */
	0x3f, /* O */
	0x73, /* P */
	0x6b, /* Q */
	0x33, /* R */
	0x6d, /* S */
	0x78, /* T */
	0x3e, /* U */
	0x3e, /* V */
	0x2a, /* W */
	0x76, /* X */
	0x6e, /* Y */
	0x5b, /* Z */
	0x39, /* [ */
	0x64, /* \ */
	0x0f, /* ] */
	0x23, /* ^ */
	0x08, /* _ */
	0x02, /* ` */
	0x5f, /* a */
	0x7c, /* b */
	0x58, /* c */
	0x5e, /* d */
	0x7b, /* e */
	0x71, /* f */
	0x6f, /* g */
	0x74, /* h */
	0x10, /* i */
	0x0c, /* j */
	0x75, /* k */
	0x30, /* l */
	0x14, /* m */
	0x54, /* n */
	0x5c, /* o */
	0x73, /* p */
	0x67, /* q */
	0x50, /* r */
	0x6d, /* s */
	0x78, /* t */
	0x1c, /* u */
	0x1c, /* v */
	0x14, /* w */
	0x76, /* x */
	0x6e, /* y */
	0x5b, /* z */
	0x46, /* { */
	0x30, /* | */
	0x70, /* } */
	0x01, /* ~ */
	0x00, /* (del) */
};

/* Rotate 7-segment pattern 180 degrees: A<->D, B<->E, C<->F */
static u8 rot180(u8 s)
{
	u8 r = 0;

	if (s & BIT(0)) r |= BIT(3);
	if (s & BIT(1)) r |= BIT(4);
	if (s & BIT(2)) r |= BIT(5);
	if (s & BIT(3)) r |= BIT(0);
	if (s & BIT(4)) r |= BIT(1);
	if (s & BIT(5)) r |= BIT(2);
	if (s & BIT(6)) r |= BIT(6);
	if (s & BIT(7)) r |= BIT(7);
	return r;
}

static u8 char_to_segments(char c)
{
	unsigned char u = (unsigned char)c;

	if (u < 0x20 || u > 0x7f)
		u = ' ';
	return rot180(ascii_to_seven[u - 0x20]);
}

static inline void fd_clk_low(struct fd6551_priv *priv)
{
	gpiod_set_value(priv->clk_gpio, 0);
}

static inline void fd_clk_high(struct fd6551_priv *priv)
{
	gpiod_set_value(priv->clk_gpio, 1);
}

static inline void fd_dat_low(struct fd6551_priv *priv)
{
	gpiod_direction_output(priv->dat_gpio, 0);
}

/* Release DAT so the chip/board pull-up brings it high (open-drain style) */
static inline void fd_dat_high(struct fd6551_priv *priv)
{
	gpiod_direction_input(priv->dat_gpio);
}

static inline void fd_delay(void)
{
	udelay(4);
}

static void fd_start(struct fd6551_priv *priv)
{
	fd_dat_high(priv);
	fd_delay();
	fd_clk_high(priv);
	fd_delay();
	fd_dat_low(priv);
	fd_delay();
	fd_clk_low(priv);
	fd_delay();
}

static void fd_stop(struct fd6551_priv *priv)
{
	fd_dat_low(priv);
	fd_delay();
	fd_clk_high(priv);
	fd_delay();
	fd_dat_high(priv);
	fd_delay();
}

static void fd_write_byte(struct fd6551_priv *priv, u8 b)
{
	int i;

	for (i = 7; i >= 0; i--) {
		fd_clk_low(priv);
		fd_delay();
		if (b & BIT(i))
			fd_dat_high(priv);
		else
			fd_dat_low(priv);
		fd_delay();
		fd_clk_high(priv);
		fd_delay();
	}
	/* ACK clock: release DAT and clock it */
	fd_clk_low(priv);
	fd_delay();
	fd_dat_high(priv);
	fd_delay();
	fd_clk_high(priv);
	fd_delay();
	fd_clk_low(priv);
	fd_delay();
}

/* Caller holds priv->lock */
static void fd_cmd_locked(struct fd6551_priv *priv, u8 cmd, u8 val)
{
	fd_start(priv);
	fd_write_byte(priv, cmd);
	fd_write_byte(priv, val);
	fd_stop(priv);
	fd_delay();
}

static void fd_update_status_locked(struct fd6551_priv *priv)
{
	u8 st;

	if (priv->brightness <= 0)
		st = 0x00;
	else
		st = 0x01 | ((FD6551_MAX_BRIGHTNESS - priv->brightness) << 1);

	fd_cmd_locked(priv, FD6551_CMD_STATUS, st);
}

static void fd_write_digit_locked(struct fd6551_priv *priv, int idx, char c)
{
	fd_cmd_locked(priv, FD6551_CMD_DIGIT0 + 2 * idx,
		      char_to_segments(c));
}

static void fd_write_all_locked(struct fd6551_priv *priv)
{
	int i;

	for (i = 0; i < FD6551_NUM_DIGITS; i++)
		fd_write_digit_locked(priv, i, priv->text[i]);
	fd_cmd_locked(priv, FD6551_CMD_ICONS, (u8)priv->icons);
	fd_update_status_locked(priv);
}

static ssize_t chars_show(struct device *dev, struct device_attribute *attr,
			  char *buf)
{
	struct fd6551_priv *priv = dev_get_drvdata(dev);

	return sysfs_emit(buf, "%s\n", priv->text);
}

static ssize_t chars_store(struct device *dev, struct device_attribute *attr,
			   const char *buf, size_t count)
{
	struct fd6551_priv *priv = dev_get_drvdata(dev);
	size_t i, len = count;

	while (len > 0 && (buf[len - 1] == '\n' || buf[len - 1] == '\r'))
		len--;

	mutex_lock(&priv->lock);
	for (i = 0; i < FD6551_NUM_DIGITS; i++) {
		char c = (i < len) ? buf[i] : ' ';
		priv->text[i] = c;
		fd_write_digit_locked(priv, i, c);
	}
	priv->text[FD6551_NUM_DIGITS] = '\0';
	mutex_unlock(&priv->lock);

	return count;
}
static DEVICE_ATTR_RW(chars);

static ssize_t brightness_show(struct device *dev,
			       struct device_attribute *attr, char *buf)
{
	struct fd6551_priv *priv = dev_get_drvdata(dev);

	return sysfs_emit(buf, "%d\n", priv->brightness);
}

static ssize_t brightness_store(struct device *dev,
				struct device_attribute *attr,
				const char *buf, size_t count)
{
	struct fd6551_priv *priv = dev_get_drvdata(dev);
	unsigned int val;
	int ret;

	ret = kstrtouint(buf, 0, &val);
	if (ret)
		return ret;
	if (val > FD6551_MAX_BRIGHTNESS)
		val = FD6551_MAX_BRIGHTNESS;

	mutex_lock(&priv->lock);
	priv->brightness = val;
	fd_update_status_locked(priv);
	mutex_unlock(&priv->lock);

	return count;
}
static DEVICE_ATTR_RW(brightness);

static int fd6551_icon_brightness_set(struct led_classdev *cdev,
				      enum led_brightness brightness)
{
	struct fd6551_led *led = container_of(cdev, struct fd6551_led, cdev);
	struct fd6551_priv *priv = led->priv;

	mutex_lock(&priv->lock);
	if (brightness)
		priv->icons |= BIT(led->bit);
	else
		priv->icons &= ~BIT(led->bit);
	fd_cmd_locked(priv, FD6551_CMD_ICONS, (u8)priv->icons);
	mutex_unlock(&priv->lock);

	return 0;
}

static ssize_t icons_show(struct device *dev, struct device_attribute *attr,
			  char *buf)
{
	struct fd6551_priv *priv = dev_get_drvdata(dev);

	return sysfs_emit(buf, "%02x\n", priv->icons & 0xff);
}

static ssize_t icons_store(struct device *dev, struct device_attribute *attr,
			   const char *buf, size_t count)
{
	struct fd6551_priv *priv = dev_get_drvdata(dev);
	unsigned int val;
	int ret;

	ret = kstrtouint(buf, 0, &val);
	if (ret)
		return ret;

	mutex_lock(&priv->lock);
	priv->icons = val & 0xff;
	fd_cmd_locked(priv, FD6551_CMD_ICONS, (u8)priv->icons);
	mutex_unlock(&priv->lock);

	return count;
}
static DEVICE_ATTR_RW(icons);

static int fd6551_probe(struct platform_device *pdev)
{
	struct device *dev = &pdev->dev;
	struct fd6551_priv *priv;
	int ret;

	priv = devm_kzalloc(dev, sizeof(*priv), GFP_KERNEL);
	if (!priv)
		return -ENOMEM;

	priv->dev = dev;
	mutex_init(&priv->lock);

	priv->clk_gpio = devm_gpiod_get(dev, "clk", GPIOD_OUT_HIGH);
	if (IS_ERR(priv->clk_gpio)) {
		dev_err(dev, "failed to get clk gpio: %ld\n",
			PTR_ERR(priv->clk_gpio));
		return PTR_ERR(priv->clk_gpio);
	}
	priv->dat_gpio = devm_gpiod_get(dev, "dat", GPIOD_IN);
	if (IS_ERR(priv->dat_gpio)) {
		dev_err(dev, "failed to get dat gpio: %ld\n",
			PTR_ERR(priv->dat_gpio));
		return PTR_ERR(priv->dat_gpio);
	}
	msleep(10);

	platform_set_drvdata(pdev, priv);

	priv->brightness = FD6551_MAX_BRIGHTNESS;
	priv->icons = 0;
	strscpy(priv->text, "----", sizeof(priv->text));
	fd_write_all_locked(priv);

	for (int i = 0; i < ARRAY_SIZE(fd6551_icon_map); i++) {
		struct fd6551_led *led = &priv->leds[i];

		led->priv = priv;
		led->bit = fd6551_icon_map[i].bit;
		led->cdev.name = devm_kasprintf(dev, GFP_KERNEL,
						"fd6551::%s",
						fd6551_icon_map[i].name);
		if (!led->cdev.name) {
			ret = -ENOMEM;
			goto err_attrs;
		}
		led->cdev.max_brightness = 1;
		led->cdev.brightness_set_blocking =
			fd6551_icon_brightness_set;
		ret = devm_led_classdev_register(dev, &led->cdev);
		if (ret)
			dev_warn(dev, "failed to register icon LED %s: %d\n",
				 fd6551_icon_map[i].name, ret);
	}

	ret = device_create_file(dev, &dev_attr_chars);
	if (ret)
		return ret;
	ret = device_create_file(dev, &dev_attr_brightness);
	if (ret)
		return ret;
	ret = device_create_file(dev, &dev_attr_icons);
	if (ret)
		return ret;

	dev_info(dev, "FD6551 display initialized\n");
	return 0;

err_attrs:
	device_remove_file(dev, &dev_attr_brightness);
	device_remove_file(dev, &dev_attr_chars);
	return ret;
}

static void fd6551_remove(struct platform_device *pdev)
{
	struct fd6551_priv *priv = platform_get_drvdata(pdev);
	struct device *dev = &pdev->dev;

	device_remove_file(dev, &dev_attr_icons);
	device_remove_file(dev, &dev_attr_brightness);
	device_remove_file(dev, &dev_attr_chars);

	mutex_lock(&priv->lock);
	fd_cmd_locked(priv, FD6551_CMD_STATUS, 0x00);
	mutex_unlock(&priv->lock);
}

static const struct of_device_id fd6551_of_match[] = {
	{ .compatible = "allwinner,fd655_dev" },
	{ }
};
MODULE_DEVICE_TABLE(of, fd6551_of_match);

static struct platform_driver fd6551_driver = {
	.driver = {
		.name = "fd6551",
		.of_match_table = fd6551_of_match,
	},
	.probe = fd6551_probe,
	.remove = fd6551_remove,
};

module_platform_driver(fd6551_driver);

MODULE_AUTHOR("OpenCode");
MODULE_DESCRIPTION("FD6551 front-panel LED display driver (Allwinner T95 Max)");
MODULE_LICENSE("GPL");
