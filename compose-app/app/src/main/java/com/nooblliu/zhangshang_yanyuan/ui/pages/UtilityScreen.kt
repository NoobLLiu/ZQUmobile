package com.nooblliu.zhangshang_yanyuan.ui.pages

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.nooblliu.zhangshang_yanyuan.ui.Routes
import com.nooblliu.zhangshang_yanyuan.ui.components.DetailScaffold
import ui.feice.mochi.basic.MochiButton
import ui.feice.mochi.basic.MochiSwitch
import ui.feice.mochi.basic.MochiTextField
import ui.feice.mochi.basic.Text
import ui.feice.mochi.list.MochiListCard
import ui.feice.mochi.list.MochiListRow
import ui.feice.mochi.list.MochiListSection
import ui.feice.mochi.theme.MochiTheme

/**
 * 水电余额页：展示余额、设置充值提醒。
 * 视觉重心是余额数字；不放历史账单图表。
 */
@Composable
fun UtilityScreen(onBack: () -> Unit, onOpen: (String) -> Unit) {
    var reminderOn by rememberSaveable { mutableStateOf(false) }
    var threshold by rememberSaveable { mutableStateOf("20") }
    var queried by rememberSaveable { mutableStateOf(false) }

    DetailScaffold(title = "水电余额", onBack = onBack) {
        item {
            MochiListCard {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(16.dp),
                    verticalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    Text(
                        text = if (queried) "¥ 36.50" else "尚未查询",
                        style = MochiTheme.textStyles.largeTitle,
                        color = MochiTheme.colorScheme.onSurface,
                    )
                    Text(
                        text = if (queried) "电费 ¥ 28.00 · 水费 ¥ 8.50" else "点击下方按钮查询宿舍水电余量",
                        style = MochiTheme.textStyles.footnote,
                        color = MochiTheme.colorScheme.onSurfaceVariant,
                    )
                }
                MochiListRow(
                    title = "立即查询",
                    onClick = { queried = true },
                )
            }
        }

        item {
            MochiListSection(header = "充值提醒") {
                MochiListRow(
                    title = "余额不足时提醒",
                    subtitle = "整点与半点检查余额",
                    trailing = {
                        MochiSwitch(
                            checked = reminderOn,
                            onCheckedChange = { reminderOn = it },
                        )
                    },
                )
                MochiListRow(
                    title = "提醒阈值（元）",
                    trailing = {
                        MochiTextField(
                            value = threshold,
                            onValueChange = { threshold = it },
                            placeholder = "20",
                        )
                    },
                )
            }
        }

        item {
            MochiButton(onClick = { onOpen(Routes.Autostart) }) {
                Text("开启后台运行权限")
            }
        }
    }
}
