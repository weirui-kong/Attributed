// Copyright 2026 Kong Weirui
// SPDX-License-Identifier: MIT

package import AttributedEngineObjC

public extension Attributed.TextLayout {
    // `to`'s text in `to`'s container and environment with styles between
    // `from`'s and `to`'s at `progress`, which may leave 0...1 (colors stay
    // within it, and must be finite). At 0 and 1 the two layouts themselves.
    // Nil when the two cannot be interpolated: other text, attachments in
    // other places, or fonts of another design or family. Safe to call on any
    // thread.
    static func interpolating(from: Self, to: Self, progress: Double) -> Self? {
        precondition(progress.isFinite, "An interpolation progress must be finite.")

        guard ATRTextLayout.canInterpolate(
            from: from.engine.document,
            to: to.engine.document,
            environment: to.engine.environment
        ) else {
            return nil
        }

        if progress == 0 {
            return from
        }

        if progress == 1 {
            return to
        }

        return ATRTextLayout(interpolatingFrom: from.engine, to: to.engine, progress: progress).map(Self.init(engine:))
    }
}

public extension Attributed {
// Two texts with the same characters, shown by a text view with styles
// between them at a progress the caller sets, for example from a scroll
// position (`TextView.setText(_:progress:)`). Both are lowered once, here:
// make one per pair and keep it while the pair is shown. Immutable.
struct TextInterpolation: @unchecked Sendable {
    public let from: AttributedText
    public let to: AttributedText
    package let fromLowered: IR.LoweredText
    package let toLowered: IR.LoweredText

    public init(from: AttributedText, to: AttributedText) {
        self.from = from
        self.to = to
        fromLowered = from.lower()
        toLowered = to.lower()
    }

    // Whether styles between the two can be shown in `environment`. When
    // they cannot, a text view shows the end nearer to the progress.
    public func canInterpolate(in environment: TextEnvironment = .default) -> Bool {
        ATRTextLayout.canInterpolate(
            from: fromLowered.document.engine,
            to: toLowered.document.engine,
            environment: environment.engineValue
        )
    }

    // The text at `progress` (finite, and may leave 0...1) laid out in
    // `container`, as a text view of that width shows it; at 0 and 1 each
    // text's own layout. Nil when the two cannot be interpolated. Safe to
    // call on any thread.
    public func layout(
        in container: TextContainer,
        environment: TextEnvironment = .default,
        progress: Double
    ) -> TextLayout? {
        precondition(progress.isFinite, "An interpolation progress must be finite.")

        guard canInterpolate(in: environment) else {
            return nil
        }

        let document: ATRDocument?

        switch progress {
        case 0:
            document = fromLowered.document.engine
        case 1:
            document = toLowered.document.engine
        default:
            document = ATRDocument(
                interpolatingFrom: fromLowered.document.engine,
                to: toLowered.document.engine,
                progress: progress,
                environment: environment.engineValue
            )
        }

        return document.map { IR.Document(engine: $0).layout(in: container, environment: environment) }
    }
}
}
