// Copyright 2026 Kong Weirui
// SPDX-License-Identifier: MIT

import AttributedCore
import Foundation
internal import AttributedEngineObjC
internal import AttributedViewObjC

#if canImport(UIKit)
import UIKit

public typealias PlatformView = UIView
#elseif canImport(AppKit)
import AppKit

public typealias PlatformView = NSView
#endif

public extension Attributed {
@MainActor
protocol TextViewDelegate: AnyObject {
    // Called for every recognized interaction, after any `.action` closure.
    func textView(_ textView: TextView, didRecognize event: InteractionEvent)
    // Whether an interaction whose value is a URL, such as `.link(_:)`, opens
    // it with the system. Defaults to true.
    func textView(_ textView: TextView, shouldOpen url: URL, event: InteractionEvent) -> Bool

    #if canImport(UIKit)
    // Called once after each change of `selectedRange`, whether by the user,
    // from code, or because of new text or a new layout. While a handle is
    // dragged, the range changes once, when the finger lifts.
    func textViewDidChangeSelection(_ textView: TextView)
    // The menu for the selection. Add items by returning
    // `UIMenu(children: suggestedActions + ...)`; nil, the default, shows the
    // system's menu.
    @available(iOS 16.0, *)
    func textView(
        _ textView: TextView,
        editMenuForTextIn range: NSRange,
        suggestedActions: [UIMenuElement]
    ) -> UIMenu?
    #endif
}
}

public extension Attributed.TextViewDelegate {
    func textView(_ textView: Attributed.TextView, didRecognize event: Attributed.InteractionEvent) {}

    func textView(
        _ textView: Attributed.TextView,
        shouldOpen url: URL,
        event: Attributed.InteractionEvent
    ) -> Bool {
        true
    }

    #if canImport(UIKit)
    func textViewDidChangeSelection(_ textView: Attributed.TextView) {}

    @available(iOS 16.0, *)
    func textView(
        _ textView: Attributed.TextView,
        editMenuForTextIn range: NSRange,
        suggestedActions: [UIMenuElement]
    ) -> UIMenu? {
        nil
    }
    #endif
}

public extension Attributed {
// Display-only text view. Layout, drawing, tiling, and gesture recognition
// happen in the engine's display view; this wrapper owns the Swift-only
// parts: interaction handlers and AsyncImage loading.
@MainActor
final class TextView: PlatformView {
    let display = ATRTextDisplayView(frame: .zero)
    #if canImport(UIKit)
    // Hidden labels whose own baselines are held on the text's first and last
    // baselines, returned for Auto Layout's baseline anchors. Labels, because
    // UIStackView aligns baselines only of views that have one, and falls back
    // to their tops otherwise.
    private let firstBaselineView = UILabel()
    private let lastBaselineView = UILabel()
    private var firstBaselineConstraint: NSLayoutConstraint?
    private var lastBaselineConstraint: NSLayoutConstraint?
    // Set once Auto Layout asks for a baseline, so views never aligned by
    // one skip the extra measuring.
    private var baselinesInUse = false
    // While text is replaced, a change of selection is reported at the end,
    // when the view is consistent and the delegate may set text again.
    private var isReplacingText = false
    private var selectionChangedWhileReplacing = false
    #endif
    private var lowered: IR.LoweredText?
    // The pair shown by `setText(_:progress:)`, until text is set otherwise.
    private var shownInterpolation: TextInterpolation?
    // Identifies the current text so deferred image loads for replaced text
    // are dropped.
    private var textGeneration = 0
    // Set while a setter assigns `text` and shows it itself.
    private var isSettingPreparedText = false

    public var text: AttributedText? {
        didSet {
            if !isSettingPreparedText {
                display(text?.lower(), layout: nil)
            }
        }
    }

    // Zero means unlimited.
    public var maximumNumberOfLines = 0 {
        didSet { display.maximumNumberOfLines = UInt(max(0, maximumNumberOfLines)) }
    }

    public var truncationToken = "\u{2026}" {
        didSet { display.truncationToken = truncationToken }
    }

    public var lineHeightMode = LineHeightMode.typographic {
        didSet { display.lineHeightMode = ATRLineHeightMode(rawValue: lineHeightMode.rawValue)! }
    }

    // Off by default. When on, drawing is split into tiles and only tiles
    // near the visible part of the first enclosing scroll view are drawn.
    public var isViewportRenderingEnabled = false {
        didSet { display.isViewportRenderingEnabled = isViewportRenderingEnabled }
    }

    public var tileHeight: CGFloat = 256 {
        didSet { display.tileHeight = tileHeight }
    }

    // Off by default: emoji keep their own colors inside gradient text.
    public var appliesGradientToEmoji = false {
        didSet { display.appliesGradientToColorGlyphs = appliesGradientToEmoji }
    }

