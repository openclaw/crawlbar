import AppKit
import CrawlBarCore
import SwiftUI

@MainActor
struct CrawlBarStatusMenuActionSelectors {
    let showSettings: Selector
    let showSettingsForApp: Selector
    let refreshAll: Selector
    let openLogs: Selector
    let quit: Selector
}

@MainActor
struct CrawlBarStatusMenuBuilder {
    func rebuildMenu(
        _ menu: NSMenu,
        model: CrawlBarMenuModel,
        target: AnyObject,
        selectors: CrawlBarStatusMenuActionSelectors,
        openSettings: @escaping (CrawlAppID?) -> Void)
    {
        let myInstallations = model.myMenuInstallations
        let suggestedInstallations = model.suggestedMenuInstallations

        menu.autoenablesItems = false
        menu.removeAllItems()

        menu.addItem(self.viewItem(for: CrawlBarMenuHeaderView(
            installations: myInstallations,
            statuses: model.statuses,
            isRefreshing: model.isRefreshing,
            refreshFrequency: model.refreshFrequency,
            suggestedCount: suggestedInstallations.count), enabled: false))

        func addCrawler(_ installation: CrawlAppInstallation, content: some View) {
            let item = self.viewItem(for: content, enabled: true)
            item.title = CrawlBarCrawlerTitle.text(for: installation.id, manifest: installation.manifest)
            item.representedObject = installation.id
            item.target = target
            item.action = selectors.showSettingsForApp
            menu.addItem(item)
        }

        for installation in myInstallations {
            menu.addItem(self.viewItem(for: CrawlBarMenuSeparatorRowView(), enabled: false))
            addCrawler(installation, content: CrawlBarMenuCardView(
                installation: installation,
                status: model.statuses[installation.id],
                onOpen: { openSettings(installation.id) }))
        }
        if !suggestedInstallations.isEmpty {
            if !myInstallations.isEmpty {
                menu.addItem(self.viewItem(for: CrawlBarMenuSeparatorRowView(), enabled: false))
            }
            menu.addItem(self.viewItem(for: CrawlBarMenuSectionHeaderView(title: "Suggested"), enabled: false))
            for installation in suggestedInstallations {
                addCrawler(installation, content: CrawlBarMenuSuggestionView(
                    installation: installation,
                    onOpen: { openSettings(installation.id) }))
            }
        }

        menu.addItem(.separator())
        if model.moreCrawlerCount > 0 {
            menu.addItem(self.actionItem(
                title: "More Crawlers in Settings...",
                action: selectors.showSettings,
                target: target,
                systemImage: "square.grid.2x2"))
            menu.addItem(.separator())
        }

        let refreshTitle = model.isRefreshing ? "Refreshing..." : "Refresh All"
        let refreshItem = self.actionItem(
            title: refreshTitle,
            action: selectors.refreshAll,
            target: target,
            keyEquivalent: "r",
            systemImage: "arrow.clockwise")
        refreshItem.isEnabled = !model.statusTargetInstallations.isEmpty
        menu.addItem(refreshItem)
        menu.addItem(self.actionItem(
            title: "Open Logs",
            action: selectors.openLogs,
            target: target,
            keyEquivalent: "l",
            systemImage: "folder"))
        menu.addItem(self.actionItem(
            title: "Settings...",
            action: selectors.showSettings,
            target: target,
            keyEquivalent: ",",
            systemImage: "gearshape"))
        menu.addItem(.separator())
        menu.addItem(self.actionItem(
            title: "Quit CrawlBar",
            action: selectors.quit,
            target: target,
            keyEquivalent: "q",
            systemImage: "power"))

        let width = CrawlBarMenuMetrics.width
        for item in menu.items {
            guard let view = item.view as? CrawlBarMenuItemHostingView else { continue }
            let height = view.measuredHeight(width: width)
            view.frame = NSRect(x: 0, y: 0, width: width, height: height)
        }
    }

    func clearHighlights(in menu: NSMenu) {
        for item in menu.items {
            (item.view as? CrawlBarMenuItemHostingView)?.setHighlighted(false)
        }
    }

    private func viewItem(for content: some View, enabled: Bool) -> NSMenuItem {
        let item = NSMenuItem()
        item.isEnabled = enabled
        let view: CrawlBarMenuItemHostingView
        if enabled {
            let highlight = CrawlBarMenuItemHighlightState()
            let root = CrawlBarMenuItemContainerView(highlightState: highlight) { content }
            view = CrawlBarMenuItemHostingView(rootView: AnyView(root), highlightState: highlight)
        } else {
            let root = content.fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            view = CrawlBarMenuItemHostingView(rootView: AnyView(root))
        }
        item.view = view
        return item
    }

    private func actionItem(
        title: String,
        action: Selector,
        target: AnyObject,
        keyEquivalent: String = "",
        systemImage: String)
        -> NSMenuItem
    {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: keyEquivalent)
        item.target = target
        item.image = NSImage(systemSymbolName: systemImage, accessibilityDescription: title)
        return item
    }
}
