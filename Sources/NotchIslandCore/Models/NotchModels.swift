import AppKit
import Foundation
import SwiftUI
import ServiceManagement

enum LocalizationCache {
    nonisolated(unsafe) static var useEnglish: Bool = UserDefaults.standard.bool(forKey: "NotchIsland.useEnglish")
}

public func localized(_ chinese: @autoclosure () -> String, _ english: @autoclosure () -> String) -> String {
    LocalizationCache.useEnglish ? english() : chinese()
}

public enum NotchState: String, Codable, Sendable {
    case closed
    case peeking
    case open
}

public enum NotchTab: String, CaseIterable, Identifiable, Codable, Sendable {
    case music
    case shelf
    case clipboard
    case memo

    public static let defaultOrder: [NotchTab] = [.music, .shelf, .clipboard, .memo]
    public static let defaultEnabled: Set<NotchTab> = [.music, .shelf, .clipboard]

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .music: return localized("音乐", "Music")
        case .shelf: return localized("暂存架", "Shelf")
        case .clipboard: return localized("剪贴板", "Clipboard")
        case .memo: return localized("备忘录", "Memo")
        }
    }

    public var compactTitle: String {
        switch self {
        case .music: return localized("音乐", "Music")
        case .shelf: return localized("暂存", "Shelf")
        case .clipboard: return localized("剪贴", "Clips")
        case .memo: return localized("备忘", "Memo")
        }
    }

    public var subtitle: String {
        switch self {
        case .music: return localized("实时播放控制、频谱与专辑封面", "Playback controls, spectrum & artwork")
        case .shelf: return localized("拖放暂存文件、图片与文本片段", "Hold dragged files, images & snippets")
        case .clipboard: return localized("自动记录剪贴板历史、搜索与置顶", "Clipboard history with search & pins")
        case .memo: return localized("随手记录与编辑快捷备忘事项", "Quick notes and inline editing")
        }
    }

    public var systemImage: String {
        switch self {
        case .music: return "waveform"
        case .shelf: return "tray.and.arrow.down.fill"
        case .clipboard: return "doc.on.clipboard.fill"
        case .memo: return "note.text"
        }
    }
}

public enum IslandVisualTheme: String, CaseIterable, Identifiable, Codable, Sendable {
    case obsidian
    case ambientGlow
    case liquidGlass

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .obsidian: return localized("纯净曜石黑", "Obsidian")
        case .ambientGlow: return localized("专辑流光", "Album Glow")
        case .liquidGlass: return localized("液态微光边框", "Liquid Glass")
        }
    }
}

public enum NonNotchStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    case attached
    case floatingPill

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .attached: return localized("贴顶刘海", "Attached")
        case .floatingPill: return localized("悬浮灵动胶囊", "Floating Pill")
        }
    }
}

public struct MediaSourceOption: Identifiable, Hashable, Sendable {
    public let bundleIdentifier: String
    public let chineseName: String
    public let englishName: String
    public let alwaysShow: Bool

    public var id: String { bundleIdentifier.lowercased() }

    public init(bundleIdentifier: String, chineseName: String, englishName: String, alwaysShow: Bool = false) {
        self.bundleIdentifier = bundleIdentifier
        self.chineseName = chineseName
        self.englishName = englishName
        self.alwaysShow = alwaysShow
    }

    public var fallbackDisplayName: String {
        localized(chineseName, englishName)
    }

