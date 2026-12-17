// Copyright 2026 Kong Weirui
// SPDX-License-Identifier: MIT

import Attributed
import UIKit

// Continuous font axes, Dynamic Type, fitting a width, style animation,
// styles driven by scrolling, and baselines, each in its own card.
final class TypographyViewController: UIViewController, UIScrollViewDelegate {
    private let stackView = UIStackView()

    // Scrolling card: the readout is placed by hand on a fixed baseline.
    private let readout = ATRTextView()
    private let readoutUnit = UILabel()
    private let readoutHost = UIView()
    private let readoutStrip = RulerStrip()
    private let readoutTicks = CAReplicatorLayer()
    private let readoutStyles = ATRTextInterpolation(
        from: ATRAttributedText { ATRParagraph { "1,280 × 720" } }
            .font(.system(size: 15, design: .monospaced))
            .foregroundColor(.secondaryLabel),
        to: ATRAttributedText { ATRParagraph { "1,280 × 720" } }
            .font(.system(size: 30, weight: .semibold, design: .monospaced))
            .foregroundColor(.label)
    )
    private let readoutBaseline: CGFloat = 38

    // Axes card.
    private let axesText = ATRTextView()
    private let axesValues = UILabel()
    private var weight: Double = 400
    private var width: Double = 100
    private var size: Double = 24

    // Dynamic Type card.
    private let stylesText = ATRTextView()
    private let categories: [UIContentSizeCategory] = [.extraSmall, .large, .extraExtraExtraLarge, .accessibilityExtraExtraExtraLarge]

    // Fitting card.
    private let fittingRow = UIView()
    private var fittingViews: [ATRFittingTextView] = []
    private let fittingStatus = UILabel()
    private var fittingWidthConstraint: NSLayoutConstraint?

    // Animation card.
    private let choices = ["PNG", "JPEG", "HEIC", "WebP"]
    private var choiceViews: [ATRTextView] = []
    private var selectedChoice = 0
    private let narrowText = ATRTextView()
    private var isNarrow = false
    // Equal-width centred titles, as in a segmented row.
    private let segments = ["小", "标准", "Large", "原始尺寸"]
    private var segmentViews: [ATRFittingTextView] = []
    private var selectedSegment = 1

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Typography"
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = .systemGroupedBackground

        let scrollView = UIScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.alwaysBounceVertical = true
        view.addSubview(scrollView)