    // Off by default. When on, bitmaps, including decoding their images,
    // are drawn on a background queue and appear when finished. Fast
    // scrolling can then briefly show blank areas: a tile scrolled into view
    // stays empty until its bitmap is ready. Keep it off unless main-thread
    // drawing is the bottleneck.
    public var rendersAsynchronously = false {
        didSet { display.rendersAsynchronously = rendersAsynchronously }
    }

    public weak var delegate: TextViewDelegate?

    // The layout for the current width, or nil before the first layout pass.
    public var textLayout: TextLayout? {
        display.textLayout.map(TextLayout.init(engine:))
    }

    // The content size category and Bold Text setting of the view's traits
    // (the default on macOS). Text styles follow it: a change lays the text
    // out again. Prepare text for this environment to have it applied as is.
    public var textEnvironment: TextEnvironment {
        TextEnvironment(engineValue: display.textEnvironment)
    }

    public override init(frame: CGRect) {
        super.init(frame: frame)
        configure()
    }

    public convenience init(_ text: AttributedText) {
        self.init(frame: .zero)
        self.text = text
        display(text.lower(), layout: nil)
    }

    // Shows text prepared ahead of time. Its layout is used while it matches
    // this view's width, maximum number of lines, truncation token, and line
    // height mode; otherwise the view lays out again.
    public func setText(_ prepared: PreparedText) {
        isSettingPreparedText = true
        text = prepared.text
        isSettingPreparedText = false
        display(prepared.lowered, layout: prepared.layout)
    }

    // Replaces the text with a transition. The view may resize or move
    // because of the new text, and may be laid out again while the
    // transition runs. Outside a window, with viewport rendering, with empty
    // bounds, or when the transition cannot run here, the text is simply
    // replaced. Embedded images and spacers move with their glyph; hit views
    // jump to their new places at once. `completion` is called once on the
    // main thread with how this call ended, unless the view goes away first.
    public func setText(
        _ newText: AttributedText?,
        transition: TextTransition,
        completion: ((TextTransitionOutcome) -> Void)? = nil
    ) {
        isSettingPreparedText = true
        text = newText
        isSettingPreparedText = false
        display(newText?.lower(), layout: nil, transition: transition, completion: completion)
    }

    public func setText(
        _ prepared: PreparedText,
        transition: TextTransition,
        completion: ((TextTransitionOutcome) -> Void)? = nil
    ) {
        isSettingPreparedText = true
        text = prepared.text
        isSettingPreparedText = false
        display(prepared.lowered, layout: prepared.layout, transition: transition, completion: completion)
    }

    // Shows the text with styles between the interpolation's two texts at
    // `progress`, set by the caller, for example from a scroll position. The
    // progress must be finite and may leave 0...1, as a spring does.
    // Cheap enough for every frame: no timer runs, and each call only builds
    // the styles at `progress` and lays the text out. At 0 and 1 each text is
    // shown as itself. The size, intrinsic size, and baselines follow the text
    // shown, and its fonts follow the view's environment, also when that
    // changes. When the two cannot be interpolated, the end nearer to
    // `progress` is shown and the result is false. `text` is `from` while it
    // is shown as itself at 0, `to` otherwise, and interactions are that
    // text's. Setting text in any other way ends this; a running transition
    // is interrupted.
    @discardableResult
    public func setText(_ interpolation: TextInterpolation, progress: Double) -> Bool {
        precondition(progress.isFinite, "An interpolation progress must be finite.")
        let from = interpolation.fromLowered
        let to = interpolation.toLowered
        let isSamePair = shownInterpolation.map {
            $0.fromLowered.document.engine === from.document.engine && $0.toLowered.document.engine === to.document.engine
        } ?? false
        beginReplacingText()
        defer { endReplacingText() }
        let interpolated = display.setDocumentInterpolatingFrom(
            from.document.engine,
            to: to.document.engine,
            progress: progress
        )
        let showsFrom = display.document === from.document.engine
        let shown = showsFrom ? from : to
        let changesEnd = lowered?.document.engine !== shown.document.engine

        isSettingPreparedText = true
        text = showsFrom ? interpolation.from : interpolation.to
        isSettingPreparedText = false
        shownInterpolation = interpolation
        lowered = shown

        #if canImport(UIKit)
        setNeedsUpdateConstraints()
        setNeedsLayout()
        #endif

        // Interpolated documents keep the ends' attachments, so their images
        // are set once per pair; ends that cannot be interpolated may differ.
        if !isSamePair || (changesEnd && !interpolated) {
            textGeneration += 1
            showAttachments(of: shown)
        }

        if !isSamePair || changesEnd {
            setAccessibilityText(of: shown)
        }

        return interpolated
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    // The rounded-up size of the text laid out at `width`.
    public func measuredSize(forWidth width: CGFloat) -> CGSize {
        display.sizeThatFitsWidth(width)
    }

    public override var intrinsicContentSize: CGSize {
        display.intrinsicContentSize
    }

    #if canImport(UIKit)
    public override func sizeThatFits(_ size: CGSize) -> CGSize {
        measuredSize(forWidth: size.width)
    }

    // The baselines go into the constraints before the layout pass, so views
    // aligned to them are placed in the same pass. The width is the current
    // one, or none yet: then the first line, which rarely depends on it.
    public override func updateConstraints() {
        if baselinesInUse {
            let width = bounds.width > 0 ? bounds.width : .greatestFiniteMagnitude
            setBaselines(from: display.layoutFittingWidth(width).map(TextLayout.init(engine:)))
        }

        super.updateConstraints()
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        display.frame = bounds
        display.layoutIfNeeded()

        // A width the constraint pass did not foresee moves the baselines
        // late: the views aligned to them follow at the next pass.
        if baselinesInUse, setBaselines(from: display.textLayout.map(TextLayout.init(engine:))) {
            superview?.setNeedsLayout()
        }
    }

    public override var forFirstBaselineLayout: UIView {
        useBaselines()
        return firstBaselineView
    }

    public override var forLastBaselineLayout: UIView {
        useBaselines()
        return lastBaselineView
    }

    // A selection handle at the edge of the text reaches out of the bounds.
    public override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        super.point(inside: point, with: event) || display.isSelectionHandle(at: convert(point, to: display))
    }

