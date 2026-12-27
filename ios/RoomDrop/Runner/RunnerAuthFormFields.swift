import SwiftUI
import UIKit

struct RoomDropRunnerOTPField: View {
    @Binding var otp: String
    var isFocused: FocusState<Bool>.Binding

    var body: some View {
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(RoomDropTheme.background)
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(RoomDropTheme.primaryLabel.opacity(0.5), lineWidth: RoomDropTheme.cardStrokeLineWidth)
            RoomDropRunnerOTPTextFieldRepresentable(
                text: $otp,
                placeholder: "Enter code",
                isFocused: isFocused.wrappedValue,
                onFocusChange: { isFocused.wrappedValue = $0 }
            )
            .padding(.horizontal, 16)
        }
        .frame(height: 60)
    }
}

private struct RoomDropRunnerOTPTextFieldRepresentable: UIViewRepresentable {
    @Binding var text: String
    var placeholder: String
    var isFocused: Bool
    var onFocusChange: (Bool) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> UITextField {
        let field = UITextField()
        field.delegate = context.coordinator
        context.coordinator.field = field
        field.font = .systemFont(ofSize: 22, weight: .semibold)
        field.textColor = .black
        field.textAlignment = .center
        field.placeholder = placeholder
        field.keyboardType = .numberPad
        field.textContentType = .oneTimeCode
        field.autocorrectionType = .no
        field.autocapitalizationType = .none
        field.borderStyle = .none
        field.backgroundColor = .clear
        field.addTarget(context.coordinator, action: #selector(Coordinator.textDidChange(_:)), for: .editingChanged)
        return field
    }

    func updateUIView(_ field: UITextField, context: Context) {
        context.coordinator.parent = self
        let filtered = String(text.filter(\.isNumber).prefix(6))
        if field.text != filtered { field.text = filtered }
        if isFocused, !field.isFirstResponder {
            DispatchQueue.main.async { field.becomeFirstResponder() }
        }
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: RoomDropRunnerOTPTextFieldRepresentable
        weak var field: UITextField?

        init(_ parent: RoomDropRunnerOTPTextFieldRepresentable) {
            self.parent = parent
        }

        @objc func textDidChange(_ textField: UITextField) {
            let digits = String((textField.text ?? "").filter(\.isNumber).prefix(6))
            if textField.text != digits { textField.text = digits }
            if parent.text != digits { parent.text = digits }
        }

        func textFieldDidBeginEditing(_ textField: UITextField) {
            parent.onFocusChange(true)
        }

        func textFieldDidEndEditing(_ textField: UITextField) {
            parent.onFocusChange(false)
        }

        func textField(_ textField: UITextField, shouldChangeCharactersIn range: NSRange, replacementString string: String) -> Bool {
            if string.count > 1 { return true }
            if string.isEmpty { return true }
            let current = textField.text ?? ""
            return string.allSatisfy(\.isNumber) && current.count < 6
        }
    }
}

struct RoomDropRunnerInlineSpinner: View {
    enum Palette {
        case onCTA
        case brand
    }

    var palette: Palette = .onCTA
    @State private var animating = false

    private var trackColor: Color {
        switch palette {
        case .onCTA: Color.white.opacity(0.35)
        case .brand: RoomDropTheme.cta.opacity(0.25)
        }
    }

    private var arcColor: Color {
        switch palette {
        case .onCTA: Color.white
        case .brand: RoomDropTheme.cta
        }
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(trackColor, lineWidth: 3)
            Circle()
                .trim(from: 0, to: 0.72)
                .stroke(arcColor, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(animating ? 360 : 0))
                .animation(.linear(duration: 1).repeatForever(autoreverses: false), value: animating)
        }
        .frame(width: 22, height: 22)
        .onAppear { animating = true }
    }
}
