import SwiftUI

struct ChatHistoryDrawer: View {
    let snapshot: LedgerSnapshot
    let drafts: [UUID: String]
    let close: () -> Void
    let newChat: () -> Void
    let select: (UUID) -> Void
    let rename: (UUID, String) -> Void
    let about: () -> Void
    @State private var search = ""
    @State private var renaming: ChatSummary?
    @State private var name = ""
    @FocusState private var searching: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        GeometryReader { area in
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Chats").font(.journal(.title)).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button(action: close) {
                        Image(systemName: "xmark").font(.body.weight(.medium))
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Close history")
                }
                .padding(.leading, 10)
                searchBar
                if search.isEmpty {
                    Button(action: newChat) {
                        Label("New chat", systemImage: "square.and.pencil")
                            .font(.body.weight(.medium))
                            .foregroundStyle(Color.accentColor)
                            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                            .padding(.horizontal, 12).contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("historyNewChat")
                }
                Rectangle().fill(Color.journalRule).frame(height: 1)
                chatList
                if !searching {
                    Rectangle().fill(Color.journalRule).frame(height: 1)
                    Button(action: about) {
                        HStack(spacing: 10) {
                            Image(systemName: "gearshape")
                            Text("Ledger settings")
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption.weight(.medium)).foregroundStyle(Color.journalMuted)
                        }
                        .padding(.horizontal, 10)
                        .frame(minHeight: 48).contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("chatSettings")
                }
            }
            .padding(.horizontal, 12).padding(.top, 4)
            .frame(width: min(380, area.size.width * 0.88), height: area.size.height, alignment: .top)
            .foregroundStyle(Color.daybookInk)
            .background(Color.chatCanvas.ignoresSafeArea())
            .buttonStyle(.plain)
            .accessibilityAction(.escape, close)
            .simultaneousGesture(DragGesture(minimumDistance: 32).onEnded { drag in
                if drag.translation.width < -60, abs(drag.translation.height) < 48 { close() }
            })
        }
        .alert("Rename chat", isPresented: Binding(
            get: { renaming != nil }, set: { if !$0 { renaming = nil } }
        ), presenting: renaming) { chat in
            TextField("Chat name", text: $name)
            Button("Cancel", role: .cancel) {}
            Button("Save") { rename(chat.id, name) }
                .disabled(LedgerChat.title(name).isEmpty || name.count > 80)
        } message: { _ in
            Text("Choose a name up to 80 characters long.")
        }
    }

    private var searchBar: some View {
        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass").foregroundStyle(Color.journalMuted)
            TextField("Search chats", text: $search)
                .focused($searching)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .accessibilityIdentifier("chatSearch")
            if !search.isEmpty {
                Button { search = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Color.journalMuted)
                        .frame(width: 38, height: 44)
                }
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.leading, 13).padding(.trailing, 4)
        .frame(minHeight: 44)
        .background(Color.chatSurface, in: RoundedRectangle(cornerRadius: 9))
        .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(Color.journalLeader).allowsHitTesting(false) }
    }

    private var chatList: some View {
        let chats = snapshot.chatHistory(matching: search)
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 4) {
                Text(search.isEmpty ? "Recent" : "Results")
                    .font(.journalMeta(.caption)).tracking(0.8).textCase(.uppercase)
                    .foregroundStyle(Color.accentColor)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                if chats.isEmpty {
                    Text("No matching chats").foregroundStyle(Color.journalMuted)
                        .frame(maxWidth: .infinity).padding(.top, 32)
                }
                ForEach(chats) { chat in
                    row(chat)
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .frame(maxHeight: .infinity)
    }

    private func row(_ chat: ChatSummary) -> some View {
        let active = chat.id == snapshot.activeChatID
        let unsent = drafts[chat.id]
        return HStack(spacing: 0) {
            Button { select(chat.id) } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: chat.title)
                        .font(.journal(.title3)).foregroundStyle(Color.daybookInk)
                        .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                    if let unsent, search.isEmpty {
                        Text("Draft · \(unsent)").lineLimit(1)
                            .font(.footnote).foregroundStyle(Color.journalBody)
                    } else if let preview = chat.preview {
                        Text(verbatim: preview).lineLimit(1)
                            .font(.footnote).foregroundStyle(Color.journalBody)
                    }
                    if chat.pending > 0 {
                        Text("\(chat.pending) pending").font(.caption.weight(.medium)).foregroundStyle(Color.journalPending)
                    } else if let day = chat.day, chat.preview == nil && unsent == nil {
                        Text(dayLabel(day, today: PurchaseDay.key(Date()))).font(.caption).foregroundStyle(Color.journalMuted)
                    }
                }
                .multilineTextAlignment(.leading)
                .padding(.vertical, 10)
                .padding(.leading, 12)
                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                .contentShape(Rectangle())
            }
            .accessibilityAddTraits(active ? .isSelected : [])
            .accessibilityIdentifier("chatRow-\(chat.id)")
            Menu {
                Button("Rename", systemImage: "pencil") {
                    searching = false
                    name = chat.title
                    renaming = chat
                }
                if chat.hasCustomTitle {
                    Button("Use automatic name", systemImage: "arrow.uturn.backward") { rename(chat.id, "") }
                }
            } label: {
                Image(systemName: "ellipsis").foregroundStyle(Color.journalMuted).frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Options for \(chat.title)")
        }
        .background(active ? Color.chatSurface : Color.clear, in: RoundedRectangle(cornerRadius: 9))
        .overlay {
            RoundedRectangle(cornerRadius: 9)
                .strokeBorder(active ? Color.journalAccent.opacity(0.5) : Color.clear)
                .allowsHitTesting(false)
        }
    }
}
