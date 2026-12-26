package com.nooblliu.zhangshang_yanyuan.ui.theme

import androidx.compose.ui.graphics.Color
import ui.feice.mochi.theme.ColorSchemeMode
import ui.feice.mochi.theme.ThemeController

/** 品牌主色固定为蓝，与 Flutter 版一致；明暗跟随系统。 */
val BrandBlue = Color(0xFF0F5EAC)

fun newThemeController(): ThemeController = ThemeController(
    colorSchemeMode = ColorSchemeMode.System,
    keyColor = BrandBlue,
)
