package com.nooblliu.zhangshang_yanyuan.ui.pages

import androidx.compose.runtime.Composable
import com.nooblliu.zhangshang_yanyuan.data.expressStatuses
import com.nooblliu.zhangshang_yanyuan.ui.components.DetailScaffold
import ui.feice.mochi.icons.MochiLucideIcon
import ui.feice.mochi.list.MochiListRow
import ui.feice.mochi.list.MochiListSection

/**
 * 快递站状态页：查看各站点当前是否营业。
 * 视觉重心是站点状态列表；不放地图与路线规划。
 */
@Composable
fun ExpressScreen(onBack: () -> Unit) {
    DetailScaffold(title = "快递站状态", onBack = onBack) {
        item {
            MochiListSection(
                header = "校内站点",
                footer = "营业时间可能随节假日调整，以现场公告为准",
            ) {
                expressStatuses.forEach { station ->
                    MochiListRow(
                        title = station.name,
                        subtitle = "${station.hours} · ${station.note}",
                        value = if (station.open) "营业中" else "已打烊",
                        leading = { MochiLucideIcon("truck") },
                    )
                }
            }
        }
    }
}
