import Foundation
import Testing
@testable import Launchpad

private func searchApp(_ name: String, _ file: String? = nil) -> AppInfo {
    AppInfo(id: name, name: name, url: URL(fileURLWithPath: "/Applications/\(file ?? name).app"), bundleID: "test.unique")
}

@Test func pinyinAndMixedSearch() {
    var index = AppSearchIndex()
    let app = searchApp("微信 Mac", "WeChat")
    index.update([app.id: app])
    for term in ["微信", "weixin", "wx", "w x m", "wēixìn", "微xin", "w信Mac", "wxmac", "WECHAT", "xin m", "wei x Mac"] {
        #expect(index.results(term) == [app], "\(term)")
    }
    #expect(index.results("   ").isEmpty)
    #expect(index.results("bogus").isEmpty)
    index.update([:])
    #expect(index.results("wx").isEmpty)
}

@Test func searchRankingAndFallback() {
    let apps = ["Code", "Code Editor", "Visual Studio Code", "Xcode", "Tool"].map { searchApp($0) }
    var index = AppSearchIndex()
    index.update(Dictionary(uniqueKeysWithValues: apps.map { ($0.id, $0) }))
    #expect(index.results("Code") == Array(apps.prefix(4)))
    #expect(index.results("vsc") == [apps[2]])
    #expect(index.results("test.unique").count == apps.count)
}

@Test func localizedAliasWhenSystemIsEnglish() {
    let app = AppInfo(id: "calc", name: "Calculator", url: URL(fileURLWithPath: "/Calculator.app"),
                      bundleID: "com.apple.Calculator")
    var index = AppSearchIndex()
    index.update([app.id: app])
    for term in ["jsq", "计算器", "jisuanqi", "calc"] {
        #expect(index.results(term) == [app])
    }
}

@Test func searchIndexRefreshDropsRemovedAndRenamedApps() {
    let original = searchApp("微信")
    let renamed = AppInfo(id: original.id, name: "Mail", url: URL(fileURLWithPath: "/Mail.app"), bundleID: nil)
    var index = AppSearchIndex()
    index.update([original.id: original])
    index.retainInstalled([original.id: renamed])
    #expect(index.results("wx").isEmpty)
    index.update([renamed.id: renamed])
    #expect(index.results("mail") == [renamed])
    index.retainInstalled([:])
    #expect(index.results("mail").isEmpty)
}