    public static let knownSources: [MediaSourceOption] = [
        MediaSourceOption(bundleIdentifier: "com.apple.Music", chineseName: "Apple Music", englishName: "Apple Music", alwaysShow: true),
        MediaSourceOption(bundleIdentifier: "com.spotify.client", chineseName: "Spotify", englishName: "Spotify", alwaysShow: true),
        MediaSourceOption(bundleIdentifier: "com.netease.163music", chineseName: "网易云音乐", englishName: "NetEase Cloud Music", alwaysShow: true),
        MediaSourceOption(bundleIdentifier: "com.tencent.QQMusicMac", chineseName: "QQ 音乐", englishName: "QQ Music", alwaysShow: true),
        MediaSourceOption(bundleIdentifier: "com.luna.music", chineseName: "汽水音乐", englishName: "Soda Music"),
        MediaSourceOption(bundleIdentifier: "com.kugou.mac", chineseName: "酷狗音乐", englishName: "KuGou Music"),
        MediaSourceOption(bundleIdentifier: "com.apple.Safari", chineseName: "Safari 浏览器", englishName: "Safari"),
        MediaSourceOption(bundleIdentifier: "com.google.Chrome", chineseName: "Google Chrome", englishName: "Google Chrome"),
        MediaSourceOption(bundleIdentifier: "com.microsoft.edgemac", chineseName: "Microsoft Edge", englishName: "Microsoft Edge"),
        MediaSourceOption(bundleIdentifier: "company.thebrowser.Browser", chineseName: "Arc 浏览器", englishName: "Arc"),
        MediaSourceOption(bundleIdentifier: "org.mozilla.firefox", chineseName: "Firefox", englishName: "Firefox")
    ]
}

public struct NotchGeometry: Equatable, Sendable {
    public static let closedTopCornerRadius: CGFloat = 6
    public static let closedBottomCornerRadius: CGFloat = 12
    public static let openTopCornerRadius: CGFloat = 18
    public static let openBottomCornerRadius: CGFloat = 24

    public let screenFrame: CGRect
    public let hasHardwareNotch: Bool
    /// 真实物理摄像头黑色刘海硬件宽高（无刘海屏为 .zero）
    public let hardwareNotchSize: CGSize
    /// 空闲收起态岛体形状外框尺寸（已计入左右 closedTopCornerRadius 外耳弧）
    public let closedSize: CGSize
    public let menuBarHeight: CGFloat
    public let openSize: CGSize
    public let shadowPadding: CGFloat

    public init(
        screenFrame: CGRect,
        hasHardwareNotch: Bool,
        hardwareNotchSize: CGSize? = nil,
        closedSize: CGSize,
        menuBarHeight: CGFloat,
        openWidth: CGFloat = 640,
        openContentHeight: CGFloat = 154,
        shadowPadding: CGFloat = 24
    ) {
        self.screenFrame = screenFrame
        self.hasHardwareNotch = hasHardwareNotch
        if let hardwareNotchSize {
            self.hardwareNotchSize = hardwareNotchSize
        } else if hasHardwareNotch {
            self.hardwareNotchSize = CGSize(
                width: max(150, closedSize.width - Self.closedTopCornerRadius * 2),
                height: closedSize.height
            )
        } else {
            self.hardwareNotchSize = .zero
        }
        self.closedSize = closedSize
        self.menuBarHeight = menuBarHeight
        let topBarH = max(32, closedSize.height)
        self.openSize = CGSize(width: openWidth, height: topBarH + openContentHeight)
        self.shadowPadding = shadowPadding
    }

    /// 展开态顶栏高度（严格覆盖物理刘海垂直高度）
    public var topBarHeight: CGFloat {
        max(32, closedSize.height)
    }

    /// 收起态正中央精确物理刘海宽度（零额外冗余黑边，使左右封面/频谱紧贴物理刘海边缘）
    public var compactCenterCutoutWidth: CGFloat {
        guard hasHardwareNotch else { return 14 }
        return hardwareNotchSize.width
    }

    /// 展开态顶栏正中央硬件刘海安全禁区宽度（绝不可放置任何文字或按钮）
    public var centerNotchCutoutWidth: CGFloat {
        guard hasHardwareNotch else { return 20 }
        return max(180, hardwareNotchSize.width + 8)
    }

    /// 展开态扣除左右外耳弧后的实心黑底腔体净宽
    public var expandedInnerBodyWidth: CGFloat {
        max(320, openSize.width - Self.openTopCornerRadius * 2)
    }

    /// 展开态顶栏左右两翼各自安全可用宽度（严格对称，完全避开中央物理刘海）
    public var expandedWingWidth: CGFloat {
        max(150, (expandedInnerBodyWidth - centerNotchCutoutWidth) / 2.0)
    }

