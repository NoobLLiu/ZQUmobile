package com.nooblliu.zhangshang_yanyuan.ui.pages

import android.content.Intent
import android.net.Uri
import android.provider.Settings
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import com.nooblliu.zhangshang_yanyuan.ui.components.DetailScaffold
import ui.feice.mochi.basic.MochiButton
import ui.feice.mochi.basic.Text
import ui.feice.mochi.list.MochiListCard
import ui.feice.mochi.list.MochiListSection
import ui.feice.mochi.theme.MochiTheme

/**
 * 自启动引导页：指导用户开启通知与后台运行权限。
 * 视觉重心是步骤说明与系统设置入口；不自动修改系统设置。
 */
@Composable
fun AutostartScreen(onBack: () -> Unit) {
    val context = LocalContext.current
    DetailScaffold(title = "后台运行引导", onBack = onBack) {
        item {
            MochiListSection(header = "为保证提醒准时") {
                MochiListCard {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(16.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        Text(
                            text = "1. 允许发送通知，以便水电余额不足时收到提醒。",
                            style = MochiTheme.textStyles.body,
                            color = MochiTheme.colorScheme.onSurface,
                        )
                        Text(
                            text = "2. 在系统设置中允许本应用后台运行与自启动。",
                            style = MochiTheme.textStyles.body,
                            color = MochiTheme.colorScheme.onSurface,
                        )
                        Text(
                            text = "3. 关闭电池优化对掌上砚园的限制。",
                            style = MochiTheme.textStyles.body,
                            color = MochiTheme.colorScheme.onSurface,
                        )
                        MochiButton(onClick = {
                            val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                                data = Uri.fromParts("package", context.packageName, null)
                            }
                            context.startActivity(intent)
                        }) {
                            Text("打开应用设置")
                        }
                    }
                }
            }
        }
    }
}
