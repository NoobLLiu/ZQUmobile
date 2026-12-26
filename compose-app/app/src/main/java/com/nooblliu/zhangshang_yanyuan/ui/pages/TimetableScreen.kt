package com.nooblliu.zhangshang_yanyuan.ui.pages

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.nooblliu.zhangshang_yanyuan.data.todayCourses
import com.nooblliu.zhangshang_yanyuan.ui.Routes
import ui.feice.mochi.basic.Text
import ui.feice.mochi.icons.MochiLucideIcon
import ui.feice.mochi.list.MochiListCard
import ui.feice.mochi.list.MochiListRow
import ui.feice.mochi.list.MochiListSection
import ui.feice.mochi.navigation.MochiBackButton
import ui.feice.mochi.navigation.MochiLazyCompactTitleScaffold
import ui.feice.mochi.theme.MochiTheme

/**
 * 课表页：切换周次并查看课程安排。
 * 视觉重心是周次选择与课程列表；不放课程编辑表单。
 */
@Composable
fun TimetableScreen(onBack: () -> Unit, onOpen: (String) -> Unit) {
    var selectedWeek by rememberSaveable { mutableIntStateOf(1) }
    MochiLazyCompactTitleScaffold(
        title = "我的课表",
        navigationIcon = { MochiBackButton(onClick = onBack) },
    ) {
        item {
            MochiListSection(header = "周次") {
                for (week in 1..4) {
                    MochiListRow(
                        title = "第 $week 周",
                        onClick = { selectedWeek = week },
                        checked = selectedWeek == week,
                    )
                }
            }
        }
        item {
            MochiListSection(header = "第 $selectedWeek 周课程") {
                todayCourses.forEach { course ->
                    MochiListRow(
                        title = course.name,
                        subtitle = "${course.place} · ${course.teacher}",
                        value = course.section,
                    )
                }
            }
        }
        item {
            MochiListCard {
                Column(Modifier.padding(16.dp)) {
                    Text(
                        text = "课表数据来自教务系统",
                        style = MochiTheme.textStyles.footnote,
                        color = MochiTheme.colorScheme.onSurfaceVariant,
                    )
                }
                MochiListRow(
                    title = "前往教务系统导入",
                    leading = { MochiLucideIcon("graduation-cap") },
                    chevron = true,
                    onClick = { onOpen(Routes.Jwgl) },
                )
            }
        }
    }
}
