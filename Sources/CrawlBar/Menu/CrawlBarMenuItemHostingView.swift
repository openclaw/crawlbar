import AppKit
import SwiftUI

@MainActor
final class CrawlBarMenuItemHostingView: NSView {
    private let highlightState: CrawlBarMenuItemHighlightState?
    private let hostingController: NSHostingController<AnyView>

    override var allowsVibrancy: Bool { true }

    override var focusRingType: NSFocusRingType {
        get { .none }
        set {}
    }

    override var intrinsicContentSize: NSSize {
        let size = self.hostingController.view.intrinsicContentSize
        guard self.bounds.width > 0 else { return size }
        return NSSize(width: self.bounds.width, height: size.height)
    }

    init(rootView: AnyView, highlightState: CrawlBarMenuItemHighlightState? = nil) {
        self.highlightState = highlightState
        self.hostingController = NSHostingController(rootView: rootView)
        super.init(frame: .zero)
        self.configureHostingView()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        self.hostingController.view.frame = self.bounds
    }

    func setHighlighted(_ highlighted: Bool) {
        self.highlightState?.isHighlighted = highlighted
    }

    func measuredHeight(width: CGFloat) -> CGFloat {
        if self.frame.size.width != width || self.bounds.size.width != width {
            self.frame.size.width = width
            self.bounds.size.width = width
            self.hostingController.view.frame = self.bounds
            self.invalidateIntrinsicContentSize()
        }

        let proposed = NSSize(width: width, height: CrawlBarMenuMetrics.proposedHeight)
        let measured = self.hostingController.sizeThatFits(in: proposed)
        let safeHeight = self.safeMeasuredHeight(from: measured.height)
        let scale = self.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        return ceil(safeHeight * scale) / scale
    }

    private func configureHostingView() {
        self.hostingController.view.translatesAutoresizingMaskIntoConstraints = true
        self.hostingController.view.autoresizingMask = [.width, .height]
        self.hostingController.view.frame = self.bounds
        self.addSubview(self.hostingController.view)
        self.hostingController.sizingOptions = [.minSize, .intrinsicContentSize]
    }

    private func safeMeasuredHeight(from height: CGFloat) -> CGFloat {
        if height.isFinite, height > 0 {
            return min(height, CrawlBarMenuMetrics.maxHeight)
        }
        let intrinsic = self.hostingController.view.intrinsicContentSize.height
        if intrinsic.isFinite, intrinsic > 0 {
            return min(intrinsic, CrawlBarMenuMetrics.maxHeight)
        }
        return CrawlBarMenuMetrics.fallbackHeight
    }
}
