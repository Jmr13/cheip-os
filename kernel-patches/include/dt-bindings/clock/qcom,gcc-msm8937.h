/* SPDX-License-Identifier: GPL-2.0-only */
/*
 * Copyright 2026 Cheip OS
 */

#ifndef _DT_BINDINGS_CLK_QCOM_GCC_8937_H
#define _DT_BINDINGS_CLK_QCOM_GCC_8937_H

#define XO_BOARD_CLK				0
#define XO_CLK					1
#define SLEEP_CLK				2

#define GPLL0					3
#define GPLL0_VOTE				4
#define GPLL1					5
#define GPLL1_VOTE				6
#define GPLL2					7
#define GPLL2_VOTE				8

#define BIMC_DDR_CLK_SRC			9
#define AHB_CLK					10
#define AXI_CLK					11

#define SDCC1_APPS_CLK				12
#define SDCC2_APPS_CLK				13

#define BLSP1_UART1_APPS_CLK			14
#define BLSP1_UART2_APPS_CLK			15
#define BLSP1_UART3_APPS_CLK			16

#define MDSS_AHB_CLK				17
#define MDSS_AXI_CLK				18
#define MDSS_MDP_CLK				19
#define MDSS_BYTE0_CLK				20
#define MDSS_VSYNC_CLK				21
#define MDSS_PCLK0_CLK				22
#define MDSS_ESC0_CLK				23

#define USB_HS_SYSTEM_CLK				24
#define USB_HS_AHB_CLK				25

#define GPU_CLK					26
#define GFX3D_CLK				27

#define CAMSS_CCI_CLK				28
#define CAMSS_CSI0_CLK				29
#define CAMSS_CSI1_CLK				30
#define CAMSS_VFE0_CLK				31
#define CAMSS_MCLK0_CLK				32
#define CAMSS_MCLK1_CLK				33

#define GFX_TCU_CLK				34

#define APSS_TCU_CLK				35

#endif
