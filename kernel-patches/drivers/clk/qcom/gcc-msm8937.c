// SPDX-License-Identifier: GPL-2.0-only
/*
 * Copyright 2026 Cheip OS
 *
 * Qualcomm MSM8937 Global Clock Controller driver.
 *
 * This driver is based on the MSM8916 GCC driver. MSM8937 shares the
 * same GCC IP block family, so most register offsets are identical.
 * Some offsets may need adjustment once the actual MSM8937 register
 * map is confirmed.
 */

#include <linux/kernel.h>
#include <linux/bitops.h>
#include <linux/err.h>
#include <linux/platform_device.h>
#include <linux/module.h>
#include <linux/of.h>
#include <linux/clk-provider.h>
#include <linux/regmap.h>
#include <linux/reset-controller.h>

#include <dt-bindings/clock/qcom,gcc-msm8937.h>
#include <dt-bindings/reset/qcom,gcc-msm8937.h>

#include "common.h"
#include "clk-regmap.h"
#include "clk-pll.h"
#include "clk-rcg.h"
#include "clk-branch.h"
#include "reset.h"
#include "gdsc.h"

/*
 * PLL instances - struct clk_pll embeds struct clk_regmap clkr as its
 * first member, so &gpll0.clkr is a valid struct clk_regmap *.
 */
static struct clk_pll gpll0 = {
	.l_reg = 0x21004,
	.m_reg = 0x21008,
	.n_reg = 0x2100c,
	.config_reg = 0x21010,
	.mode_reg = 0x21000,
	.status_reg = 0x2101c,
	.status_bit = 17,
	.clkr.hw.init = &(struct clk_init_data){
		.name = "gpll0",
		.parent_data = &(const struct clk_parent_data){
			.fw_name = "xo", .name = "xo_board",
		},
		.num_parents = 1,
		.ops = &clk_pll_ops,
	},
};

static struct clk_regmap gpll0_vote = {
	.enable_reg = 0x45000,
	.enable_mask = BIT(0),
	.hw.init = &(struct clk_init_data){
		.name = "gpll0_vote",
		.parent_hws = (const struct clk_hw *[]){
			&gpll0.clkr.hw,
		},
		.num_parents = 1,
		.ops = &clk_pll_vote_ops,
	},
};

static struct clk_pll gpll1 = {
	.l_reg = 0x20004,
	.m_reg = 0x20008,
	.n_reg = 0x2000c,
	.config_reg = 0x20010,
	.mode_reg = 0x20000,
	.status_reg = 0x2001c,
	.status_bit = 17,
	.clkr.hw.init = &(struct clk_init_data){
		.name = "gpll1",
		.parent_data = &(const struct clk_parent_data){
			.fw_name = "xo", .name = "xo_board",
		},
		.num_parents = 1,
		.ops = &clk_pll_ops,
	},
};

static struct clk_regmap gpll1_vote = {
	.enable_reg = 0x45000,
	.enable_mask = BIT(1),
	.hw.init = &(struct clk_init_data){
		.name = "gpll1_vote",
		.parent_hws = (const struct clk_hw *[]){
			&gpll1.clkr.hw,
		},
		.num_parents = 1,
		.ops = &clk_pll_vote_ops,
	},
};

/* Simple gate clocks using clk_branch_simple_ops */
static struct clk_branch ahb_clk = {
	.clkr = {
		.enable_reg = 0x40000,
		.enable_mask = BIT(0),
		.hw.init = &(struct clk_init_data){
			.name = "ahb_clk",
			.parent_hws = (const struct clk_hw *[]){
				&gpll0_vote.hw,
			},
			.num_parents = 1,
			.ops = &clk_branch_simple_ops,
		},
	},
};

static struct clk_branch sdcc1_apps_clk = {
	.clkr = {
		.enable_reg = 0x42000,
		.enable_mask = BIT(0),
		.hw.init = &(struct clk_init_data){
			.name = "sdcc1_apps_clk",
			.parent_hws = (const struct clk_hw *[]){
				&ahb_clk.clkr.hw,
			},
			.num_parents = 1,
			.ops = &clk_branch_simple_ops,
		},
	},
};

static struct clk_branch blsp1_uart2_apps_clk = {
	.clkr = {
		.enable_reg = 0x41000,
		.enable_mask = BIT(4),
		.hw.init = &(struct clk_init_data){
			.name = "blsp1_uart2_apps_clk",
			.parent_hws = (const struct clk_hw *[]){
				&ahb_clk.clkr.hw,
			},
			.num_parents = 1,
			.ops = &clk_branch_simple_ops,
		},
	},
};

static struct clk_branch mdss_mdp_clk = {
	.clkr = {
		.enable_reg = 0x4d000,
		.enable_mask = BIT(0),
		.hw.init = &(struct clk_init_data){
			.name = "mdss_mdp_clk",
			.parent_hws = (const struct clk_hw *[]){
				&gpll0_vote.hw,
			},
			.num_parents = 1,
			.ops = &clk_branch_simple_ops,
		},
	},
};

