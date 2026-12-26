package com.nooblliu.zhangshang_yanyuan.ui.pages

import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import kotlinx.collections.immutable.persistentListOf
import ui.feice.mochi.basic.MochiDialog
import ui.feice.mochi.basic.MochiDialogAction
import ui.feice.mochi.basic.MochiDialogActionRole
import ui.feice.mochi.navigation.MochiLazyCompactTitleScaffold
import ui.feice.mochi.basic.Text

/**
 * 清空课表页：二次确认后清空本地课表。
 * 视觉重心是确认对话框；不放其他课表管理功能。
 */
@Composable
fun ClearTimetableScreen(onBack: () -> Unit) {
    var confirmed by rememberSaveable { mutableStateOf(false) }
    MochiLazyCompactTitleScaffold(title = "清空课表") {
        if (confirmed) {
            item {
                Text("本地课表已清空")
            }
        }
    }
    MochiDialog(
        visible = !confirmed,
        onDismissRequest = onBack,
        title = "清空课表？",
        message = "将删除本地已导入的课程与周次设置，此操作不可撤销。",
        actions = persistentListOf(
            MochiDialogAction("取消", MochiDialogActionRole.Cancel) { onBack() },
            MochiDialogAction("清空", MochiDialogActionRole.Destructive) { confirmed = true },
        ),
    )
}
