import SwiftUI
import UIKit

/// 中文输入法安全的多行输入框：
/// - 实时暴露 `isComposing`（即 `markedTextRange != nil`），候选词选词期间绝不触发提前提交
/// - 键盘回车键只做换行，发送必须通过外部明确的「发送文字」按钮完成
struct ComposedTextInput: UIViewRepresentable {
    @Binding var text: String
    @Binding var isComposing: Bool
    @Binding var isFocused: Bool
    var placeholder: String = "输入中文或指令（回车仅换行）"
    var maxLength: Int = 2000

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> UITextView {
        let tv = UITextView()
        tv.delegate = context.coordinator
        tv.font = UIFont.preferredFont(forTextStyle: .body)
        tv.backgroundColor = .clear
        tv.textColor = .label
        tv.returnKeyType = .default
        tv.autocorrectionType = .default
        tv.autocapitalizationType = .none
        tv.isScrollEnabled = true
        tv.textContainerInset = UIEdgeInsets(top: 8, left: 6, bottom: 8, right: 6)
        tv.accessibilityIdentifier = "remoteTextInput"

        let placeholderLabel = UILabel()
        placeholderLabel.text = placeholder
        placeholderLabel.font = UIFont.preferredFont(forTextStyle: .body)
        placeholderLabel.textColor = .placeholderText
        placeholderLabel.translatesAutoresizingMaskIntoConstraints = false
        placeholderLabel.tag = 909
        tv.addSubview(placeholderLabel)
        NSLayoutConstraint.activate([
            placeholderLabel.leadingAnchor.constraint(equalTo: tv.leadingAnchor, constant: 11),
            placeholderLabel.topAnchor.constraint(equalTo: tv.topAnchor, constant: 8),
            placeholderLabel.trailingAnchor.constraint(lessThanOrEqualTo: tv.trailingAnchor, constant: -10)
        ])
        return tv
    }

    func updateUIView(_ tv: UITextView, context: Context) {
        context.coordinator.parent = self
        // 仅在非选词组合状态且内容不同时同步回写，避免打断中文拼音输入法
        if tv.markedTextRange == nil && tv.text != text {
            tv.text = text
        }
        if let ph = tv.viewWithTag(909) {
            ph.isHidden = !tv.text.isEmpty || tv.markedTextRange != nil
        }
        if isFocused && !tv.isFirstResponder {
            tv.becomeFirstResponder()
        } else if !isFocused && tv.isFirstResponder {
            tv.resignFirstResponder()
        }
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: ComposedTextInput

        init(_ parent: ComposedTextInput) {
            self.parent = parent
        }

        func textViewDidBeginEditing(_ textView: UITextView) {
            DispatchQueue.main.async { [weak self] in
                self?.parent.isFocused = true
            }
        }

        func textViewDidEndEditing(_ textView: UITextView) {
            DispatchQueue.main.async { [weak self] in
                self?.parent.isFocused = false
                self?.parent.isComposing = false
            }
        }

        func textViewDidChange(_ textView: UITextView) {
            let composing = textView.markedTextRange != nil
            if let ph = textView.viewWithTag(909) {
                ph.isHidden = !textView.text.isEmpty || composing
            }
            if !composing, let current = textView.text, current.utf16.count > parent.maxLength {
                textView.text = String(current.prefix(parent.maxLength))
            }
            let updatedText = textView.text ?? ""
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.parent.isComposing = composing
                if !composing {
                    self.parent.text = updatedText
                }
            }
        }
    }
}