    public var windowSize: CGSize {
        CGSize(
            width: max(openSize.width, closedSize.width) + shadowPadding * 2,
            height: max(openSize.height, closedSize.height) + shadowPadding
        )
    }

    public static let fallback = NotchGeometry(
        screenFrame: CGRect(x: 0, y: 0, width: 1470, height: 956),
        hasHardwareNotch: true,
        hardwareNotchSize: CGSize(width: 179, height: 32),
        closedSize: CGSize(width: 193, height: 32),
        menuBarHeight: 33
    )
}

@MainActor
public final class AppSettings: ObservableObject {
    public static let shared = AppSettings()
    public static let maxEnabledTabs = 3

    private let defaults: UserDefaults

    private enum Keys {
        static let visualTheme = "NotchIsland.visualTheme"
        static let nonNotchStyle = "NotchIsland.nonNotchStyle"
        static let openOnHover = "NotchIsland.openOnHover.v2"
        static let hoverDelay = "NotchIsland.hoverDelay"
        static let topScreenCornersEnabled = "NotchIsland.topScreenCornersEnabled"
        static let topScreenCornerRadius = "NotchIsland.topScreenCornerRadius"
        static let hideInFullscreen = "NotchIsland.hideInFullscreen"
        static let sneakPeekOnTrackChange = "NotchIsland.sneakPeekOnTrackChange"
        static let coloredSpectrum = "NotchIsland.coloredSpectrum"
        static let artworkTinting = "NotchIsland.artworkTinting"
        static let expandedShadowEnabled = "NotchIsland.expandedShadowEnabled"
        static let autoOpenShelfOnDrag = "NotchIsland.autoOpenShelfOnDrag"
        static let clipboardMaxItems = "NotchIsland.clipboardMaxItems"
        static let clipboardPrivacyFilter = "NotchIsland.clipboardPrivacyFilter"
        static let showMenuBarIcon = "NotchIsland.showMenuBarIcon"
        static let preferredDisplayUUID = "NotchIsland.preferredDisplayUUID"
        static let tabOrder = "NotchIsland.tabOrder"
        static let enabledTabs = "NotchIsland.enabledTabs"
        static let disabledMediaBundleIDs = "NotchIsland.disabledMediaBundleIDs"
        static let observedMediaBundleIDs = "NotchIsland.observedMediaBundleIDs"
    }

    @Published public var visualTheme: IslandVisualTheme {
        didSet { defaults.set(visualTheme.rawValue, forKey: Keys.visualTheme) }
    }

    @Published public var nonNotchStyle: NonNotchStyle {
        didSet { defaults.set(nonNotchStyle.rawValue, forKey: Keys.nonNotchStyle) }
    }

    @Published public var openOnHover: Bool {
        didSet { defaults.set(openOnHover, forKey: Keys.openOnHover) }
    }

    @Published public var hoverDelay: Double {
        didSet { defaults.set(hoverDelay, forKey: Keys.hoverDelay) }
    }

    @Published public var topScreenCornersEnabled: Bool {
        didSet { defaults.set(topScreenCornersEnabled, forKey: Keys.topScreenCornersEnabled) }
    }

    @Published public var topScreenCornerRadius: Double {
        didSet { defaults.set(topScreenCornerRadius, forKey: Keys.topScreenCornerRadius) }
    }

    @Published public var hideInFullscreen: Bool {
        didSet { defaults.set(hideInFullscreen, forKey: Keys.hideInFullscreen) }
    }

    @Published public var sneakPeekOnTrackChange: Bool {
        didSet { defaults.set(sneakPeekOnTrackChange, forKey: Keys.sneakPeekOnTrackChange) }
    }

    @Published public var coloredSpectrum: Bool {
        didSet { defaults.set(coloredSpectrum, forKey: Keys.coloredSpectrum) }
    }

    @Published public var useEnglish: Bool {
        didSet {
            if defaults === UserDefaults.standard {
                LocalizationCache.useEnglish = useEnglish
            }
            defaults.set(useEnglish, forKey: "NotchIsland.useEnglish")
        }
    }

