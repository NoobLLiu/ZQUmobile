package com.nooblliu.zhangshang_yanyuan.ui.pages

import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import com.nooblliu.zhangshang_yanyuan.data.todayAttachments
import com.nooblliu.zhangshang_yanyuan.ui.Routes
import com.nooblliu.zhangshang_yanyuan.ui.components.DetailScaffold
import ui.feice.mochi.basic.MochiSwitch
import ui.feice.mochi.icons.MochiLucideIcon
import ui.feice.mochi.list.MochiListRow
import ui.feice.mochi.list.MochiListSection

/**
 * 附属日程页：管理晚自习与阳光体育，并合并到看板。
 * 视觉重心是今日日程与开关；不放完整月历。
 */
@Composable
fun AttachmentScreen(onBack: () -> Unit, onOpen: (String) -> Unit) {
    var showOnDashboard by rememberSaveable { mutableStateOf(true) }
    var eveningReminder by rememberSaveable { mutableStateOf(true) }

    DetailScaffold(title = "附属日程", onBack = onBack) {
        item {
            MochiListSection(header = "今日安排") {
                todayAttachments.forEach { item ->
                    MochiListRow(
                        title = item.label,
                        subtitle = item.detail,
                        value = item.time,
                        leading = { MochiLucideIcon("clock") },
                    )
                }
            }
        }
        item {
            MochiListSection(header = "显示与提醒") {
                MochiListRow(
                    title = "在看板显示",
                    trailing = {
                        MochiSwitch(
                            checked = showOnDashboard,
                            onCheckedChange = { showOnDashboard = it },
                        )
                    },
                )
                MochiListRow(
                    title = "晚自习开始前提醒",
                    trailing = {
                        MochiSwitch(
                            checked = eveningReminder,
                            onCheckedChange = { eveningReminder = it },
                        )
                    },
                )
                MochiListRow(
                    title = "后台运行引导",
                    chevron = true,
                    onClick = { onOpen(Routes.Autostart) },
                )
            }
        }
    }
}
