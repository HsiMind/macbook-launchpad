import Foundation

enum LaunchLanguage: String, CaseIterable {
    case english = "en"
    case chinese = "zh-Hans"

    static func load(from defaults: UserDefaults, preferredLanguage: String? = Locale.preferredLanguages.first) -> Self {
        if let saved = defaults.string(forKey: "interfaceLanguage"), let language = Self(rawValue: saved) {
            return language
        }
        return preferredLanguage?.hasPrefix("zh") == true ? .chinese : .english
    }

    func save(to defaults: UserDefaults) {
        defaults.set(rawValue, forKey: "interfaceLanguage")
    }

    func text(_ source: String) -> String {
        self == .chinese ? Self.chineseStrings[source, default: source] : source
    }

    private static let chineseStrings: [String: String] = [
        "Open Launch": "打开 Launch",
        "Keyboard shortcut": "键盘快捷键",
        "Hot corner": "触发角",
        "Off": "关闭",
        "Top Left": "左上角",
        "Top Right": "右上角",
        "Bottom Left": "左下角",
        "Bottom Right": "右下角",
        "Trackpad pinch": "触控板捏合",
        "Fingers": "手指数",
        "Thumb + 3 fingers": "拇指加三指",
        "Thumb + 4 fingers": "拇指加四指",
        "Spread to close Launch": "张开手指关闭 Launch",
        "The system uses this gesture to show the desktop. Enabling it here may trigger both actions.": "默认保留系统的张开显示桌面手势。开启此项可能同时触发显示桌面。",
        "System app browsing by pinch is off": "系统的捏合显示应用已关闭",
        "A four-finger pinch also opens the system Apps panel": "四指捏合也会打开系统的应用程序面板",
        "Only the Spotlight pinch shortcut is disabled. Show Desktop, pinch to zoom and switching Spaces keep their settings.": "仅关闭聚焦的捏合入口。张开显示桌面、双指缩放和切换空间保持不变。",
        "Resolve Four-Finger Pinch Conflict": "解决四指捏合冲突",
        "Restoring the original setting disables four-finger pinch in Launch. Restore it before uninstalling.": "恢复原始设置会停用 Launch 的四指捏合。卸载前请先恢复。",
        "Restore Original System Setting": "恢复系统原始设置",
        "Launchpad is running. Check that its pinch gesture is off.": "原版 Launchpad 正在运行，请确认它的捏合开关已关闭。",
        "Check Again": "重新检测",
        "Open Trackpad Settings": "打开触控板设置",
        "This version of macOS has not been verified. Use System Settings to change the gesture.": "此版本的 macOS 尚未验证独立手势开关，请使用系统设置。",
        "Could not read the system pinch setting. Check Trackpad settings.": "无法确认系统捏合设置，请检查触控板设置。",
        "The system did not confirm the change. The original setting was saved.": "系统未确认更改，请重新检查。原始记录已保留。",
        "Could not confirm the saved original setting. No change was made.": "无法确认原始设置记录，已停止操作。",
        "Language": "语言",
        "Layout": "布局",
        "Layout imported from Launchpad": "已从 Launchpad 导入布局",
        "Import Layout from Launchpad…": "从 Launchpad 导入布局…",
        "Classic grid (7 × 5)": "经典网格（7 × 5）",
        "Columns: %@": "列数：%@",
        "Rows: %@": "行数：%@",
        "Icon size": "图标大小",
        "Horizontal gap": "水平间距",
        "Vertical gap": "垂直间距",
        "Label size": "名称字号",
        "Launch reduces spacing and icon size when needed to fit your screen.": "Launch 会按需缩小间距和图标以适应屏幕。",
        "Background": "背景",
        "Wallpaper blur": "壁纸模糊",
        "Darken": "背景暗化",
        "Restore Classic Appearance": "恢复经典外观",
        "Restores grid and background settings. App order and folders stay unchanged.": "恢复网格和背景设置，保留应用排列和文件夹。",
        "General": "通用",
        "Open at login": "登录时打开",
        "Rescan Apps": "重新扫描应用",
        "Show Hidden Apps (%@)": "显示隐藏的应用（%@）",
        "Reset Layout…": "重置布局…",
        "Auto": "自动",
        "Replace your Launch layout?": "替换当前 Launch 布局？",
        "Launch will back up your current layout and import the order and folders of visible apps from Launchpad once. The two apps won’t sync.": "Launch 会备份当前布局，再从 Launchpad 一次性导入可见应用的顺序和文件夹。两个应用的布局各自保存。",
        "Import": "导入",
        "Cancel": "取消",
        "Couldn’t import layout": "无法导入布局",
        "Reset layout?": "重置布局？",
        "All folders are removed and apps are sorted alphabetically.": "所有文件夹将被移除，应用会按名称排序。",
        "Reset": "重置",
        "Press shortcut…": "按下快捷键…",
        "Launch Settings": "Launch 设置",
        "About Launch": "关于 Launch",
        "Settings…": "设置…",
        "Settings": "设置",
        "Show Launch": "显示 Launch",
        "Hide Launch": "隐藏 Launch",
        "Quit Launch": "退出 Launch",
        "Edit": "编辑",
        "Cut": "剪切",
        "Copy": "复制",
        "Paste": "粘贴",
        "Select All": "全选",
        "Window": "窗口",
        "Close": "关闭",
        "New Folder": "新建文件夹",
        "Add Application…": "添加应用…",
        "Choose apps to add to Launch": "选择要添加到 Launch 的应用",
        "Add": "添加",
        "Smart Organize": "一键智能整理",
        "Preview and Customize…": "预览与自定义分类…",
        "Automatically categorize new apps": "新安装的应用自动归类",
        "No apps to organize": "暂无可整理的应用",
        "Organize Apps": "整理应用",
        "Drop apps to add them to Launch": "拖放以添加应用",
        "Search": "搜索",
        "Clear Search": "清除搜索",
        "No Results": "无结果",
        "No apps match “%@”": "找不到与“%@”匹配的应用",
        "Open": "打开",
        "Ungroup": "解散文件夹",
        "Show in Finder": "在访达中显示",
        "Hide from Launch": "在 Launch 中隐藏",
        "New Folder with “%@”": "用“%@”新建文件夹",
        "Remove from Folder": "移出文件夹",
        "Folder Name": "文件夹名称",
        "Folder name": "文件夹名称",
        "Done Adding": "完成添加",
        "Add Apps": "添加应用",
        "Drag apps here, or click + to add some.": "拖入应用，或点击加号添加。",
        "Group your apps into folders by what they do. You can undo this afterwards.": "按用途将应用整理到文件夹中，整理后可以撤销。",
        "Keep my existing folders": "保留现有文件夹",
        "Everything is already organized.": "应用已整理完毕。",
        "Developer": "开发",
        "Creative": "创意",
        "Social": "社交",
        "Productivity": "效率",
        "Media": "影音",
        "Browsers": "浏览器",
        "Games": "游戏",
        "Utilities": "实用工具",
        "Finance": "财务",
        "Learning": "学习",
        "Lifestyle": "生活",
        "Deselect All": "取消全选",
        "Organizing will replace existing folders. Unselected apps will stay on the grid.": "整理后将替换现有文件夹，未勾选的应用将单独显示在网格中。",
        "Grouping apps…": "正在分类…",
        "Name each folder. New folders need at least two apps.": "请为文件夹命名。新建文件夹需至少两个应用。",
        "%@ apps selected · Undo available": "已选 %@ 个应用 · 整理后可撤销",
        "Collapse %@": "收起%@",
        "Show apps in %@": "查看%@中的应用",
        "Organize": "整理",
        "Filter apps": "筛选应用",
        "Done": "完成",
        "Add %@": "添加 %@",
        "Apps organized into folders": "应用已整理到文件夹",
        "Undo": "撤销",
    ]
}

@MainActor func L(_ source: String) -> String {
    Preferences.shared.language.text(source)
}

@MainActor func LF(_ format: String, _ value: String) -> String {
    String(format: L(format), value)
}
