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
import com.nooblliu.zhangshang_yanyuan.ui.components.DetailScaffold
import ui.feice.mochi.basic.MochiButton
import ui.feice.mochi.basic.MochiTextField
import ui.feice.mochi.basic.Text
import ui.feice.mochi.list.MochiListCard

/**
 * 个人资料页：填写姓名、学号、班级等基础信息。
 * 视觉重心是表单；不放头像上传。
 */
@Composable
fun ProfileScreen(onBack: () -> Unit) {
    var name by rememberSaveable { mutableStateOf("") }
    var studentId by rememberSaveable { mutableStateOf("") }
    var className by rememberSaveable { mutableStateOf("") }
    var saved by rememberSaveable { mutableStateOf(false) }

    DetailScaffold(title = "个人资料", onBack = onBack) {
        item {
            MochiListCard {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(16.dp),
                    verticalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    MochiTextField(
                        value = name,
                        onValueChange = { name = it; saved = false },
                        placeholder = "姓名",
                        modifier = Modifier.fillMaxWidth(),
                    )
                    MochiTextField(
                        value = studentId,
                        onValueChange = { studentId = it; saved = false },
                        placeholder = "学号",
                        modifier = Modifier.fillMaxWidth(),
                    )
                    MochiTextField(
                        value = className,
                        onValueChange = { className = it; saved = false },
                        placeholder = "班级",
                        modifier = Modifier.fillMaxWidth(),
                    )
                    MochiButton(
                        onClick = { saved = true },
                        enabled = name.isNotBlank() && studentId.isNotBlank(),
                    ) {
                        Text(if (saved) "已保存" else "保存")
                    }
                }
            }
        }
    }
}