    private func useBaselines() {
        guard !baselinesInUse else {
            return
        }

        baselinesInUse = true
        setNeedsUpdateConstraints()
    }

    @discardableResult
    private func setBaselines(from layout: TextLayout?) -> Bool {
        let first = layout?.firstBaseline ?? 0
        let last = layout?.lastBaseline ?? 0
        var changed = false

        if let constraint = firstBaselineConstraint, constraint.constant != first {
            constraint.constant = first
            changed = true
        }

        if let constraint = lastBaselineConstraint, constraint.constant != last {
            constraint.constant = last
            changed = true
        }

        return changed
    }
    #elseif canImport(AppKit)
    public override var isFlipped: Bool {
        true
    }

    public override func layout() {
        super.layout()
        display.frame = bounds
    }

    public override var firstBaselineOffsetFromTop: CGFloat {
        textLayout?.firstBaseline ?? 0
    }

    public override var lastBaselineOffsetFromBottom: CGFloat {
        guard let layout = textLayout, let last = layout.lastBaseline else {
            return 0
        }

        return bounds.height - last
    }
    #endif

    private func configure() {
        addSubview(display)

        #if canImport(UIKit)
        for view in [firstBaselineView, lastBaselineView] {
            // A label without text has no baseline of its own.
            view.text = " "
            view.isHidden = true
            view.isAccessibilityElement = false
            view.isUserInteractionEnabled = false
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
            NSLayoutConstraint.activate([
                view.leadingAnchor.constraint(equalTo: leadingAnchor),
                view.widthAnchor.constraint(equalToConstant: 0),
            ])
        }

        firstBaselineConstraint = firstBaselineView.firstBaselineAnchor.constraint(equalTo: topAnchor)
        lastBaselineConstraint = lastBaselineView.lastBaselineAnchor.constraint(equalTo: topAnchor)
        firstBaselineConstraint?.isActive = true
        lastBaselineConstraint?.isActive = true
        #endif
        display.interactionHandler = { [weak self] interaction, location in
            MainActor.assumeIsolated {
                self?.perform(InteractionID(rawValue: interaction), at: location)
            }
        }
        display.contentSizeDidChangeHandler = { [weak self] in
            MainActor.assumeIsolated {
                self?.invalidateIntrinsicContentSize()
                #if canImport(UIKit)
                self?.setNeedsUpdateConstraints()
                self?.setNeedsLayout()
                #endif
            }
        }

        #if canImport(UIKit)
        display.selectionDidChangeHandler = { [weak self] in
            MainActor.assumeIsolated {
                self?.selectionDidChange()
            }
        }
        display.editMenuHandler = { [weak self] range, suggestedActions in
            MainActor.assumeIsolated {
                guard let self, #available(iOS 16.0, *) else {
                    return nil
                }

                return self.delegate?.textView(self, editMenuForTextIn: range, suggestedActions: suggestedActions)
            }
        }
        isAccessibilityElement = true
        accessibilityTraits = .staticText
        #elseif canImport(AppKit)
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        #endif
    }

