package com.nooblliu.zhangshang_yanyuan.ui

import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.ui.Modifier
import com.nooblliu.zhangshang_yanyuan.ui.pages.AboutScreen
import com.nooblliu.zhangshang_yanyuan.ui.pages.AiSourceScreen
import com.nooblliu.zhangshang_yanyuan.ui.pages.AttachmentScreen
import com.nooblliu.zhangshang_yanyuan.ui.pages.AutostartScreen
import com.nooblliu.zhangshang_yanyuan.ui.pages.ClearTimetableScreen
import com.nooblliu.zhangshang_yanyuan.ui.pages.DashboardScreen
import com.nooblliu.zhangshang_yanyuan.ui.pages.EmptyRoomsScreen
import com.nooblliu.zhangshang_yanyuan.ui.pages.ExpressScreen
import com.nooblliu.zhangshang_yanyuan.ui.pages.FeaturesScreen
import com.nooblliu.zhangshang_yanyuan.ui.pages.JwglScreen
import com.nooblliu.zhangshang_yanyuan.ui.pages.NoticeScreen
import com.nooblliu.zhangshang_yanyuan.ui.pages.ProfileScreen
import com.nooblliu.zhangshang_yanyuan.ui.pages.SettingsScreen
import com.nooblliu.zhangshang_yanyuan.ui.pages.TermScreen
import com.nooblliu.zhangshang_yanyuan.ui.pages.TimetableScreen
import com.nooblliu.zhangshang_yanyuan.ui.pages.UtilityScreen
import com.nooblliu.zhangshang_yanyuan.ui.pages.WpsFormScreen
import com.nooblliu.zhangshang_yanyuan.ui.theme.newThemeController
import kotlinx.collections.immutable.persistentListOf
import ui.feice.mochi.basic.MochiTabItem
import ui.feice.mochi.basic.MochiToastHost
import ui.feice.mochi.basic.MochiToastState
import ui.feice.mochi.basic.rememberMochiToastState
import ui.feice.mochi.effect.overscroll.ProvideMochiOverscroll
import ui.feice.mochi.icons.MochiIconStyle
import ui.feice.mochi.icons.MochiLucideIcon
import ui.feice.mochi.navigation.MochiNavHost
import ui.feice.mochi.navigation.MochiTabScaffold
import ui.feice.mochi.navigation.rememberMochiNavigator
import ui.feice.mochi.navigation.rememberMochiTabScaffoldState
import ui.feice.mochi.theme.MochiTheme

/** 根主题、越界回弹、导航栈、共享提示条。 */
@Composable
fun AppRoot() {
    val controller = remember { newThemeController() }
    MochiTheme(controller = controller) {
        val nav = rememberMochiNavigator(Routes.Tabs)
        val toast = rememberMochiToastState()
        val tabState = rememberMochiTabScaffoldState()
        val onOpen: (String) -> Unit = { route -> nav.push(route) }
        val onBack: () -> Unit = { nav.pop() }

        val tabs = remember {
            persistentListOf(
                MochiTabItem(
                    label = "看板",
                    selectedIcon = { tint -> MochiLucideIcon("calendar-days", tint = tint, style = MochiIconStyle.Filled) },
                ) { tint -> MochiLucideIcon("calendar-days", tint = tint) },
                MochiTabItem(
                    label = "功能",
                    selectedIcon = { tint -> MochiLucideIcon("layout-grid", tint = tint, style = MochiIconStyle.Filled) },
                ) { tint -> MochiLucideIcon("layout-grid", tint = tint) },
                MochiTabItem(
                    label = "设置",
                    selectedIcon = { tint -> MochiLucideIcon("settings", tint = tint, style = MochiIconStyle.Filled) },
                ) { tint -> MochiLucideIcon("settings", tint = tint) },
            )
        }

        ProvideMochiOverscroll {
            // 教务/WPS 表单等页面含原生 WebView，按 Mochi 规范关闭窗口级玻璃采样。
            MochiNavHost(nav, modifier = Modifier.fillMaxSize(), windowGlass = false) { route ->
                when (route) {
                    Routes.Tabs -> MochiTabScaffold(
                        items = tabs,
                        state = tabState,
                    ) { index ->
                        when (index) {
                            0 -> DashboardScreen(onOpen = onOpen)
                            1 -> FeaturesScreen(onOpen = onOpen)
                            else -> SettingsScreen(onOpen = onOpen, toast = toast)
                        }
                    }

                    Routes.Timetable -> TimetableScreen(onBack = onBack, onOpen = onOpen)
                    Routes.Jwgl -> JwglScreen(onBack = onBack)
                    Routes.Utility -> UtilityScreen(onBack = onBack, onOpen = onOpen)
                    Routes.Notice -> NoticeScreen(onBack = onBack)
                    Routes.Express -> ExpressScreen(onBack = onBack)
                    Routes.Attachment -> AttachmentScreen(onBack = onBack, onOpen = onOpen)
                    Routes.EmptyRooms -> EmptyRoomsScreen(onBack = onBack)
                    Routes.WpsForm -> WpsFormScreen(onBack = onBack)

                    Routes.Profile -> ProfileScreen(onBack = onBack)
                    Routes.About -> AboutScreen(onBack = onBack, onOpen = onOpen)
                    Routes.AiSource -> AiSourceScreen(onBack = onBack)
                    Routes.Autostart -> AutostartScreen(onBack = onBack)
                    Routes.ClearTimetable -> ClearTimetableScreen(onBack = onBack)
                    Routes.Term -> TermScreen(onBack = onBack)
                    else -> DashboardScreen(onOpen = onOpen)
                }
            }
            MochiToastHost(toast)
        }
    }
}
