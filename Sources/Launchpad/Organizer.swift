import Foundation

/// Sorts apps into folders by what they are: well-known apps by name, everything else by the
/// App Store category in its Info.plist.
enum Organizer {
    static let other = "Other"

    /// Name / bundle-ID fragments for apps whose category is missing or too broad. Checked in order.
    private static let rules: [(folder: String, keywords: [String])] = [
        ("AI", ["豆包", "千问", "元宝", "deepseek", "kimi", "grok", "claude", "chatgpt", "openai", "perplexity", "gemini", "copilot", "ollama", "lm studio", "msty", "jan.ai"]),
        ("Developer", ["终端", "codex", "antigravity", "xcode", "visual studio", "vscode", "cursor", "zed", "terminal", "iterm", "warp", "ghostty", "github",
                       "gitkraken", "sourcetree", "tower", "docker", "postman", "insomnia", "simulator", "instruments",
                       "android studio", "intellij", "pycharm", "webstorm", "jetbrains", "sublime", "nova", "idle",
                       "python", "markchart", "testflight", "tableplus", "sequel", "dbeaver", "proxyman", "charles", "console", "script editor",
                       "developer", "reality composer", "sf symbols"]),
        ("Creative", ["剪映专业版", "剪映", "达芬奇", "adobe", "photoshop", "lightroom", "illustrator", "premiere", "after effects", "acrobat", "creative cloud",
                      "figma", "sketch", "blender", "affinity", "pixelmator", "canva", "procreate", "final cut", "motion",
                      "compressor", "davinci", "capcut", "logic pro", "garageband", "mainstage", "artcraft", "lightcraft", "cinema",
                      "addictive keys", "ilok", "heavyocity", "native instruments", "kontakt"]),
        ("Social", ["微信", "企业微信", "qq", "飞书", "钉钉", "腾讯会议", "信息", "邮件", "slack", "discord", "whatsapp", "telegram", "signal", "messenger", "messages", "facetime", "zoom", "teams",
                    "skype", "webex", "mail", "spark", "outlook", "superhuman", "linkedin", "wechat", "line", "phone"]),
        ("Productivity", ["备忘录", "日历", "提醒事项", "无边记", "通讯录", "wps", "腾讯文档", "notion", "obsidian", "bear", "craft", "things", "todoist", "omnifocus", "reminders", "notes", "calendar",
                          "fantastical", "linear", "clickup", "asana", "trello", "jira", "monday", "microsoft word", "excel",
                          "powerpoint", "onenote", "journal", "freeform", "pages", "numbers", "keynote", "google docs", "google sheets", "google slides",
                          "google drive", "dropbox", "onedrive", "box", "1password", "bitwarden", "raycast", "alfred", "contacts"]),
        ("Media", ["抖音", "douyin", "tiktok", "网易云音乐", "音乐", "播客", "照片", "图书", "哔哩哔哩", "music", "spotify", "tv", "podcasts", "vlc", "iina", "infuse", "plex", "netflix", "youtube", "photos",
                   "image capture", "photo booth", "quicktime", "books", "kindle", "audible", "news", "stocks", "dvd player",
                   "stremio", "image playground"]),
        ("Browsers", ["quark", "safari浏览器", "夸克", "safari", "chrome", "firefox", "brave", "arc", "microsoft edge", "opera", "vivaldi", "orion", "zen browser", "dia"]),
        ("Games", ["steam", "epic games", "battle.net", "chess", "minecraft", "game center", "games", "x-plane", "whisky"]),
        ("Utilities", ["活动监视器", "磁盘工具", "系统设置", "计算器", "预览", "快捷指令", "密码", "字体册", "时钟", "utility", "utilities", "activity monitor", "disk", "system information", "migration", "keychain",
                       "bluetooth", "airport", "audio midi", "colorsync", "boot camp", "automator", "shortcuts", "screenshot",
                       "voiceover", "digital color", "font book", "preview", "textedit", "calculator", "clock", "weather",
                       "maps", "find my", "home", "passwords", "system settings", "app store", "stickies", "time machine",
                       "printer", "installer", "uninstall", "cleaner", "betterdisplay", "bartender", "rectangle", "magnet",
                       "logi", "focusrite", "karabiner", "amphetamine", "appcleaner", "the unarchiver", "keka", "uninstaller",
                       "iphone mirroring", "desk view", "feedback assistant", "folder actions", "license manager",
                       "screen sharing", "magnifier", "voice memos"]),
    ]

    private static let categories: [String: String] = [
        "developer-tools": "Developer",
        "graphics-design": "Creative", "photography": "Creative", "video": "Creative",
        "music": "Media", "entertainment": "Media", "books": "Media", "news": "Media",
        "social-networking": "Social",
        "productivity": "Productivity", "business": "Productivity",
        "utilities": "Utilities",
        "games": "Games",
        "finance": "Finance",
        "education": "Learning", "reference": "Learning",
        "lifestyle": "Lifestyle", "travel": "Lifestyle", "health-fitness": "Lifestyle", "medical": "Lifestyle",
        "weather": "Lifestyle", "sports": "Lifestyle", "food-and-drink": "Lifestyle", "navigation": "Lifestyle",
        "shopping": "Lifestyle",
    ]