    private func display(
        _ lowered: IR.LoweredText?,
        layout: TextLayout?,
        transition: TextTransition? = nil,
        completion: ((TextTransitionOutcome) -> Void)? = nil
    ) {
        beginReplacingText()
        defer { endReplacingText() }
        self.lowered = lowered
        shownInterpolation = nil
        textGeneration += 1

        if let transition {
            display.setDocument(
                lowered?.document.engine,
                layout: layout?.engine,
                transition: transition.resolve,
                completion: completion.map { completion in
                    { outcome in completion(TextTransitionOutcome(outcome)) }
                }
            )
        } else {
            display.setDocument(lowered?.document.engine, layout: layout?.engine)
        }

        #if canImport(UIKit)
        // The baselines follow the new layout at the next constraint pass.
        setNeedsUpdateConstraints()
        setNeedsLayout()
        #endif
        setAccessibilityText(of: lowered)

        if let lowered {
            showAttachments(of: lowered)
        }
    }

    private func beginReplacingText() {
        #if canImport(UIKit)
        isReplacingText = true
        #endif
    }

    private func endReplacingText() {
        #if canImport(UIKit)
        isReplacingText = false

        if selectionChangedWhileReplacing {
            selectionChangedWhileReplacing = false
            selectionDidChange()
        }
        #endif
    }

    #if canImport(UIKit)
    private func selectionDidChange() {
        if isReplacingText {
            selectionChangedWhileReplacing = true
        } else {
            delegate?.textViewDidChangeSelection(self)
        }
    }
    #endif

    private func setAccessibilityText(of lowered: IR.LoweredText?) {
        #if canImport(UIKit)
        accessibilityLabel = lowered?.document.engine.plainText
        #elseif canImport(AppKit)
        setAccessibilityLabel(lowered?.document.engine.plainText)
        #endif
    }

    // Sets the images of the text's attachments, loading deferred ones after
    // the text is first drawn.
    private func showAttachments(of lowered: IR.LoweredText) {
        var deferred: [(AttachmentID, @MainActor () -> PlatformImage)] = []

        for index in lowered.imageSources.indices {
            let id = AttachmentID(rawValue: UInt32(index))

            switch lowered.imageSource(for: id) {
            case let .resolved(image):
                display.setImage(image, forAttachment: id.rawValue)
            case let .defer(load):
                deferred.append((id, load))
            case nil:
                break
            }
        }

        guard !deferred.isEmpty else {
            return
        }

        // AsyncImage pipeline: load after the initial render, then let the
        // display view redraw or relayout.
        let generation = textGeneration
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.textGeneration == generation else {
                    return
                }

                for (id, load) in deferred {
                    self.display.setImage(load(), forAttachment: id.rawValue)
                }
            }
        }
    }

    private func perform(_ id: InteractionID, at location: CGPoint) {
        guard let lowered, Int(id.rawValue) < lowered.interactions.count else {
            return
        }

        let document = lowered.document.engine
        let range = document.range(forInteraction: id.rawValue)
        let rects = (display.textLayout?.rects(forInteraction: id.rawValue) ?? []).map { value in
            var rect = CGRect.zero
            value.getValue(&rect, size: MemoryLayout<CGRect>.size)
            return rect
        }
        let interaction = lowered.interaction(for: id)
        let value: Any?

        switch interaction {
        case .action:
            value = nil
        case let .value(attached):
            value = attached
        }

        let event = InteractionEvent(
            gesture: lowered.gesture(for: id),
            value: value,
            range: range,
            text: document.text(in: range),
            location: convert(location, from: display),
            rects: rects.map { convert($0, from: display) }
        )

        if case let .action(action) = interaction {
            action()
        }

        delegate?.textView(self, didRecognize: event)

        if let url = value as? URL, delegate?.textView(self, shouldOpen: url, event: event) ?? true {
            #if canImport(UIKit)
            UIApplication.shared.open(url)
            #elseif canImport(AppKit)
            NSWorkspace.shared.open(url)
            #endif
        }
    }
}
}

public extension Attributed {
@MainActor
struct InteractionEvent {
    public let gesture: Gesture
    // The value attached to the interaction, such as the URL of a link, or
    // nil for closure interactions.
    public let value: Any?
    // The interactive node's span in the document text, in UTF-16 units.
    // Paragraphs are joined by one newline and each attachment is one
    // U+FFFC, as in an NSAttributedString of the same text.
    public let range: NSRange
    public let text: String
    // Where the gesture was recognized, in the text view's coordinates.
    public let location: CGPoint
    // Every rect where the interaction can be hit, in the text view's
    // coordinates.
    public let rects: [CGRect]

    public func value<Value>(as type: Value.Type = Value.self) -> Value? {
        value as? Value
    }
}
}
