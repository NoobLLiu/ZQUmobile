package com.nooblliu.zhangshang_yanyuan.ui.components

import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.runtime.Composable
import ui.feice.mochi.navigation.MochiBackButton
import ui.feice.mochi.navigation.MochiLazyCompactTitleScaffold

/** 所有二级页面统一的紧凑标题栏与返回按钮。 */
@Composable
fun DetailScaffold(
    title: String,
    onBack: () -> Unit,
    content: LazyListScope.() -> Unit,
) {
    MochiLazyCompactTitleScaffold(
        title = title,
        navigationIcon = { MochiBackButton(onClick = onBack) },
        content = content,
    )
}
