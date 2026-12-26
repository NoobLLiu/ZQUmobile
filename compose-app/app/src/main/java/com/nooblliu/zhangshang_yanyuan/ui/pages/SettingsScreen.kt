package com.nooblliu.zhangshang_yanyuan.ui.pages

import androidx.compose.runtime.Composable
import com.nooblliu.zhangshang_yanyuan.ui.Routes
import ui.feice.mochi.basic.MochiToastState
import ui.feice.mochi.icons.MochiLucideIcon
import ui.feice.mochi.list.MochiListRow
import ui.feice.mochi.list.MochiListSection
import ui.feice.mochi.navigation.MochiLazyLargeTitleScaffold

/**
 * 设置页：个人资料、课表管理、显示与关于。
 * 视觉重心是个人资料入口；不放开发调试开关。
 */
@Composable
fun SettingsScreen(
    onOpen: (String) -> Unit,
    toast: MochiToastState,
) {
    MochiLazyLargeTitleScaffold(title = "设置") {
        item {
            MochiListSection(header = "账号") {
                MochiListRow(
                    title = "个人资料",
                    subtitle = "姓名、学号与班级信息",
                    leading = { MochiLucideIcon("user") },
                    chevron = true,
                    onClick = { onOpen(Routes.Profile) },
                )
                MochiListRow(
                    title = "清空课表",
                    subtitle = "删除本地已导入的课表数据",
                    leading = { MochiLucideIcon("trash") },
                    chevron = true,
                    onClick = { onOpen(Routes.ClearTimetable) },
                )
            }
        }

        item {
            MochiListSection(header = "显示与交互") {
                MochiListRow(
                    title = "主题外观",
                    value = "跟随系统",
                    leading = { MochiLucideIcon("palette") },
                    onClick = { toast.show("当前使用品牌蓝主题，跟随系统明暗") },
                )
                MochiListRow(
                    title = "后台运行引导",
                    subtitle = "允许通知与自启动，保证提醒准时",
                    leading = { MochiLucideIcon("bell") },
                    chevron = true,
                    onClick = { onOpen(Routes.Autostart) },
                )
            }
        }

        item {
            MochiListSection(header = "关于") {
                MochiListRow(
                    title = "关于掌上砚园",
                    subtitle = "肇庆学院校园助手",
                    leading = { MochiLucideIcon("info") },
                    chevron = true,
                    onClick = { onOpen(Routes.About) },
                )
            }
        }
    }
}
