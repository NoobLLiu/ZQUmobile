package com.nooblliu.zhangshang_yanyuan.ui.pages

import androidx.compose.runtime.Composable
import com.nooblliu.zhangshang_yanyuan.data.featureGroups
import ui.feice.mochi.icons.MochiLucideIcon
import ui.feice.mochi.list.MochiListRow
import ui.feice.mochi.list.MochiListSection
import ui.feice.mochi.navigation.MochiLazyLargeTitleScaffold

/**
 * 功能页：按分类进入全部功能。
 * 视觉重心是分组入口列表；不放统计卡片或推荐横幅。
 */
@Composable
fun FeaturesScreen(onOpen: (String) -> Unit) {
    MochiLazyLargeTitleScaffold(title = "功能") {
        featureGroups.forEach { group ->
            item {
                MochiListSection(header = group.title) {
                    group.entries.forEach { entry ->
                        MochiListRow(
                            title = entry.title,
                            subtitle = entry.subtitle,
                            value = entry.tag,
                            leading = { MochiLucideIcon(entry.icon) },
                            chevron = true,
                            onClick = { onOpen(entry.route) },
                        )
                    }
                }
            }
        }
    }
}