        stackView.axis = .vertical
        stackView.spacing = 20
        stackView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(stackView)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stackView.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 16),
            stackView.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -24),
            stackView.leadingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.leadingAnchor, constant: 16),
            stackView.trailingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.trailingAnchor, constant: -16),
        ])

        stackView.addArrangedSubview(makeAxesCard())
        stackView.addArrangedSubview(makeDynamicTypeCard())
        stackView.addArrangedSubview(makeFittingCard())
        stackView.addArrangedSubview(makeAnimationCard())
        stackView.addArrangedSubview(makeScrollCard())
        stackView.addArrangedSubview(makeBaselineCard())
    }

    // MARK: - Axes

    private func makeAxesCard() -> UIView {
        let card = makeCard(title: "Continuous axes", note: "Any weight, width, and size. The Chinese fallback follows the weight and the width.")
        card.addArrangedSubview(axesText)
        axesValues.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        axesValues.textColor = .secondaryLabel
        card.addArrangedSubview(axesValues)
        card.addArrangedSubview(slider("Weight", range: 1...1000, value: weight) { [weak self] in self?.weight = $0; self?.updateAxes() })
        card.addArrangedSubview(slider("Width", range: 30...150, value: width) { [weak self] in self?.width = $0; self?.updateAxes() })
        card.addArrangedSubview(slider("Size", range: 10...48, value: size) { [weak self] in self?.size = $0; self?.updateAxes() })
        updateAxes()
        return card
    }

    private func updateAxes() {
        axesText.text = ATRAttributedText {
            ATRParagraph { "Compression Quality" }
            ATRParagraph { "压缩质量 · 拼接对齐" }
        }
        .font(.system(size: size))
        .fontWeight(ATRFontWeight(weight))
        .fontWidth(ATRFontWidth(width))
        axesValues.text = String(format: "wght %.1f   wdth %.1f   %.1f pt", weight, width, size)
    }

    // MARK: - Dynamic Type

    private func makeDynamicTypeCard() -> UIView {
        let card = makeCard(title: "Dynamic Type", note: "Text styles follow the content size category and Bold Text, here overridden for this card.")
        let picker = UISegmentedControl(items: ["XS", "L", "XXXL", "AX5"])
        picker.selectedSegmentIndex = 1
        picker.addAction(UIAction { [weak self, weak picker] _ in
            guard let self, let picker else { return }
            self.setCategory(self.categories[picker.selectedSegmentIndex])
        }, for: .valueChanged)
        let bold = UISwitch()
        bold.addAction(UIAction { [weak self, weak bold] _ in
            self?.setBold(bold?.isOn == true)
        }, for: .valueChanged)
        let boldRow = UIStackView(arrangedSubviews: [label("Bold Text", size: 15), bold])
        boldRow.axis = .horizontal
        card.addArrangedSubview(picker)
        card.addArrangedSubview(boldRow)

        stylesText.text = ATRAttributedText {
            ATRParagraph { "Large Title" }.font(.largeTitle)
            ATRParagraph { "Headline" }.font(.headline)
            ATRParagraph { "Body 正文" }.font(.body)
            ATRParagraph { "Subheadline, capped at 20 pt" }.font(.system(.subheadline, maximumPointSize: 20))
            ATRParagraph { "Caption 1" }.font(.caption1)
        }
        card.addArrangedSubview(stylesText)
        return card
    }

    private func setCategory(_ category: UIContentSizeCategory) {
        if #available(iOS 17.0, *) {
            stylesText.traitOverrides.preferredContentSizeCategory = category
        }
    }

    private func setBold(_ bold: Bool) {
        if #available(iOS 17.0, *) {
            stylesText.traitOverrides.legibilityWeight = bold ? .bold : .regular
        }
    }

    // MARK: - Fitting

    private func makeFittingCard() -> UIView {
        let card = makeCard(title: "Fitting", note: "Each title narrows its width axis, then its tracking, then scrolls. Drag to change the room.")
        fittingRow.translatesAutoresizingMaskIntoConstraints = false
        let row = UIStackView()
        row.axis = .vertical
        row.spacing = 6
        row.translatesAutoresizingMaskIntoConstraints = false
        fittingRow.addSubview(row)

        for title in ["Compression Quality", "导出尺寸与压缩质量"] {
            let view = ATRFittingTextView()
            view.text = ATRAttributedText { ATRParagraph { title } }.font(.subheadline).fontWeight(.semibold)
            view.layer.borderColor = UIColor.separator.cgColor
            view.layer.borderWidth = 1 / UIScreen.main.scale
            fittingViews.append(view)
            row.addArrangedSubview(view)
        }

        let widthConstraint = fittingRow.widthAnchor.constraint(equalToConstant: 200)
        fittingWidthConstraint = widthConstraint
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: fittingRow.topAnchor),
            row.bottomAnchor.constraint(equalTo: fittingRow.bottomAnchor),
            row.leadingAnchor.constraint(equalTo: fittingRow.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: fittingRow.trailingAnchor),
            widthConstraint,
        ])

        let holder = UIView()
        holder.addSubview(fittingRow)
        NSLayoutConstraint.activate([
            fittingRow.topAnchor.constraint(equalTo: holder.topAnchor),
            fittingRow.bottomAnchor.constraint(equalTo: holder.bottomAnchor),
            fittingRow.leadingAnchor.constraint(equalTo: holder.leadingAnchor),
        ])
        card.addArrangedSubview(holder)
        fittingStatus.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        fittingStatus.textColor = .secondaryLabel
        fittingStatus.numberOfLines = 0
        card.addArrangedSubview(fittingStatus)
        card.addArrangedSubview(slider("Room", range: 60...320, value: 200) { [weak self] in self?.setFittingWidth($0) })
        return card
    }

    private func setFittingWidth(_ width: Double) {
        fittingWidthConstraint?.constant = width
        fittingRow.layoutIfNeeded()
        fittingStatus.text = fittingViews.map { view in
            let style = view.appliedStyle.map { String(format: "wdth %.1f  tracking %.2f", $0.width.value, $0.tracking) } ?? "-"
            return style + (view.isMarqueeing ? "  marquee" : view.overflows ? "  overflow" : "")
        }
        .joined(separator: "\n")
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        setFittingWidth(Double(fittingWidthConstraint?.constant ?? 200))
    }

    // MARK: - Animation

    private func makeAnimationCard() -> UIView {
        let card = makeCard(title: "Style animation", note: "TextTransition.interpolate: weight and color move to the selection; width narrows on a tap.")
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = 24

        for index in choices.indices {
            let view = ATRTextView()
            // A text view sizes itself from its width, so a horizontal row
            // needs one: the semibold width, so selection never shifts the row.
            view.text = choiceText(index, selected: true)
            pinWidth(of: view)
            view.text = choiceText(index)
            view.isUserInteractionEnabled = true
            view.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(choiceTapped(_:))))
            view.tag = index
            choiceViews.append(view)
            row.addArrangedSubview(view)
        }

        row.addArrangedSubview(UIView())
        card.addArrangedSubview(row)
        card.addArrangedSubview(makeSegmentRow())

        narrowText.text = narrowContent()
        narrowText.isUserInteractionEnabled = true
        narrowText.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(narrowTapped)))
        card.addArrangedSubview(narrowText)
        return card
    }

    private func choiceText(_ index: Int, selected: Bool? = nil) -> ATRAttributedText {
        let selected = selected ?? (index == selectedChoice)
        return ATRAttributedText { ATRParagraph { choices[index] } }
            .font(.system(.subheadline))
            .fontWeight(selected ? .semibold : .regular)
            .foregroundColor(selected ? .label : .secondaryLabel)
    }

    @objc private func choiceTapped(_ recognizer: UITapGestureRecognizer) {
        guard let index = recognizer.view?.tag, index != selectedChoice else { return }
        let previous = selectedChoice
        selectedChoice = index

        for changed in [previous, index] {
            choiceViews[changed].setText(choiceText(changed), transition: .interpolate(.spring(duration: 0.34)))
        }
    }

    private func makeSegmentRow() -> UIView {
        let row = UIStackView()
        row.axis = .horizontal
        row.distribution = .fillEqually
        row.spacing = 4
        row.backgroundColor = .tertiarySystemFill
        row.layer.cornerRadius = 8
        row.heightAnchor.constraint(equalToConstant: 32).isActive = true

        for index in segments.indices {
            let view = ATRFittingTextView()
            view.alignment = .center
            // The owner decides the style, as a row shares one.
            view.fitting = .fixed(ATRTextFitting.Style())
            view.text = segmentText(index)
            view.tag = index
            view.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(segmentTapped(_:))))
            segmentViews.append(view)
            row.addArrangedSubview(view)
        }

        return row
    }

    private func segmentText(_ index: Int) -> ATRAttributedText {
        let selected = index == selectedSegment
        return ATRAttributedText { ATRParagraph { segments[index] } }
            .font(.system(.subheadline))
            .fontWeight(selected ? .semibold : .regular)
            .foregroundColor(selected ? .label : .secondaryLabel)
    }

    @objc private func segmentTapped(_ recognizer: UITapGestureRecognizer) {
        guard let index = recognizer.view?.tag, index != selectedSegment else { return }
        let previous = selectedSegment
        selectedSegment = index

        for changed in [previous, index] {
            segmentViews[changed].setText(segmentText(changed), transition: .interpolate(.spring(duration: 0.34)))
        }
    }

    private func narrowContent() -> ATRAttributedText {
        ATRAttributedText { ATRParagraph { "Tap to narrow · 点按收窄" } }
            .font(.system(size: 22, weight: .medium))
            .fontWidth(isNarrow ? .condensed : .standard)
            .tracking(isNarrow ? -0.4 : 0)
    }

    @objc private func narrowTapped() {
        isNarrow.toggle()
        narrowText.setText(narrowContent(), transition: .interpolate(.easeInOut(duration: 0.4)))
    }

    // MARK: - Scrolling

    private func makeScrollCard() -> UIView {
        let card = makeCard(
            title: "Driven by scrolling",
            note: "TextView.setText(_:progress:): size, weight, and color follow the strip's scroll position, on a fixed baseline."
        )
        readoutHost.heightAnchor.constraint(equalToConstant: 48).isActive = true
        readoutHost.addSubview(readout)
        readoutUnit.text = "px"
        readoutUnit.font = .systemFont(ofSize: 13)
        readoutUnit.textColor = .secondaryLabel
        readoutHost.addSubview(readoutUnit)
        card.addArrangedSubview(readoutHost)

        let tick = CALayer()
        tick.backgroundColor = UIColor.tertiaryLabel.cgColor
        tick.frame = CGRect(x: 0, y: 10, width: 1, height: 16)
        readoutTicks.addSublayer(tick)
        readoutTicks.instanceCount = 200
        readoutTicks.instanceTransform = CATransform3DMakeTranslation(12, 0, 0)
        readoutStrip.layer.addSublayer(readoutTicks)
        readoutStrip.showsHorizontalScrollIndicator = false
        readoutStrip.delegate = self
        // Scrolling across three times its width moves the progress from 0 to 1.
        readoutStrip.onWidthChange = { [weak self] width in
            guard let self else {
                return
            }

            readoutStrip.contentSize = CGSize(width: width * 3, height: readoutStrip.bounds.height)
            readoutTicks.frame = CGRect(origin: .zero, size: readoutStrip.contentSize)
            updateReadout()
        }
        readoutStrip.heightAnchor.constraint(equalToConstant: 36).isActive = true
        card.addArrangedSubview(readoutStrip)
        return card
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        if scrollView === readoutStrip {
            updateReadout()
        }
    }

    private func updateReadout() {
        let range = readoutStrip.contentSize.width - readoutStrip.bounds.width
        let progress = range > 0 ? min(max(readoutStrip.contentOffset.x / range, 0), 1) : 0
        readout.setText(readoutStyles, progress: Double(progress))

        // Fractional frames: the layout's own size, not the rounded one.
        readout.frame = CGRect(x: 0, y: 0, width: 1000, height: 100)
        readout.layoutIfNeeded()
        guard let layout = readout.textLayout, let baseline = layout.firstBaseline else {
            return
        }

        readout.frame = CGRect(x: 0, y: readoutBaseline - baseline, width: layout.size.width, height: layout.size.height)
        let unitSize = readoutUnit.intrinsicContentSize
        readoutUnit.frame = CGRect(
            x: readout.frame.maxX + 6,
            y: readoutBaseline - readoutUnit.font.ascender,
            width: unitSize.width,
            height: unitSize.height
        )
    }

    // MARK: - Baselines

    private func makeBaselineCard() -> UIView {
        let card = makeCard(title: "Baselines", note: "Different sizes on one first baseline in a UIStackView.")
        let large = ATRTextView()
        large.text = ATRAttributedText { ATRParagraph { "1,280" } }.font(.system(size: 40, weight: .semibold))
        let small = ATRTextView()
        small.text = ATRAttributedText { ATRParagraph { "× 720 px" } }.font(.footnote).foregroundColor(.secondaryLabel)
        pinWidth(of: large)
        pinWidth(of: small)
        let row = UIStackView(arrangedSubviews: [large, small, UIView()])
        row.axis = .horizontal
        row.alignment = .firstBaseline
        row.spacing = 6
        card.addArrangedSubview(row)
        return card
    }

    // MARK: - Helpers

    private func makeCard(title: String, note: String) -> UIStackView {
        let card = UIStackView()
        card.axis = .vertical
        card.spacing = 10
        card.isLayoutMarginsRelativeArrangement = true
        card.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16)
        card.backgroundColor = .secondarySystemGroupedBackground
        card.layer.cornerRadius = 14
        let heading = label(title.uppercased(), size: 13)
        heading.font = .systemFont(ofSize: 13, weight: .semibold)
        heading.textColor = .secondaryLabel
        card.addArrangedSubview(heading)
        let detail = label(note, size: 13)
        detail.textColor = .secondaryLabel
        detail.numberOfLines = 0
        card.addArrangedSubview(detail)
        return card
    }

    private func pinWidth(of view: ATRTextView) {
        let width = view.measuredSize(forWidth: .greatestFiniteMagnitude).width
        view.widthAnchor.constraint(equalToConstant: width).isActive = true
    }

    private func label(_ text: String, size: CGFloat) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = .systemFont(ofSize: size)
        return label
    }

    private func slider(_ title: String, range: ClosedRange<Float>, value: Double, onChange: @escaping (Double) -> Void) -> UIView {
        let slider = UISlider()
        slider.minimumValue = range.lowerBound
        slider.maximumValue = range.upperBound
        slider.value = Float(value)
        slider.addAction(UIAction { [weak slider] _ in
            onChange(Double(slider?.value ?? 0))
        }, for: .valueChanged)
        let name = label(title, size: 13)
        name.widthAnchor.constraint(equalToConstant: 56).isActive = true
        let row = UIStackView(arrangedSubviews: [name, slider])
        row.axis = .horizontal
        row.spacing = 8
        return row
    }
}

// Reports its width once it is known, and again when it changes.
private final class RulerStrip: UIScrollView {
    var onWidthChange: ((CGFloat) -> Void)?
    private var reportedWidth: CGFloat = 0

    override func layoutSubviews() {
        super.layoutSubviews()

        if bounds.width != reportedWidth {
            reportedWidth = bounds.width
            onWidthChange?(bounds.width)
        }
    }
}
