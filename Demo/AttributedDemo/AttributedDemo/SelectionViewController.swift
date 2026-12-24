// Copyright 2026 Kong Weirui
// SPDX-License-Identifier: MIT

import Attributed
import UIKit

// Selection by hand and from code. The text shows what differs from a system
// text view: nodes that copy as something else, and interactive text.
final class SelectionViewController: UIViewController {
    private let scrollView = UIScrollView()
    private let textView = ATRTextView()
    private let statusLabel = UILabel()
    private var showsLargeText = false

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Selection"
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = .systemBackground
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: "Actions",
            image: UIImage(systemName: "ellipsis.circle"),
            menu: makeActionsMenu()
        )

        statusLabel.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        statusLabel.textColor = .secondaryLabel
        statusLabel.numberOfLines = 3
        statusLabel.accessibilityIdentifier = "status"

        textView.isSelectable = true
        textView.delegate = self
        textView.text = makeText()

        let buttons = UIStackView(arrangedSubviews: [
            makeButton("Word") { $0.select(.word, at: 5) },
            makeButton("Sentence") { $0.select(.sentence, at: $0.selectedRange?.location ?? 0) },
            makeButton("All") { $0.selectAll() },
        ])
        buttons.distribution = .fillEqually
        buttons.spacing = 8

        let moreButtons = UIStackView(arrangedSubviews: [
            makeButton("Clear") { $0.clearSelection() },
            makeButton("Copy") { [weak self] in self?.report(copied: $0.copySelection()) },
            makeButton("Menu") { $0.showEditMenu() },
            makeButton("Last") {
                guard let end = $0.textLayout?.visibleRange.length, $0.select(.word, at: end - 2),
                      let range = $0.selectedRange else {
                    return
                }

                $0.scrollRangeToVisible(range)
            },
        ])
        moreButtons.distribution = .fillEqually
        moreButtons.spacing = 8

        let header = UIStackView(arrangedSubviews: [buttons, moreButtons, statusLabel])
        header.axis = .vertical
        header.spacing = 8

        scrollView.alwaysBounceVertical = true
        scrollView.addSubview(textView)
        [header, scrollView].forEach(view.addSubview)
        [header, scrollView, textView].forEach { $0.translatesAutoresizingMaskIntoConstraints = false }

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            header.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 16),
            header.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16),
            statusLabel.heightAnchor.constraint(equalToConstant: 48),

            scrollView.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 8),
            scrollView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            textView.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 16),
            textView.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -40),
            textView.leadingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.leadingAnchor, constant: 16),
            textView.trailingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.trailingAnchor, constant: -16),
        ])
        updateStatus()
    }

    private func makeButton(_ title: String, action: @escaping (ATRTextView) -> Void) -> UIButton {
        var configuration = UIButton.Configuration.gray()
        configuration.title = title
        configuration.buttonSize = .small
        return UIButton(configuration: configuration, primaryAction: UIAction { [weak self] _ in
            guard let self else { return }
            action(textView)
        })
    }

    private func makeActionsMenu() -> UIMenu {
        UIMenu(children: [
            UIAction(title: "Restyle, same characters") { [weak self] _ in
                guard let self else { return }
                showsLargeText.toggle()
                textView.text = makeText()
            },
            UIAction(title: "Restyle with a transition") { [weak self] _ in
                guard let self else { return }
                showsLargeText.toggle()
                textView.setText(makeText(), transition: .interpolate())
            },
            UIAction(title: "New characters") { [weak self] _ in
                guard let self else { return }
                textView.text = makeText(greeting: "Changed")
            },
            UIAction(title: "Toggle viewport rendering") { [weak self] _ in
                self?.textView.isViewportRenderingEnabled.toggle()
            },
            UIAction(title: "Toggle selectable") { [weak self] _ in
                self?.textView.isSelectable.toggle()
            },
        ])
    }

    private func report(copied: Bool) {
        statusLabel.text = copied ? "pasteboard: \(UIPasteboard.general.string ?? "nil")" : "nothing to copy"
    }

    private func updateStatus() {
        guard let range = textView.selectedRange, let text = textView.selectedText else {
            statusLabel.text = "no selection"
            return
        }

        statusLabel.text = "\(range.location)..<\(NSMaxRange(range))\ncopies as: \(text)"
    }

    private func makeText(greeting: String = "Hold") -> ATRAttributedText {
        let star = DemoImages.symbol("star.fill", color: .systemYellow)
        let size: CGFloat = showsLargeText ? 22 : 17

        return ATRAttributedText {
            ATRParagraph {
                "\(greeting) any word to select it, then drag the handles across lines, paragraphs, and scripts: 中文排版, שלום עולם, and back."
            }
            .lineSpacing(4)
            .paragraphSpacing(12)

            ATRParagraph {
                "The price "
                ATRText("¥1,299.00")
                    .font(.boldSystemFont(ofSize: size))
                    .foregroundColor(.systemPink)
                    .copyText("1299")
                " copies as a plain number, and the star "
                ATRImage(.resolved(star), size: .fixed(width: 20, height: 20))
                    .alignment(.center)
                    .copyText(":star:")
                " as its name. Both are selected as a whole."
            }
            .lineSpacing(4)
            .paragraphSpacing(12)

            ATRParagraph {
                "Interactive text such as "
                ATRText("this link")
                    .foregroundColor(.systemBlue)
                    .link(URL(string: "https://example.com")!)
                " keeps its own gestures: a selection cannot start on it but can be dragged across it."
            }
            .lineSpacing(4)
            .paragraphSpacing(12)

            ATRParagraph {
                "שלום עולם, זהו משפט בעברית שממשיך אל השורה הבאה כדי לבדוק את הבחירה."
            }
            .lineSpacing(4)
            .paragraphSpacing(12)

            for number in 1...24 {
                ATRParagraph {
                    "\(number). Holding a handle near the top or bottom edge scrolls and keeps extending the selection."
                }
                .lineSpacing(4)
                .paragraphSpacing(12)
            }
        }
        .font(.systemFont(ofSize: size))
        .foregroundColor(.label)
    }
}

extension SelectionViewController: ATRTextViewDelegate {
    func textViewDidChangeSelection(_ textView: ATRTextView) {
        updateStatus()
    }

    func textView(
        _ textView: ATRTextView,
        editMenuForTextIn range: NSRange,
        suggestedActions: [UIMenuElement]
    ) -> UIMenu? {
        let quote = UIAction(title: "Quote", image: UIImage(systemName: "text.quote")) { [weak self] _ in
            self?.statusLabel.text = "quoted: “\(textView.selectedText ?? "")”"
        }
        return UIMenu(children: suggestedActions + [quote])
    }

    // The demo reports links instead of leaving the app.
    func textView(_ textView: ATRTextView, didRecognize event: ATRInteractionEvent) {
        statusLabel.text = "opened “\(event.text)”"
    }

    func textView(_ textView: ATRTextView, shouldOpen url: URL, event: ATRInteractionEvent) -> Bool {
        false
    }
}
