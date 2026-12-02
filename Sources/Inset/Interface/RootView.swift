import AppKit
import InsetCore
import SwiftUI

/// Size-dependent layout flags shared with every section.
struct LayoutInfo {
    var width: CGFloat = 600
    var height: CGFloat = 700
    /// Narrow: secondary controls move into overflow menus, labels hide.
    var compact = false
    /// Wide: room for optional sidebars and wider tabs.
    var roomy = false
    /// Focus mode: most chrome hidden.
    var focus = false
}

private struct LayoutInfoKey: EnvironmentKey { static let defaultValue = LayoutInfo() }
extension EnvironmentValues {
    var layout: LayoutInfo {
        get { self[LayoutInfoKey.self] }
        set { self[LayoutInfoKey.self] = newValue }
    }
}

struct RootView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var settings: SettingsStore
    @EnvironmentObject var browser: BrowserModel
    @EnvironmentObject var terminals: TerminalManager
    @EnvironmentObject var theme: ThemeManager
    @EnvironmentObject var power: PowerMonitor
    @State private var railRevealed = false
    @State private var focusRevealHover = false

    var body: some View {
        let t = theme.tokens
        GeometryReader { geo in
            let iface = settings.config.interface
            let autoFocus = iface.autoFocusMode && geo.size.width < CGFloat(iface.autoFocusWidth)
            let info = LayoutInfo(width: geo.size.width, height: geo.size.height,
                                  compact: geo.size.width < 470, roomy: geo.size.width > 820,
                                  focus: model.focusMode || autoFocus)
            ZStack {
                ambientLayer(t)
                    .ignoresSafeArea()
                mainLayout(info: info, t: t)
                overlays(info: info, t: t)
            }
            .environment(\.layout, info)
        }
        .overlay(resizeEdges)
        .environment(\.tokens, t)
        .environment(\.colorScheme, t.isDark ? .dark : .light)
        .tint(t.accent)
        .font(t.body)
        .tracking(t.tracking)
    }

    // MARK: Ambient

    private func ambientLayer(_ t: Tokens) -> some View {
        let perf = settings.config.performance.effective
        let visibleNewTab = model.section == .browser && (browser.selected?.showsNewTabPage ?? true)
        let terminalAmbient = model.section == .terminal && t.surface(.terminal).ambientVisibility > 0.05
        let wantsMotion = visibleNewTab || terminalAmbient || perf.animateBehindWebsites
        let fps = wantsMotion ? power.framesPerSecond(for: settings.config.performance) : 0
        return AmbientBackground(
            parameters: AmbientParameters(ambient: t.profile.ambient, material: t.profile.material, isDark: t.isDark),
            framesPerSecond: t.reduceMotion ? 0 : fps,
            isActive: model.panelState == .expanded,
            renderScale: CGFloat(perf.renderScale)
        )
    }

    // MARK: Layout

    @ViewBuilder
    private func mainLayout(info: LayoutInfo, t: Tokens) -> some View {
        let position = info.focus ? RailPosition.hidden : settings.config.interface.railPosition
        switch position {
        case .left:
            HStack(spacing: 0) { SectionRail(axis: .vertical); sections }
        case .right:
            HStack(spacing: 0) { sections; SectionRail(axis: .vertical) }
        case .top:
            VStack(spacing: 0) { SectionRail(axis: .horizontal); sections }
        case .bottom:
            VStack(spacing: 0) { sections; SectionRail(axis: .horizontal) }
        case .hover:
            ZStack(alignment: .leading) {
                sections
                hoverRail(t)
            }
        case .hidden:
            sections
        }
    }

    private var sections: some View {
        ZStack {
            BrowserView()
                .opacity(model.section == .browser ? 1 : 0)
                .allowsHitTesting(model.section == .browser)
                .accessibilityHidden(model.section != .browser)
            TerminalWorkspace()
                .opacity(model.section == .terminal ? 1 : 0)
                .allowsHitTesting(model.section == .terminal)
                .accessibilityHidden(model.section != .terminal)
        }
        // No animated opacity here: the web and terminal views are AppKit views,
        // and an interrupted fade could leave them partly transparent.
    }

    private func hoverRail(_ t: Tokens) -> some View {
        ZStack(alignment: .leading) {
            Color.clear.frame(width: 8).contentShape(Rectangle())
                .onHover { if $0 { withAnimation(t.quick) { railRevealed = true } } }
            if railRevealed {
                SectionRail(axis: .vertical)
                    .background(t.elevated.opacity(0.96))
                    .overlay(alignment: .trailing) { Rectangle().fill(t.hairline).frame(width: 0.5) }
                    .transition(.move(edge: .leading).combined(with: .opacity))
                    .onHover { if !$0 { withAnimation(t.quick) { railRevealed = false } } }
            }
        }
    }

    // MARK: Overlays

    @ViewBuilder
    private func overlays(info: LayoutInfo, t: Tokens) -> some View {
        if model.showPalette {
            Color.black.opacity(t.isDark ? 0.25 : 0.08)
                .contentShape(Rectangle())
                .onTapGesture { model.showPalette = false; model.focusActiveSection() }
                .transition(.opacity)
            CommandPalette()
                .padding(.top, max(info.height * 0.12, 40))
                .frame(maxHeight: .infinity, alignment: .top)
                .transition(.opacity.combined(with: .scale(scale: 0.98, anchor: .top)))
                .zIndex(20)
        }
        if let toast = model.toast {
            ToastView(message: toast)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, 18)
                .transition(.opacity.combined(with: .move(edge: .bottom)))
                .allowsHitTesting(false)
                .zIndex(30)
        }
        if let problem = model.hotKeyProblem, model.panelState == .expanded {
            NoticeBar(text: problem, action: ("Change", { model.openSettings(category: .shortcuts) }),
                      onClose: { model.hotKeyProblem = nil })
                .frame(maxHeight: .infinity, alignment: .bottom)
                .padding(10)
                .zIndex(25)
        }
        if info.focus {
            // A small, hover-revealed way out of focus mode.
            HStack {
                Spacer()
                IconButton(symbol: "arrow.down.right.and.arrow.up.left", help: "Exit Focus Mode", shortcut: .toggleFocusMode,
                           size: 22) {
                    withAnimation(t.snappy) {
                        if model.focusMode { model.focusMode = false } else {
                            settings.config.interface.autoFocusMode = false
                        }
                    }
                }
                .padding(6)
                .background(Circle().fill(t.elevated.opacity(0.9)))
                .opacity(focusRevealHover ? 1 : 0)
            }
            .frame(maxHeight: .infinity, alignment: .top)
            .padding(.top, 4)
            .padding(.trailing, 6)
            .onHover { focusRevealHover = $0 }
            .frame(height: 44)
            .frame(maxHeight: .infinity, alignment: .top)
            .animation(t.quick, value: focusRevealHover)
        }
    }

    private var resizeEdges: some View {
        let dock = settings.config.panel.dock
        return ZStack {
            HStack(spacing: 0) {
                if dock != .left { ResizeEdge(edge: .left).frame(width: 5) }
                Spacer()
                if dock != .right { ResizeEdge(edge: .right).frame(width: 5) }
            }
            .padding(.vertical, 24)
            VStack(spacing: 0) {
                if dock != .top { ResizeEdge(edge: .top).frame(height: 4).padding(.horizontal, 60) }
                Spacer()
                if dock != .bottom { ResizeEdge(edge: .bottom).frame(height: 5).padding(.horizontal, 24) }
            }
        }
    }
}

/// Inline notice with one action.
struct NoticeBar: View {
    @Environment(\.tokens) private var t
    let text: String
    var action: (String, () -> Void)?
    var onClose: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.circle").foregroundStyle(t.accent)
            Text(text).font(t.ui(11.5)).foregroundStyle(t.text).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            if let action { TextButton(title: action.0, action: action.1) }
            IconButton(symbol: "xmark", help: "Dismiss", size: 22, action: onClose)
        }
        .padding(10)
        .elevated(radius: 10)
    }
}

