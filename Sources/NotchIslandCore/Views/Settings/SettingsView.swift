import AppKit
import SwiftUI

public struct SettingsView: View {
    @ObservedObject public var settings: AppSettings
    @ObservedObject public var clipboardManager: ClipboardManager
    @ObservedObject public var shelfManager: FileShelfManager
    @ObservedObject public var memoManager: MemoManager

    public init(
        settings: AppSettings = .shared,
        clipboardManager: ClipboardManager = .shared,
        shelfManager: FileShelfManager = .shared,
        memoManager: MemoManager = .shared
    ) {
        self.settings = settings
        self.clipboardManager = clipboardManager
        self.shelfManager = shelfManager
        self.memoManager = memoManager
    }

    public var body: some View {
        VStack(spacing: 0) {
            TabView {
                modulesTab
                    .tabItem {
                        Label(localized("功能模块", "Modules"), systemImage: "square.grid.2x2")
                    }

                appearanceTab
                    .tabItem {
                        Label(localized("视觉美化", "Appearance"), systemImage: "sparkles")
                    }

                musicTab
                    .tabItem {
                        Label(localized("音乐灵动岛", "Music"), systemImage: "music.note")
                    }

                productivityTab
                    .tabItem {
                        Label(localized("工具数据", "Data"), systemImage: "tray.full.fill")
                    }

                generalTab
                    .tabItem {
                        Label(localized("通用", "General"), systemImage: "gearshape")
                    }
            }
            .padding(.top, 8)

            Divider()

            HStack {
                Text(localized("NotchIsland 灵动岛", "NotchIsland"))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Spacer()

                Button(role: .destructive) {
                    NSApplication.shared.terminate(nil)
                } label: {
                    Label(localized("退出 NotchIsland", "Quit NotchIsland"), systemImage: "power")
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
        }
        .frame(width: 520, height: 450)
    }

    private var modulesTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(localized("刘海功能与显示顺序", "Notch Modules & Order"))
                        .font(.headline)
                    Text(localized("勾选要显示在刘海中的功能（最多 3 个），上下拖动条目可调整顺序；也可直接在刘海顶部拖动标签排序。", "Enable up to 3 modules to fit in the notch. Drag rows to reorder, or drag tabs directly in the notch."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 10)

                Text(localized("已启用 \(settings.enabledTabs.count)/\(AppSettings.maxEnabledTabs)", "\(settings.enabledTabs.count)/\(AppSettings.maxEnabledTabs) enabled"))
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(settings.enabledTabs.count >= AppSettings.maxEnabledTabs ? Color.orange : Color.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.primary.opacity(0.08)))
            }
            .padding(.horizontal, 18)
            .padding(.top, 10)

            List {
                ForEach(settings.tabOrder) { tab in
                    moduleRow(for: tab)
                }
                .onMove { source, destination in
                    settings.moveTabs(fromOffsets: source, toOffset: destination)
                }
            }
            .listStyle(.inset(alternatesRowBackgrounds: false))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
            )
            .padding(.horizontal, 18)

            HStack {
                if settings.enabledTabs.count >= AppSettings.maxEnabledTabs {
                    Label(
                        localized("已达上限（3 个），取消勾选任一项后即可启用其他功能", "Limit reached (3). Uncheck one to enable another."),
                        systemImage: "info.circle"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                } else {
                    Text(localized("提示：至少保留 1 个启用功能", "At least 1 module must stay enabled."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button(localized("恢复默认", "Reset Default")) {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        settings.resetTabConfiguration()
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 10)
        }
    }

    private func moduleRow(for tab: NotchTab) -> some View {
        let isEnabled = settings.isTabEnabled(tab)
        let visibleIndex = settings.visibleTabs.firstIndex(of: tab)
        let canToggle = settings.canToggleTab(tab, to: !isEnabled)

        return HStack(spacing: 10) {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.tertiary)
                .help(localized("拖动调整顺序", "Drag to reorder"))

            Image(systemName: tab.systemImage)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(isEnabled ? Color.accentColor : Color.secondary)
                .frame(width: 26, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isEnabled ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.06))
                )

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(tab.title)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(isEnabled ? .primary : .secondary)

                    if let visibleIndex {
                        Text("#\(visibleIndex + 1)")
                            .font(.system(size: 10, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Color.primary.opacity(0.07)))
                    }
                }

                Text(tab.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Toggle("", isOn: Binding(
                get: { settings.isTabEnabled(tab) },
                set: { newValue in
                    _ = settings.setTab(tab, enabled: newValue)
                }
            ))
            .toggleStyle(.checkbox)
            .labelsHidden()
            .disabled(!canToggle)
        }
        .padding(.vertical, 4)
        .opacity(isEnabled || canToggle ? 1.0 : 0.55)
    }

    private var appearanceTab: some View {
        Form {
            Picker(localized("灵动岛外观主题", "Theme"), selection: $settings.visualTheme) {
                ForEach(IslandVisualTheme.allCases) { theme in
                    Text(theme.displayName).tag(theme)
                }
            }

            Picker(localized("无刘海屏幕形态", "Displays without a notch"), selection: $settings.nonNotchStyle) {
                ForEach(NonNotchStyle.allCases) { style in
                    Text(style.displayName).tag(style)
                }
            }

            Toggle(localized("展开时显示底部阴影", "Show shadow when expanded"), isOn: $settings.expandedShadowEnabled)

            Toggle(localized("屏幕顶部左右圆角美化", "Round the top screen corners"), isOn: $settings.topScreenCornersEnabled)

            if settings.topScreenCornersEnabled {
                HStack {
                    Text(localized("顶部屏幕圆角半径", "Corner radius"))
                    Slider(value: $settings.topScreenCornerRadius, in: 6...24, step: 1)
                    Text("\(Int(settings.topScreenCornerRadius)) pt")
                        .monospacedDigit()
                        .frame(width: 44, alignment: .trailing)
                }
            }

            Toggle(localized("全屏应用（看视频/游戏）时自动隐藏", "Hide in full screen"), isOn: $settings.hideInFullscreen)
        }
        .formStyle(.grouped)
    }