    @Published public var artworkTinting: Bool {
        didSet { defaults.set(artworkTinting, forKey: Keys.artworkTinting) }
    }
    @Published public var expandedShadowEnabled: Bool {
        didSet { defaults.set(expandedShadowEnabled, forKey: Keys.expandedShadowEnabled) }
    }

    @Published public var autoOpenShelfOnDrag: Bool {
        didSet { defaults.set(autoOpenShelfOnDrag, forKey: Keys.autoOpenShelfOnDrag) }
    }

    @Published public var clipboardMaxItems: Int {
        didSet { defaults.set(max(10, min(500, clipboardMaxItems)), forKey: Keys.clipboardMaxItems) }
    }

    @Published public var clipboardPrivacyFilter: Bool {
        didSet { defaults.set(clipboardPrivacyFilter, forKey: Keys.clipboardPrivacyFilter) }
    }

    // MenuBarExtra echoes visibility during scene updates. Filter before
    // @Published sends objectWillChange, which would trigger another update.
    @Published private var menuBarVisible: Bool
    public var showMenuBarIcon: Bool {
        get { menuBarVisible }
        set {
            guard newValue != menuBarVisible else { return }
            menuBarVisible = newValue
            defaults.set(newValue, forKey: Keys.showMenuBarIcon)
        }
    }

    @Published public private(set) var launchAtLogin: Bool
    @Published public private(set) var loginMessage: String?

    @Published public var preferredDisplayUUID: String {
        didSet { defaults.set(preferredDisplayUUID, forKey: Keys.preferredDisplayUUID) }
    }

    @Published public private(set) var tabOrder: [NotchTab]
    @Published public private(set) var enabledTabs: Set<NotchTab>
    @Published public private(set) var disabledMediaBundleIDs: Set<String>
    @Published public private(set) var observedMediaBundleIDs: [String]

    /// 按用户自定义顺序排列且已启用的刘海功能列表（始终保持 1...maxEnabledTabs 个）
    public var visibleTabs: [NotchTab] {
        tabOrder.filter { enabledTabs.contains($0) }
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        if let rawTheme = defaults.string(forKey: Keys.visualTheme),
           let theme = IslandVisualTheme(rawValue: rawTheme) {
            self.visualTheme = theme
        } else {
            self.visualTheme = .ambientGlow
        }

        if let rawStyle = defaults.string(forKey: Keys.nonNotchStyle),
           let style = NonNotchStyle(rawValue: rawStyle) {
            self.nonNotchStyle = style
        } else {
            self.nonNotchStyle = .attached
        }

        self.openOnHover = defaults.object(forKey: Keys.openOnHover) as? Bool ?? false
        self.hoverDelay = defaults.object(forKey: Keys.hoverDelay) as? Double ?? 0.15
        self.topScreenCornersEnabled = defaults.object(forKey: Keys.topScreenCornersEnabled) as? Bool ?? true
        self.topScreenCornerRadius = defaults.object(forKey: Keys.topScreenCornerRadius) as? Double ?? 12.0
        self.hideInFullscreen = defaults.object(forKey: Keys.hideInFullscreen) as? Bool ?? true
        self.sneakPeekOnTrackChange = defaults.object(forKey: Keys.sneakPeekOnTrackChange) as? Bool ?? true
        self.coloredSpectrum = defaults.object(forKey: Keys.coloredSpectrum) as? Bool ?? true
        self.useEnglish = defaults.bool(forKey: "NotchIsland.useEnglish")
        self.artworkTinting = defaults.object(forKey: Keys.artworkTinting) as? Bool ?? true
        self.expandedShadowEnabled = defaults.object(forKey: Keys.expandedShadowEnabled) as? Bool ?? true
        self.autoOpenShelfOnDrag = defaults.object(forKey: Keys.autoOpenShelfOnDrag) as? Bool ?? true
        self.clipboardMaxItems = defaults.object(forKey: Keys.clipboardMaxItems) as? Int ?? 100
        self.clipboardPrivacyFilter = defaults.object(forKey: Keys.clipboardPrivacyFilter) as? Bool ?? true
        self.menuBarVisible = defaults.object(forKey: Keys.showMenuBarIcon) as? Bool ?? true
        self.launchAtLogin = SMAppService.mainApp.status == .enabled
        self.preferredDisplayUUID = defaults.string(forKey: Keys.preferredDisplayUUID) ?? ""

        let savedOrderRaw = defaults.stringArray(forKey: Keys.tabOrder) ?? []
        let normalizedOrder = Self.normalizedTabOrder(savedOrderRaw.compactMap(NotchTab.init(rawValue:)))
        self.tabOrder = normalizedOrder

        if let savedEnabledRaw = defaults.stringArray(forKey: Keys.enabledTabs) {
            let decoded = savedEnabledRaw.compactMap(NotchTab.init(rawValue:))
            self.enabledTabs = Self.normalizedEnabledTabs(decoded, order: normalizedOrder)
        } else {
            self.enabledTabs = NotchTab.defaultEnabled
        }

        let savedDisabled = defaults.stringArray(forKey: Keys.disabledMediaBundleIDs) ?? []
        self.disabledMediaBundleIDs = Set(savedDisabled.map { $0.lowercased() })
        self.observedMediaBundleIDs = defaults.stringArray(forKey: Keys.observedMediaBundleIDs) ?? []
    }

