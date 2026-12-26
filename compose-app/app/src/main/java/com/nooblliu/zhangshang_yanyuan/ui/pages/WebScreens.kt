package com.nooblliu.zhangshang_yanyuan.ui.pages

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillParentMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import com.nooblliu.zhangshang_yanyuan.webview.IsolatedWebView
import ui.feice.mochi.navigation.MochiBackButton
import ui.feice.mochi.navigation.MochiLazyCompactTitleScaffold

private const val JwglUrl = "https://jwgl.zqu.edu.cn/"
private const val WpsUrl = "https://docs.qq.com/"

/**
 * 教务系统页：用原生 WebView 承载教务站点。
 * 视觉重心是网页内容本身；顶栏只保留返回。
 */
@Composable
fun JwglScreen(onBack: () -> Unit) {
    MochiLazyCompactTitleScaffold(
        title = "教务系统",
        navigationIcon = { MochiBackButton(onClick = onBack) },
    ) {
        item {
            Box(Modifier.fillParentMaxSize()) {
                IsolatedWebView(url = JwglUrl)
            }
        }
    }
}

/**
 * 空教室查询页：WebView 承载教务空教室查询。
 * 视觉重心是网页内容本身；不放额外筛选卡片。
 */
@Composable
fun EmptyRoomsScreen(onBack: () -> Unit) {
    MochiLazyCompactTitleScaffold(
        title = "空教室查询",
        navigationIcon = { MochiBackButton(onClick = onBack) },
    ) {
        item {
            Box(Modifier.fillParentMaxSize()) {
                IsolatedWebView(url = JwglUrl)
            }
        }
    }
}

/**
 * WPS 表单快报页：WebView 承载表单页面。
 * 视觉重心是网页内容本身；自动提交逻辑待迁移。
 */
@Composable
fun WpsFormScreen(onBack: () -> Unit) {
    MochiLazyCompactTitleScaffold(
        title = "WPS表单快报",
        navigationIcon = { MochiBackButton(onClick = onBack) },
    ) {
        item {
            Box(Modifier.fillParentMaxSize()) {
                IsolatedWebView(url = WpsUrl)
            }
        }
    }
}
