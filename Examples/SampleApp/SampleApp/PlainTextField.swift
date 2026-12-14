import SwiftUI
import UIKit

/// A text field without autocorrection, spell check and inline predictions. An inline
/// prediction can add a part of an address that the person typed before, thus the field
/// would get an incorrect identifier.
struct PlainTextField: UIViewRepresentable {
  let placeholder: String
  @Binding var text: String
  var keyboardType: UIKeyboardType = .default
  var contentType: UITextContentType?

  func makeUIView(context: Context) -> UITextField {
    let field = UITextField()
    field.placeholder = placeholder
    field.autocorrectionType = .no
    field.autocapitalizationType = .none
    field.spellCheckingType = .no
    field.smartInsertDeleteType = .no
    field.smartQuotesType = .no
    field.smartDashesType = .no
    if #available(iOS 17.0, *) {
      field.inlinePredictionType = .no
    }
    field.keyboardType = keyboardType
    field.textContentType = contentType
    field.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)
    // A "Done" button above the keyboard: the number pad has no return key.
    let toolbar = UIToolbar()
    let done = UIBarButtonItem(
      title: "Done", style: .done, target: field, action: #selector(UIResponder.resignFirstResponder))
    done.accessibilityIdentifier = "keyboard.done"
    toolbar.items = [UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil), done]
    toolbar.sizeToFit()
    field.inputAccessoryView = toolbar
    field.setContentHuggingPriority(.defaultLow, for: .horizontal)
    return field
  }

  func updateUIView(_ field: UITextField, context: Context) {
    if field.text != text {
      field.text = text
    }
  }

  func makeCoordinator() -> Coordinator {
    Coordinator(text: $text)
  }

  final class Coordinator: NSObject {
    var text: Binding<String>

    init(text: Binding<String>) {
      self.text = text
    }

    @MainActor @objc func changed(_ field: UITextField) {
      text.wrappedValue = field.text ?? ""
    }
  }
}