    private var musicTab: some View {
        Form {
            Section(localized("显示与动效", "Display & Motion")) {
                Toggle(localized("切歌时顶部平滑微提示 (Sneak Peek)", "Show a preview when the track changes"), isOn: $settings.sneakPeekOnTrackChange)
                Toggle(localized("频谱条跟随封面主题色", "Match spectrum to artwork"), isOn: $settings.coloredSpectrum)
                Toggle(localized("标题与进度条融合封面主色调", "Tint title and progress bar with artwork colors"), isOn: $settings.artworkTinting)
            }

            Section {
                ForEach(settings.availableMediaSources) { source in
                    mediaSourceRow(for: source)
                }
            } header: {
                HStack {
                    Text(localized("允许加载的播放软件", "Allowed Media Apps"))
                    Spacer()
                    if !settings.disabledMediaBundleIDs.isEmpty {
                        Button(localized("全部启用", "Enable All")) {
                            settings.resetMediaSources()
                        }
                        .buttonStyle(.link)
                        .font(.caption)
                    }
                }
            } footer: {
                Text(localized("取消勾选后，该软件的播放信息将不会加载到灵动岛（如网易云音乐）。其他使用过的播放器也会在播放后自动出现在列表中。", "Unchecked apps won't be loaded into the notch (e.g. NetEase Cloud Music). Other players will appear here automatically once detected."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func mediaSourceRow(for source: MediaSourceOption) -> some View {
        let info = AppSettings.resolvedAppInfo(for: source.bundleIdentifier)
        let displayName = info.displayName ?? source.fallbackDisplayName
        let isEnabled = settings.isMediaAppEnabled(source.bundleIdentifier)

        return HStack(spacing: 10) {
            if let icon = info.icon {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 20, height: 20)
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 20, height: 20)
                    .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.primary.opacity(0.08)))
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(displayName)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(isEnabled ? .primary : .secondary)
                if info.url == nil {
                    Text(localized("未在本机检测到", "Not installed"))
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }
            }

            Spacer()

            Toggle("", isOn: Binding(
                get: { settings.isMediaAppEnabled(source.bundleIdentifier) },
                set: { newValue in
                    settings.setMediaApp(source.bundleIdentifier, enabled: newValue)
                }
            ))
            .toggleStyle(.checkbox)
            .labelsHidden()
        }
        .padding(.vertical, 1)
    }

    private var productivityTab: some View {
        Form {
            Toggle(localized("拖着文件靠近刘海时自动展开暂存架", "Open the shelf when dragging near the notch"), isOn: $settings.autoOpenShelfOnDrag)

            HStack {
                Text(localized("剪贴板历史最大保留条数", "Clipboard history limit"))
                Spacer()
                Stepper(localized("\(settings.clipboardMaxItems) 条", "\(settings.clipboardMaxItems) items"), value: $settings.clipboardMaxItems, in: 20...300, step: 20)
            }

            Toggle(localized("过滤密码管理器等隐私剪贴内容", "Skip sensitive clipboard items"), isOn: $settings.clipboardPrivacyFilter)

            Section(localized("数据清理", "History")) {
                HStack {
                    Text(localized("暂存 \(shelfManager.items.count) 项 · 剪贴板 \(clipboardManager.items.count) 条 · 备忘 \(memoManager.items.count) 条", "Shelf: \(shelfManager.items.count) · Clipboard: \(clipboardManager.items.count) · Memos: \(memoManager.items.count)"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                HStack {
                    Button(localized("清空未置顶剪贴板", "Clear Unpinned Clipboard")) {
                        clipboardManager.clearUnpinned()
                    }
                    Button(localized("清空未置顶备忘录", "Clear Unpinned Memos")) {
                        memoManager.clearUnpinned()
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var generalTab: some View {
        Form {
            Picker(localized("界面语言", "Language"), selection: $settings.useEnglish) {
                Text("简体中文").tag(false)
                Text("English").tag(true)
            }
            .pickerStyle(.segmented)

            Toggle(localized("鼠标悬停刘海自动展开", "Expand on hover"), isOn: $settings.openOnHover)

            if settings.openOnHover {
                HStack {
                    Text(localized("悬停展开延迟", "Hover delay"))
                    Slider(value: $settings.hoverDelay, in: 0.05...0.6, step: 0.05)
                    Text(String(format: "%.2fs", settings.hoverDelay))
                        .monospacedDigit()
                        .frame(width: 46, alignment: .trailing)
                }
            }

            Toggle(localized("在顶部菜单栏显示控制图标", "Show menu bar icon"), isOn: $settings.showMenuBarIcon)
            Toggle(localized("开机自动启动", "Open at login"), isOn: Binding(
                get: { settings.launchAtLogin }, set: { settings.setLaunchAtLogin($0) }
            ))
            .onAppear { settings.refreshLoginStatus() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                settings.refreshLoginStatus()
            }
            if let message = settings.loginMessage { Text(message).font(.caption).foregroundStyle(.orange) }
        }
        .formStyle(.grouped)
    }
}
