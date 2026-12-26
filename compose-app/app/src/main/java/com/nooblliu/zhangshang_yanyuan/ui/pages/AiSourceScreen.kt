package com.nooblliu.zhangshang_yanyuan.ui.pages

import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import com.nooblliu.zhangshang_yanyuan.ui.components.DetailScaffold
import ui.feice.mochi.list.MochiListRow
import ui.feice.mochi.list.MochiListSection

private val sources = listOf("DeepSeek", "自定义 OpenAI 兼容接口", "仅本地模板")

/**
 * AI 来源页：选择通知转写使用的服务。
 * 视觉重心是来源单选列表；不放密钥编辑表单。
 */
@Composable
fun AiSourceScreen(onBack: () -> Unit) {
    var selected by rememberSaveable { mutableIntStateOf(0) }
    DetailScaffold(title = "AI 来源", onBack = onBack) {
        item {
            MochiListSection(
                header = "服务来源",
                footer = "密钥与账号配置将在业务逻辑迁移时接入",
            ) {
                sources.forEachIndexed { index, name ->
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
