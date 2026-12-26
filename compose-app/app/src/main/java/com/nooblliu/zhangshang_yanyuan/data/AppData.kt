package com.nooblliu.zhangshang_yanyuan.data

import com.nooblliu.zhangshang_yanyuan.ui.Routes

/** 功能页入口，文案与 Flutter 版 home_page.dart 保持一致。 */
data class FeatureEntry(
    val title: String,
    val subtitle: String,
    val icon: String,
    val route: String,
    val tag: String? = null,
)

data class FeatureGroup(
    val title: String,
    val entries: List<FeatureEntry>,
)

val featureGroups: List<FeatureGroup> = listOf(
    FeatureGroup(
        title = "学习功能",
        entries = listOf(
            FeatureEntry("我的课表", "快捷查看本学期课表", "calendar-days", Routes.Timetable),
            FeatureEntry("教务系统", "快速访问并自动登录教务系统", "graduation-cap", Routes.Jwgl),
            FeatureEntry("附属日程", "管理晚自习和阳光体育时间，合并首页看板", "clock", Routes.Attachment),
            FeatureEntry("空教室查询", "查查一二教哪间教室没课，找地方自习", "door-open", Routes.EmptyRooms),
            FeatureEntry("WPS表单快报", "识别表单题目、预填并按开放时间定时提交", "clipboard-list", Routes.WpsForm),
        ),
    ),
    FeatureGroup(
        title = "班委工作",
        entries = listOf(
            FeatureEntry("通知转写", "一键转写学院下发的通知，快捷发布班群", "notebook-pen", Routes.Notice, tag = "AI"),
        ),
    ),
    FeatureGroup(
        title = "校园生活",
        entries = listOf(
            FeatureEntry("水电余额", "快速查询宿舍水电余量，可设置充值提醒", "droplet", Routes.Utility),
            FeatureEntry("快递站状态", "看看现在快递站关门没，决定是否拿快递", "truck", Routes.Express),
        ),
    ),
)

data class CourseSlot(
    val name: String,
    val place: String,
    val teacher: String,
    val section: String,
)

/** 看板示例课程，后续接 TimetableRepository 替换。 */
val todayCourses: List<CourseSlot> = listOf(
    CourseSlot("数据结构", "一教 302", "陈老师", "1–2 节"),
    CourseSlot("大学英语", "二教 105", "李老师", "3–4 节"),
    CourseSlot("移动应用开发", "实验楼 B204", "王老师", "7–8 节"),
)

data class AttachmentItem(
    val label: String,
    val time: String,
    val detail: String,
)

val todayAttachments: List<AttachmentItem> = listOf(
    AttachmentItem("晚自习", "19:30–21:30", "请提前十分钟到教室签到"),
    AttachmentItem("阳光体育", "16:30–17:30", "本周安排：慢跑打卡"),
)

data class ExpressStatus(
    val name: String,
    val open: Boolean,
    val hours: String,
    val note: String,
)

val expressStatuses: List<ExpressStatus> = listOf(
    ExpressStatus("校内菜鸟驿站", true, "09:00–21:00", "当前营业中"),
    ExpressStatus("校内邮政自提点", true, "周一至周六 10:00–19:00", "当前营业中"),
    ExpressStatus("北区快递中心", false, "08:30–20:00", "已打烊"),
)
