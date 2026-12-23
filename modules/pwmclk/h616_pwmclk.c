// SPDX-License-Identifier: GPL-2.0
/*
 * Minimal setup shim that routes the H616 PWM5 bypass output (PA12, 24 MHz
 * from OSC24M) to the co-packaged AC300 Ethernet PHY on T95 Max boards.
 */
#include <linux/bits.h>
#include <linux/clk.h>
#include <linux/io.h>
#include <linux/module.h>
#include <linux/of.h>
#include <linux/platform_device.h>
#include <linux/reset.h>
#include <linux/delay.h>

#define H616_PWM_PCCR(pair)	(0x20 + (pair) * 0x4)
#define H616_PWM_PER		0x40

#define H616_PWM_PCCR_SRC_MASK	GENMASK(8, 7)
#define H616_PWM_PCCR_DIV_M_MASK GENMASK(3, 0)
#define H616_PWM_PCCR_GATE	BIT(4)
#define H616_PWM_PCCR_BYPASS(ch) BIT((ch) % 2 + 5)
#define H616_PWM_ENABLE(ch)	BIT(ch)

static int h616_pwmclk_probe(struct platform_device *pdev)
{
	struct device *dev = &pdev->dev;
	struct reset_control *rst;
	struct clk *bus;
	void __iomem *base;
	u32 pccr, per;

	base = devm_platform_ioremap_resource(pdev, 0);
	if (IS_ERR(base))
		return dev_err_probe(dev, PTR_ERR(base), "failed to map PWM\n");

	bus = devm_clk_get_enabled(dev, "bus");
	if (IS_ERR(bus))
		return dev_err_probe(dev, PTR_ERR(bus),
				     "failed to enable PWM bus clock\n");

	rst = devm_reset_control_get_shared_deasserted(dev, NULL);
	if (IS_ERR(rst))
		return dev_err_probe(dev, PTR_ERR(rst),
				     "failed to deassert PWM reset\n");

	/* Pair 2 (channels 4/5): source OSC24M, /div_m = 1, bypass ch5 on. */
	pccr = readl(base + H616_PWM_PCCR(2));
	pccr &= ~(H616_PWM_PCCR_SRC_MASK | H616_PWM_PCCR_DIV_M_MASK);
	pccr |= H616_PWM_PCCR_GATE | H616_PWM_PCCR_BYPASS(5);
	writel(pccr, base + H616_PWM_PCCR(2));

	per = readl(base + H616_PWM_PER);
	per |= H616_PWM_ENABLE(5);
	writel(per, base + H616_PWM_PER);

	msleep(1);
	dev_info(dev, "PWM5 bypass 24MHz clock enabled for AC300 PHY\n");
	return 0;
}

static const struct of_device_id h616_pwmclk_of_match[] = {
	{ .compatible = "allwinner,h616-ac300-ephy-clk" },
	{ }
};
MODULE_DEVICE_TABLE(of, h616_pwmclk_of_match);

static struct platform_driver h616_pwmclk_driver = {
	.driver = {
		.name = "h616-ac300-ephy-clk",
		.of_match_table = h616_pwmclk_of_match,
	},
	.probe = h616_pwmclk_probe,
};
module_platform_driver(h616_pwmclk_driver);

MODULE_DESCRIPTION("H616 PWM5 bypass clock setup for AC300 EPHY");
MODULE_LICENSE("GPL");