    private static let knownBundles = [
        "com.tencent.xinwechat": "Social", "com.tencent.qq": "Social",
        "com.apple.mobilephone": "Social", "com.apple.iphonemirroring": "Utilities",
        "com.apple.quicktimeplayerx": "Media", "com.apple.preview": "Utilities",
        "com.apple.safari": "Browsers", "com.google.chrome": "Browsers",
        "com.apple.dt.xcode": "Developer", "com.openai.chat": "AI"
    ]

    // Index complete words once. Keep rule order for ambiguous names.
    private static let keywordIndex: [String: Int] = {
        var index: [String: Int] = [:]
        for (rank, rule) in rules.enumerated() {
            for word in rule.keywords where index[word] == nil { index[word] = rank }
        }
        return index
    }()
    private static let phrases = rules.enumerated().flatMap { rank, rule in
        rule.keywords.filter { $0.contains(" ") || $0.contains(".") || $0.contains("-") }
            .map { (rank, $0) }
    }

    static func folderName(for app: AppInfo) -> String {
        // Match both "QuickTime" as written and camel-split ("ClaudeCodeMonitor" → "claude code monitor").
        let plain = words(app.name, splitCamelCase: false), split = words(app.name, splitCamelCase: true)
        let names = [plain.joined(separator: " "), split.joined(separator: " ")]
        let bundle = app.bundleID?.lowercased() ?? ""
        if let known = knownBundles[bundle] { return known }
        var best = (plain + split).compactMap { keywordIndex[$0] }.min() ?? rules.count
        for (rank, phrase) in phrases {
            if rank >= best { break }
            if names.contains(where: { $0.contains(phrase) }) { best = rank; break }
        }
        if best < rules.count { return rules[best].folder }
        if bundle.contains(".app.") && (bundle.hasPrefix("com.google.chrome.") || bundle.hasPrefix("com.microsoft.edgemac.")) {
            return other // Installed web apps inherit the host browser's identifier.
        }
        let bundleParts = Set(bundle.split(separator: ".").dropFirst().map(String.init))
        if let rank = bundleParts.compactMap({ keywordIndex[$0] }).min() { return rules[rank].folder }
        if let info = Bundle(url: app.url)?.infoDictionary,
           let category = info["LSApplicationCategoryType"] as? String {
            let key = category.replacingOccurrences(of: "public.app-category.", with: "")
            if key.hasSuffix("-games") { return "Games" }
            if let folder = categories[key] { return folder }
        }
        if app.id.contains("/Utilities/") { return "Utilities" }
        return other
    }

    /// Lowercased words of a name, splitting camel case: "ClaudeCodeMonitor" → ["豆包", "千问", "元宝", "deepseek", "kimi", "grok", "claude", "code", "monitor"].
    private static func words(_ name: String, splitCamelCase: Bool) -> [String] {
        var spaced = ""
        var previous: Character?
        for char in name {
            if splitCamelCase, let previous, char.isUppercase, previous.isLowercase { spaced.append(" ") }
            spaced.append(char)
            previous = char
        }
        return spaced.lowercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "-" && $0 != "." })
            .map(String.init)
    }

    /// Replace the first selected icon in place. Leave unrelated icons in their original order.
    static func arranged(_ entries: [LayoutEntry], plan: [Folder], keepExisting: Bool) -> [LayoutEntry] {
        let base = keepExisting ? entries : entries.flatMap { entry in
            entry.folder?.apps.map(LayoutEntry.app) ?? [entry]
        }
        var available = Set(base.compactMap { entry -> String? in
            if case .app(let path) = entry { return path }
            return nil
        })
        var folders = base.compactMap(\.folder)
        var owner: [String: UUID] = [:]
        for proposal in plan {
            let name = proposal.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            let paths = proposal.apps.filter { available.remove($0) != nil }
            guard !paths.isEmpty else { continue }
            let index = folders.firstIndex { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame } ?? folders.count
            if index == folders.count {
                let id = folders.contains { $0.id == proposal.id } ? UUID() : proposal.id
                folders.append(Folder(id: id, name: name, apps: []))
            }
            folders[index].apps += paths
            for path in paths { owner[path] = folders[index].id }
        }
        guard !owner.isEmpty else { return entries }
        var placed = Set(base.compactMap { $0.folder?.id })
        return base.compactMap { entry in
            switch entry {
            case .folder(let old):
                return folders.first { $0.id == old.id }.map(LayoutEntry.folder)
            case .app(let path):
                guard let id = owner[path] else { return entry }
                guard placed.insert(id).inserted else { return nil }
                return folders.first { $0.id == id }.map(LayoutEntry.folder)
            }
        }
    }

    /// Proposed folders for the given apps. Groups of one stay loose, as does anything unrecognised.
    static func plan(for apps: [AppInfo]) -> [Folder] {
        var grouped: [String: [AppInfo]] = [:]
        for app in apps {
            guard !Task.isCancelled else { return [] }
            grouped[folderName(for: app), default: []].append(app)
        }
        return grouped
            .filter { $0.key != other && $0.value.count >= 2 }
            .map { name, apps in
                Folder(id: UUID(), name: name,
                       apps: apps.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }.map(\.id))
            }
            .sorted { $0.name < $1.name }
    }
}
