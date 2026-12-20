import Foundation

/// Build once per changed app. Queries reuse the folded names and syllables.
struct AppSearchIndex {
    private struct Name {
        let raw: String
        let words: [String]
        let compact: String
        let initials: String
        let forms: [[String]]
        let pinyin: String

        init(_ value: String) {
            raw = fold(value)
            words = raw.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
            compact = words.joined()
            var units: [[String]] = []
            for word in words {
                // Transform whole Chinese runs so ICU can use context for polyphonic characters.
                var start = word.startIndex
                while start < word.endIndex {
                    let han = word[start].isHan
                    let end = word[start...].firstIndex { $0.isHan != han } ?? word.endIndex
                    let run = String(word[start..<end])
                    let letters = Array(run)
                    if han {
                        let latin = run.applyingTransform(.mandarinToLatin, reverse: false) ?? run
                        let syllables = fold(latin).split(separator: " ")
                        for (i, character) in letters.enumerated() {
                            let sound = syllables.count == letters.count ? String(syllables[i]) : String(character)
                            units.append([sound, String(character), String(sound.prefix(1))])
                        }
                    } else {
                        units.append([run, String(run.prefix(1))])
                    }
                    start = end
                }
            }
            forms = units
            initials = units.compactMap { $0.last }.joined()
            pinyin = units.map { $0[0] }.joined()
        }

        func rank(_ query: String, key: String) -> Int? {
            if raw == query { return 0 }
            if raw.hasPrefix(query) { return 1 }
            guard !key.isEmpty else { return raw.contains(query) ? 5 : nil }
            if compact.hasPrefix(key) { return 1 }
            if words.contains(where: { $0.hasPrefix(key) }) || pinyin.hasPrefix(key) { return 2 }
            if initials.hasPrefix(key) { return 3 }
            if raw.contains(query) || compact.contains(key) { return 4 }
            if pinyin != compact && matchesMixed(key) { return 5 }
            return nil
        }

        // Track possible query offsets instead of generating every spelling combination.
        private func matchesMixed(_ key: String) -> Bool {
            var offsets = Set<String.Index>()
            for unit in forms {
                offsets.insert(key.startIndex)
                var next = Set<String.Index>()
                for offset in offsets {
                    let remaining = key[offset...]
                    for form in unit {
                        if form.hasPrefix(remaining) { return true }
                        if remaining.hasPrefix(form) { next.insert(key.index(offset, offsetBy: form.count)) }
                    }
                }
                offsets = next
            }
            return false
        }
    }

    private struct Entry {
        let app: AppInfo
        let name: Name
        let aliases: [Name]
        let bundle: String

        init(_ app: AppInfo) {
            self.app = app
            name = Name(app.name)
            let file = app.url.deletingPathExtension().lastPathComponent
            bundle = app.bundleID?.lowercased() ?? ""
            var alternatives = Set([file])
            if let chinese = AppSearchIndex.chineseAliases[bundle] { alternatives.insert(chinese) }
            alternatives.remove(app.name)
            aliases = alternatives.map(Name.init)
        }
    }

    // Some bundles expose English names even when Launch is set to Chinese.
    private static let chineseAliases = [
        "com.tencent.xinwechat": "微信", "com.apple.systempreferences": "系统设置",
        "com.apple.calculator": "计算器", "com.apple.notes": "备忘录",
        "com.apple.reminders": "提醒事项", "com.apple.ical": "日历",
        "com.apple.mobilemail": "邮件", "com.apple.mail": "邮件",
        "com.apple.addressbook": "通讯录", "com.apple.mobilesms": "信息",
        "com.apple.photos": "照片", "com.apple.music": "音乐",
        "com.apple.preview": "预览", "com.apple.terminal": "终端",
        "com.apple.activitymonitor": "活动监视器", "com.apple.diskutility": "磁盘工具",
        "com.apple.shortcuts": "快捷指令", "com.apple.safari": "Safari浏览器",
        "com.apple.maps": "地图", "com.apple.weather": "天气",
        "com.apple.textedit": "文本编辑", "com.apple.appstore": "应用商店"
    ]

    private var entries: [Entry] = []

    mutating func retainInstalled(_ apps: [String: AppInfo]) {
        entries.removeAll { apps[$0.app.id] != $0.app }
    }

    mutating func update(_ apps: [String: AppInfo]) {
        let old = Dictionary(uniqueKeysWithValues: entries.map { ($0.app.id, $0) })
        var next: [Entry] = []
        next.reserveCapacity(apps.count)
        for app in apps.values {
            guard !Task.isCancelled else { return }
            if let existing = old[app.id], existing.app == app { next.append(existing) }
            else { next.append(Entry(app)) }
        }
        entries = next.sorted {
            let order = $0.app.name.localizedStandardCompare($1.app.name)
            return order == .orderedSame ? $0.app.id < $1.app.id : order == .orderedAscending
        }
    }

    func results(_ text: String) -> [AppInfo] {
        let query = fold(text.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !query.isEmpty else { return [] }
        let key = query.filter { $0.isLetter || $0.isNumber }
        var ranks = Array(repeating: [AppInfo](), count: 7)
        for entry in entries {
            var rank = entry.name.rank(query, key: key)
            for alias in entry.aliases where (rank ?? 6) > 1 {
                if let score = alias.rank(query, key: key) { rank = min(rank ?? 6, max(1, score)) }
            }
            if let rank { ranks[rank].append(entry.app) }
            else if entry.bundle.contains(query) { ranks[6].append(entry.app) }
        }
        return ranks.flatMap { $0 }
    }
}

private func fold(_ string: String) -> String {
    string.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: nil).lowercased()
}

private extension Character {
    var isHan: Bool { unicodeScalars.first?.properties.isIdeographic == true }
}
