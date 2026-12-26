package com.nooblliu.zhangshang_yanyuan.ui.pages

import androidx.compose.runtime.Composable
import com.nooblliu.zhangshang_yanyuan.data.expressStatuses
import com.nooblliu.zhangshang_yanyuan.data.todayAttachments
import com.nooblliu.zhangshang_yanyuan.data.todayCourses
import com.nooblliu.zhangshang_yanyuan.ui.Routes
import ui.feice.mochi.icons.MochiLucideIcon
import ui.feice.mochi.list.MochiListRow
import ui.feice.mochi.list.MochiListSection
import ui.feice.mochi.navigation.MochiLazyLargeTitleScaffold

/**
 * 看板：一屏看完今日课程、附属日程与校园状态。
 * 视觉重心是今日课程；不放完整课程网格和设置入口。
 */
@Composable
fun DashboardScreen(onOpen: (String) -> Unit) {
    MochiLazyLargeTitleScaffold(title = "看板") {
        item {
            MochiListSection(
                header = "今日课程",
                footer = "点课程可打开完整课表",
            ) {
                if (todayCourses.isEmpty()) {
                    MochiListRow(title = "今天没有课", subtitle = "好好休息")
                } else {
                    todayCourses.forEach { course ->
                        MochiListRow(
                            title = course.name,
                            subtitle = "${course.place} · ${course.teacher}",
                            value = course.section,
                            chevron = true,
                            onClick = { onOpen(Routes.Timetable) },
                        )
                    }
                }
            }
        }

        item {
            MochiListSection(header = "附属日程") {
                todayAttachments.forEach { item ->
                    MochiListRow(
                        title = item.label,
                        subtitle = item.detail,
                        value = item.time,
                        leading = { MochiLucideIcon("clock") },
                        chevron = true,
                        onClick = { onOpen(Routes.Attachment) },
                    )
                }
            }
        }

        item {
            MochiListSection(header = "校园状态") {
                MochiListRow(
                    title = "水电余额",
                    subtitle = "查询宿舍水电余量与充值提醒",
                    leading = { MochiLucideIcon("droplet") },
                    chevron = true,
                    onClick = { onOpen(Routes.Utility) },
                )
                val openCount = expressStatuses.count { it.open }
                MochiListRow(
                    title = "快递站状态",
                    value = "$openCount 处营业中",
                    leading = { MochiLucideIcon("truck") },
                    chevron = true,
                    onClick = { onOpen(Routes.Express) },
                )
            }
        }
    }
}
