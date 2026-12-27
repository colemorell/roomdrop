import SwiftUI
import UIKit

struct RoomDropMeasuredTextEditor: UIViewRepresentable {
    @Binding var text: String
    var width: CGFloat
    @Binding var height: CGFloat
    var minHeight: CGFloat = 120

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text, height: $height, minHeight: minHeight)
    }

    func makeUIView(context: Context) -> UITextView {
        let tv = UITextView()
        tv.font = UIFont.preferredFont(forTextStyle: .body)
        tv.textColor = UIColor.label
        tv.backgroundColor = .clear
        tv.isScrollEnabled = false
        tv.textContainerInset = UIEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
        tv.textContainer.lineFragmentPadding = 0
        tv.textContainer.widthTracksTextView = true
        tv.delegate = context.coordinator
        tv.adjustsFontForContentSizeCategory = true
        tv.keyboardDismissMode = .interactive
        tv.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        tv.text = text
        return tv
    }

    func updateUIView(_ uiView: UITextView, context: Context) {
        context.coordinator.minHeight = minHeight
        context.coordinator.width = width
        if uiView.text != text {
            uiView.text = text
        }
        context.coordinator.recalculateHeight(uiView)
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var text: Binding<String>
        var height: Binding<CGFloat>
        var minHeight: CGFloat = 120
        var width: CGFloat = 0

        init(text: Binding<String>, height: Binding<CGFloat>, minHeight: CGFloat) {
            self.text = text
            self.height = height
            self.minHeight = minHeight
        }

        func textViewDidChange(_ textView: UITextView) {
            text.wrappedValue = textView.text ?? ""
            recalculateHeight(textView)
        }

        func recalculateHeight(_ textView: UITextView) {
            let w = max(width, 1)
            textView.bounds = CGRect(x: 0, y: 0, width: w, height: 1)
            textView.layoutIfNeeded()
            let fitted = textView.sizeThatFits(CGSize(width: w, height: .greatestFiniteMagnitude))
            let h = max(minHeight, ceil(fitted.height))
            if abs(height.wrappedValue - h) > 0.5 {
                DispatchQueue.main.async { [weak self] in
                    self?.height.wrappedValue = h
                }
            }
        }
    }
}