static struct clk_branch usb_hs_system_clk = {
	.clkr = {
		.enable_reg = 0x41000,
		.enable_mask = BIT(16),
		.hw.init = &(struct clk_init_data){
			.name = "usb_hs_system_clk",
			.parent_hws = (const struct clk_hw *[]){
				&ahb_clk.clkr.hw,
			},
			.num_parents = 1,
			.ops = &clk_branch_simple_ops,
		},
	},
};

/*
 * Clock array indexed by clock ID from qcom,gcc-msm8937.h.
 * NULL entries are skipped by qcom_cc_probe().
 * xo_board and sleep_clk are registered separately via qcom_cc_register_*.
 */
static struct clk_regmap *gcc_msm8937_clocks[] = {
	[XO_BOARD_CLK] = NULL,
	[XO_CLK] = NULL,
	[SLEEP_CLK] = NULL,
	[GPLL0] = &gpll0.clkr,
	[GPLL0_VOTE] = &gpll0_vote,
	[GPLL1] = &gpll1.clkr,
	[GPLL1_VOTE] = &gpll1_vote,
	[AHB_CLK] = &ahb_clk.clkr,
	[SDCC1_APPS_CLK] = &sdcc1_apps_clk.clkr,
	[BLSP1_UART2_APPS_CLK] = &blsp1_uart2_apps_clk.clkr,
	[MDSS_MDP_CLK] = &mdss_mdp_clk.clkr,
	[USB_HS_SYSTEM_CLK] = &usb_hs_system_clk.clkr,
};

static struct gdsc venus_gdsc = {
	.gdscr = 0x4c000,
	.pd = {
		.name = "venus",
	},
	.pwrsts = PWRSTS_OFF_ON,
};

static struct gdsc mdss_gdsc = {
	.gdscr = 0x4d000,
	.pd = {
		.name = "mdss",
	},
	.pwrsts = PWRSTS_OFF_ON,
};

static struct gdsc *gcc_msm8937_gdscs[] = {
	[0] = &venus_gdsc,
	[1] = &mdss_gdsc,
};

static const struct qcom_reset_map gcc_msm8937_resets[] = {
	[GCC_BLSP1_UART2_BCR] = { 0x03028 },
	[GCC_SDCC1_BCR] = { 0x42000 },
	[GCC_USB_HS_BCR] = { 0x41000 },
	[GCC_MDSS_BCR] = { 0x4d074 },
	[GCC_TLMM_BCR] = { 0x34000 },
	[GCC_SPMI_BCR] = { 0x2e000 },
};

static const struct regmap_config gcc_msm8937_regmap_config = {
	.reg_bits	= 32,
	.reg_stride	= 4,
	.val_bits	= 32,
	.max_register	= 0x80000,
	.fast_io	= true,
};

static const struct qcom_cc_desc gcc_msm8937_desc = {
	.config = &gcc_msm8937_regmap_config,
	.clks = gcc_msm8937_clocks,
	.num_clks = ARRAY_SIZE(gcc_msm8937_clocks),
	.resets = gcc_msm8937_resets,
	.num_resets = ARRAY_SIZE(gcc_msm8937_resets),
	.gdscs = gcc_msm8937_gdscs,
	.num_gdscs = ARRAY_SIZE(gcc_msm8937_gdscs),
};

static const struct of_device_id gcc_msm8937_match_table[] = {
	{ .compatible = "qcom,gcc-msm8937" },
	{ .compatible = "qcom,gcc-8937" },
	{ }
};
MODULE_DEVICE_TABLE(of, gcc_msm8937_match_table);

static int gcc_msm8937_probe(struct platform_device *pdev)
{
	int ret;
	struct device *dev = &pdev->dev;

	ret = qcom_cc_register_board_clk(dev, "xo_board", "xo", 19200000);
	if (ret)
		return ret;

	ret = qcom_cc_register_sleep_clk(dev);
	if (ret)
		return ret;

	return qcom_cc_probe(pdev, &gcc_msm8937_desc);
}

static struct platform_driver gcc_msm8937_driver = {
	.probe		= gcc_msm8937_probe,
	.driver		= {
		.name	= "gcc-msm8937",
		.of_match_table = gcc_msm8937_match_table,
	},
};

static int __init gcc_msm8937_init(void)
{
	return platform_driver_register(&gcc_msm8937_driver);
}
core_initcall(gcc_msm8937_init);

static void __exit gcc_msm8937_exit(void)
{
	platform_driver_unregister(&gcc_msm8937_driver);
}
module_exit(gcc_msm8937_exit);

MODULE_DESCRIPTION("Qualcomm GCC MSM8937 Driver");
MODULE_LICENSE("GPL v2");
MODULE_ALIAS("platform:gcc-msm8937");
