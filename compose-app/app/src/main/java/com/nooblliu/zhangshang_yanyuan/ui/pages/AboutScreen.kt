package com.nooblliu.zhangshang_yanyuan.ui.pages

import androidx.compose.runtime.Composable
import com.nooblliu.zhangshang_yanyuan.ui.Routes
import com.nooblliu.zhangshang_yanyuan.ui.components.DetailScaffold
import ui.feice.mochi.icons.MochiLucideIcon
import ui.feice.mochi.list.MochiListRow
import ui.feice.mochi.list.MochiListSection

/**
 * 关于页：版本信息与相关设置入口。
 * 视觉重心是版本信息；不放完整更新日志。
 */
@Composable
fun AboutScreen(onBack: () -> Unit, onOpen: (String) -> Unit) {
    DetailScaffold(title = "关于", onBack = onBack) {
        item {
            MochiListSection(header = "应用信息") {
                MochiListRow(title = "掌上砚园", value = "1.15.23-mochi")
                MochiListRow(title = "适用学校", value = "肇庆学院")
                MochiListRow(title = "界面组件", value = "Mochi Compose 0.7.0")
            }
        }
        item {
            MochiListSection(header = "更多设置") {
                MochiListRow(
                    title = "AI 来源",
                    leading = { MochiLucideIcon("bot") },
                    chevron = true,
                    onClick = { onOpen(Routes.AiSource) },
                )
                MochiListRow(
                    title = "当前学期",
                    leading = { MochiLucideIcon("calendar-days") },
                    chevron = true,
                    onClick = { onOpen(Routes.Term) },
                )
                MochiListRow(
                    title = "后台运行引导",
                    leading = { MochiLucideIcon("bell") },
                    chevron = true,
                    onClick = { onOpen(Routes.Autostart) },
                )
            }
        }
    }
}