    public func isTabEnabled(_ tab: NotchTab) -> Bool {
        enabledTabs.contains(tab)
    }

    public func canToggleTab(_ tab: NotchTab, to enabled: Bool) -> Bool {
        if enabled {
            return enabledTabs.contains(tab) || enabledTabs.count < Self.maxEnabledTabs
        } else {
            return !enabledTabs.contains(tab) || enabledTabs.count > 1
        }
    }

    @discardableResult
    public func setTab(_ tab: NotchTab, enabled: Bool) -> Bool {
        if enabled {
            guard !enabledTabs.contains(tab) else { return true }
            guard enabledTabs.count < Self.maxEnabledTabs else { return false }
            enabledTabs.insert(tab)
        } else {
            guard enabledTabs.contains(tab) else { return true }
            guard enabledTabs.count > 1 else { return false }
            enabledTabs.remove(tab)
        }
        persistTabConfiguration()
        return true
    }

    public func moveTabs(fromOffsets source: IndexSet, toOffset destination: Int) {
        var updated = tabOrder
        updated.move(fromOffsets: source, toOffset: destination)
        let normalized = Self.normalizedTabOrder(updated)
        guard normalized != tabOrder else { return }
        tabOrder = normalized
        persistTabConfiguration()
    }

    public func moveTab(_ dragged: NotchTab, to target: NotchTab) {
        guard dragged != target,
              let fromIndex = tabOrder.firstIndex(of: dragged),
              let toIndex = tabOrder.firstIndex(of: target) else { return }
        var updated = tabOrder
        let item = updated.remove(at: fromIndex)
        updated.insert(item, at: toIndex)
        guard updated != tabOrder else { return }
        tabOrder = updated
        persistTabConfiguration()
    }

    public func resetTabConfiguration() {
        tabOrder = NotchTab.defaultOrder
        enabledTabs = NotchTab.defaultEnabled
        persistTabConfiguration()
    }

    // MARK: - 媒体播放软件白名单过滤

    public func isMediaAppEnabled(_ bundleIdentifier: String) -> Bool {
        let normalized = bundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else { return true }
        return !disabledMediaBundleIDs.contains(normalized)
    }

    public func setMediaApp(_ bundleIdentifier: String, enabled: Bool) {
        let normalized = bundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else { return }
        if enabled {
            guard disabledMediaBundleIDs.contains(normalized) else { return }
            disabledMediaBundleIDs.remove(normalized)
        } else {
            guard !disabledMediaBundleIDs.contains(normalized) else { return }
            disabledMediaBundleIDs.insert(normalized)
        }
        defaults.set(Array(disabledMediaBundleIDs).sorted(), forKey: Keys.disabledMediaBundleIDs)
    }

