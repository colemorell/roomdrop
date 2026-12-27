import Combine
import FirebaseAuth
import FirebaseDatabase
import SwiftUI

enum OrderChatOutgoing {
    static func send(orderId: String, text: String, completion: @escaping (Error?) -> Void) {
        guard let uid = Auth.auth().currentUser?.uid else { completion(nil); return }
        let child = Database.database()
            .reference()
            .child("orderChats/\(orderId)/messages")
            .childByAutoId()
        let payload: [String: Any] = [
            "senderUid": uid,
            "text": text,
            "createdAt": ServerValue.timestamp(),
        ]
        child.setValue(payload) { error, _ in completion(error) }
    }
}

struct ChatMessage: Identifiable {
    let id: String
    let text: String
    let isFromMe: Bool
    let createdAt: Double
}

final class OrderChatStore: ObservableObject {
    @Published private(set) var messages: [ChatMessage] = []

    private let orderId: String
    private var ref: DatabaseReference?
    private var handle: DatabaseHandle?

    init(orderId: String) {
        self.orderId = orderId
    }

    func startListening() {
        let r = Database.database()
            .reference()
            .child("orderChats/\(orderId)/messages")
        ref = r
        handle = r.queryLimited(toLast: 200).observe(.value) { [weak self] snapshot in
            guard let self else { return }
            let myUid = Auth.auth().currentUser?.uid ?? ""
            var msgs: [ChatMessage] = []
            for child in snapshot.children {
                guard let snap = child as? DataSnapshot,
                      let dict = snap.value as? [String: Any],
                      let text = dict["text"] as? String,
                      let senderUid = dict["senderUid"] as? String
                else { continue }
                let createdAt = (dict["createdAt"] as? Double) ?? 0
                msgs.append(ChatMessage(
                    id: snap.key,
                    text: text,
                    isFromMe: senderUid == myUid,
                    createdAt: createdAt
                ))
            }
            msgs.sort { $0.createdAt < $1.createdAt }
            DispatchQueue.main.async { self.messages = msgs }
        }
    }

    func stopListening() {
        if let r = ref, let h = handle { r.removeObserver(withHandle: h) }
        ref = nil
        handle = nil
    }
}

struct OrderChatSheet: View {
    let orderId: String
    var recipientName: String? = nil

    @StateObject private var chatStore: OrderChatStore
    @State private var draft = ""
    @State private var isSending = false

    private let maxCharacters = 280

    private var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isSending
    }

    init(orderId: String, recipientName: String? = nil) {
        self.orderId = orderId
        self.recipientName = recipientName
        _chatStore = StateObject(wrappedValue: OrderChatStore(orderId: orderId))
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(chatStore.messages) { msg in
                        bubble(msg).id(msg.id)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .onChange(of: chatStore.messages.count) { _, _ in
                if let last = chatStore.messages.last?.id {
                    withAnimation { proxy.scrollTo(last, anchor: .bottom) }
                }
            }
        }
        .background(RoomDropTheme.background)
        .safeAreaInset(edge: .bottom, spacing: 0) { composer }
        .navigationTitle("Messages")
        .navigationBarTitleDisplayMode(.inline)
        .task { chatStore.startListening() }
        .onDisappear { chatStore.stopListening() }
    }

    @ViewBuilder
    private func bubble(_ msg: ChatMessage) -> some View {
        HStack {
            if msg.isFromMe { Spacer(minLength: 40) }
            Text(msg.text)
                .font(.body)
                .foregroundStyle(RoomDropTheme.primaryLabel)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(msg.isFromMe ? RoomDropTheme.cta.opacity(0.15) : RoomDropTheme.groupedFill)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            if !msg.isFromMe { Spacer(minLength: 40) }
        }
        .frame(maxWidth: .infinity, alignment: msg.isFromMe ? .trailing : .leading)
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 0) {
            TextField(recipientName.map { "Message \($0)" } ?? "Message your runner", text: $draft, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.body)
                .lineLimit(1...5)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity)
                .onChange(of: draft) { _, newValue in
                    if newValue.count > maxCharacters {
                        draft = String(newValue.prefix(maxCharacters))
                    }
                }

            Button {
                let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return }
                draft = ""
                isSending = true
                OrderChatOutgoing.send(orderId: orderId, text: trimmed) { _ in
                    Task { @MainActor in isSending = false }
                }
            } label: {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 30))
                    .symbolRenderingMode(.monochrome)
                    .foregroundStyle(canSend ? RoomDropTheme.cta : Color.secondary.opacity(0.4))
            }
            .buttonStyle(.plain)
            .disabled(!canSend)
            .padding(.trailing, 12)
            .padding(.bottom, 7)
            .accessibilityLabel("Send")
        }
        .glassEffect(in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}
