package com.nooblliu.zhangshang_yanyuan.ui.pages

import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import com.nooblliu.zhangshang_yanyuan.ui.components.DetailScaffold
import ui.feice.mochi.list.MochiListRow
import ui.feice.mochi.list.MochiListSection

private val terms = listOf(
    "2026–2027 学年第一学期",
    "2025–2026 学年第二学期",
    "2025–2026 学年第一学期",
)

/**
 * 学期页：选择当前课表所属学期。
 * 视觉重心是学期单选列表；不放学期创建表单。
 */
@Composable
fun TermScreen(onBack: () -> Unit) {
    var selected by rememberSaveable { mutableIntStateOf(0) }
    DetailScaffold(title = "当前学期", onBack = onBack) {
        item {
            MochiListSection(header = "选择学期") {
                terms.forEachIndexed { index, name ->
                    MochiListRow(
                        title = name,
                        onClick = { selected = index },
                        checked = selected == index,
                    )
                }
            }
        }
    }
}