    public func registerObservedMediaApp(_ bundleIdentifier: String) {
        let trimmed = bundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let lower = trimmed.lowercased()
        if observedMediaBundleIDs.contains(where: { $0.lowercased() == lower }) {
            return
        }
        observedMediaBundleIDs.append(trimmed)
        defaults.set(observedMediaBundleIDs, forKey: Keys.observedMediaBundleIDs)
    }

    public func resetMediaSources() {
        guard !disabledMediaBundleIDs.isEmpty else { return }
        disabledMediaBundleIDs.removeAll()
        defaults.set([], forKey: Keys.disabledMediaBundleIDs)
    }

    public struct ResolvedAppInfo {
        public let url: URL?
        public let displayName: String?
        public let icon: NSImage?
    }

    private static var appInfoCache: [String: ResolvedAppInfo] = [:]

    public static func resolvedAppInfo(for bundleIdentifier: String) -> ResolvedAppInfo {
        let key = bundleIdentifier.lowercased()
        if let cached = appInfoCache[key] {
            return cached
        }
        guard !bundleIdentifier.isEmpty,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) else {
            let empty = ResolvedAppInfo(url: nil, displayName: nil, icon: nil)
            appInfoCache[key] = empty
            return empty
        }
        let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        let info = ResolvedAppInfo(url: url, displayName: name, icon: icon)
        appInfoCache[key] = info
        return info
    }

    public var availableMediaSources: [MediaSourceOption] {
        var result: [MediaSourceOption] = []
        var seen = Set<String>()

        for source in MediaSourceOption.knownSources {
            let key = source.bundleIdentifier.lowercased()
            let installed = Self.resolvedAppInfo(for: source.bundleIdentifier).url != nil
            let observed = observedMediaBundleIDs.contains(where: { $0.lowercased() == key })
            let disabled = disabledMediaBundleIDs.contains(key)
            if source.alwaysShow || installed || observed || disabled {
                if seen.insert(key).inserted {
                    result.append(source)
                }
            }
        }

        for bid in observedMediaBundleIDs {
            let key = bid.lowercased()
            guard seen.insert(key).inserted else { continue }
            let displayName = Self.resolvedAppInfo(for: bid).displayName ?? bid
            result.append(MediaSourceOption(bundleIdentifier: bid, chineseName: displayName, englishName: displayName))
        }

        return result
    }

    public static func resolveAppDisplayName(for bundleIdentifier: String) -> String? {
        resolvedAppInfo(for: bundleIdentifier).displayName
    }

    private func persistTabConfiguration() {
        defaults.set(tabOrder.map(\.rawValue), forKey: Keys.tabOrder)
        let orderedEnabled = tabOrder.filter { enabledTabs.contains($0) }.map(\.rawValue)
        defaults.set(orderedEnabled, forKey: Keys.enabledTabs)
    }

    private static func normalizedTabOrder(_ input: [NotchTab]) -> [NotchTab] {
        var result: [NotchTab] = []
        for tab in input where !result.contains(tab) {
            result.append(tab)
        }
        for tab in NotchTab.defaultOrder where !result.contains(tab) {
            result.append(tab)
        }
        return result
    }

    private static func normalizedEnabledTabs(_ input: [NotchTab], order: [NotchTab]) -> Set<NotchTab> {
        var ordered: [NotchTab] = []
        let inputSet = Set(input)
        for tab in order where inputSet.contains(tab) {
            if ordered.count < maxEnabledTabs {
                ordered.append(tab)
            }
        }
        if ordered.isEmpty, let first = order.first {
            ordered.append(first)
        }
        return Set(ordered)
    }

    public func refreshLoginStatus() {
        let status = SMAppService.mainApp.status
        let enabled = status == .enabled
        if launchAtLogin != enabled { launchAtLogin = enabled }
        if status == .requiresApproval {
            loginMessage = localized("请在系统设置的登录项中允许 NotchIsland", "Allow NotchIsland in System Settings → Login Items")
        } else if enabled { loginMessage = nil }
    }

    public func setLaunchAtLogin(_ enabled: Bool) {
        loginMessage = nil
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch {
            loginMessage = localized("无法更新登录项，请检查系统设置", "Couldn’t update login items. Check System Settings.")
        }
        refreshLoginStatus()
    }
}
