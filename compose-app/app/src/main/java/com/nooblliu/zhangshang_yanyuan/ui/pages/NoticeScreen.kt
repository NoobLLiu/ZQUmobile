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
import ui.feice.mochi.list.MochiListSection
import ui.feice.mochi.theme.MochiTheme

/**
 * 通知转写页：把学院通知改写成可发班群的文本。
 * 视觉重心是原文输入与转写结果；不放模型管理。
 */
@Composable
fun NoticeScreen(onBack: () -> Unit) {
    var source by rememberSaveable { mutableStateOf("") }
    var result by rememberSaveable { mutableStateOf("") }

    DetailScaffold(title = "通知转写", onBack = onBack) {
        item {
            MochiListSection(
                header = "原始通知",
                footer = "粘贴年级群或辅导员发的通知全文",
            ) {
                MochiListCard {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(16.dp),
                        verticalArrangement = Arrangement.spacedBy(12.dp),
                    ) {
                        MochiTextField(
                            value = source,
                            onValueChange = { source = it },
                            placeholder = "在此粘贴通知内容",
                            singleLine = false,
                            modifier = Modifier.fillMaxWidth(),
                        )
                        MochiButton(
                            onClick = { result = "各位同学：\n$source" },
                            enabled = source.isNotBlank(),
                        ) {
                            Text("生成班群通知")
                        }
                    }
                }
            }
        }
        if (result.isNotBlank()) {
            item {
                MochiListSection(header = "转写结果") {
                    MochiListCard {
                        Column(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(16.dp),
                            verticalArrangement = Arrangement.spacedBy(12.dp),
                        ) {
                            Text(
                                text = result,
                                style = MochiTheme.textStyles.body,
                                color = MochiTheme.colorScheme.onSurface,
                            )
                            MochiButton(onClick = { result = "" }) {
                                Text("清空")
                            }
                        }
                    }
                }
            }
        }
    }
}
