import OathID
import SwiftUI

/// Shows the nodes of the current step. Each node gets an accessibility identifier from
/// its name, thus the UI tests find it: `input.<name>`, `button.<name>.<value>`,
/// `text.<name>`, `image.<name>.value` and `message.<key>`.
struct FlowSection: View {
  @EnvironmentObject private var model: AppModel
  let flow: Flow
  @State private var values: [String: String] = [:]
  @State private var checks: [String: Bool] = [:]

  var body: some View {
    Section {
      Text(flow.step?.name ?? "").accessibilityIdentifier("step")
      ForEach(flow.step?.messages ?? [], id: \.self) { message in
        MessageView(message: message)
      }
      ForEach(Array((flow.step?.nodes ?? []).enumerated()), id: \.offset) { _, node in
        nodeView(node)
        ForEach(node.messages, id: \.self) { message in
          MessageView(message: message)
        }
      }
      Button("Cancel the flow") { Task { await model.cancel() } }
        .accessibilityIdentifier("flow.cancel")
    } header: {
      Text("Flow \(flow.type.rawValue)")
    }
    .id(flow.step?.name ?? "")
  }

  @ViewBuilder
  private func nodeView(_ node: Node) -> some View {
    switch node {
    case .input(let input):
      if input.inputType == .checkbox {
        Toggle(input.label.text, isOn: binding(checkbox: input.name))
          .accessibilityIdentifier("input.\(input.name)")
      } else if input.inputType != .hidden {
        PlainTextField(
          placeholder: input.label.text, text: binding(input: input.name, initial: input.value),
          keyboardType: input.inputType == .email
            ? .emailAddress : input.inputType == .code ? .numberPad : .default,
          contentType: input.inputType == .code ? .oneTimeCode : nil
        )
        .accessibilityIdentifier("input.\(input.name)")
      }
    case .button(let button):
      Button(button.label.text) { Task { await submit(button) } }
        .accessibilityIdentifier("button.\(button.name).\(button.value)")
    case .text(let text):
      VStack(alignment: .leading) {
        Text(text.text.text).accessibilityIdentifier("text.\(text.name)")
        if let items = text.values {
          Text(items.joined(separator: "\n")).font(.body.monospaced())
            .accessibilityIdentifier("text.\(text.name).values")
        }
      }
    case .image(let image):
      VStack(alignment: .leading) {
        if let data = image.imageData, let picture = UIImage(data: data) {
          Image(uiImage: picture).interpolation(.none).resizable().frame(width: 160, height: 160)
            .accessibilityLabel(image.label.text)
        }
        if let value = image.value {
          Text(value).font(.body.monospaced()).textSelection(.enabled)
            .accessibilityIdentifier("image.\(image.name).value")
        }
      }
    case .passkey(let passkey):
      Button(passkey.label?.text ?? "Use a passkey") { Task { await model.passkey(passkey) } }
        .accessibilityIdentifier("passkey.\(passkey.name)")
    case .unknown:
      EmptyView()
    }
  }

  /// The values of the step: all inputs, the checkboxes, and the name and the value of
  /// the button.
  private func submit(_ button: ButtonNode) async {
    var submitted: SubmitValues = [:]
    for node in flow.step?.nodes ?? [] {
      guard case .input(let input) = node else { continue }
      if input.inputType == .checkbox {
        if checks[input.name] == true { submitted[input.name] = .bool(true) }
      } else if let value = values[input.name] ?? input.value, !value.isEmpty {
        submitted[input.name] = .string(value)
      }
    }
    submitted[button.name] = .string(button.value)
    await model.submit(submitted)
  }

  private func binding(input name: String, initial: String?) -> Binding<String> {
    Binding(get: { values[name] ?? initial ?? "" }, set: { values[name] = $0 })
  }

  private func binding(checkbox name: String) -> Binding<Bool> {
    Binding(get: { checks[name] ?? false }, set: { checks[name] = $0 })
  }
}

/// A message. The app uses the key for its own translations. This sample shows the
/// English default text.
struct MessageView: View {
  let message: OathID.Message

  var body: some View {
    Text(message.text)
      .foregroundColor(message.type == .error ? .red : message.type == .success ? .green : .secondary)
      .accessibilityIdentifier("message.\(message.key)")
  }
}
