import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var store: LibraryStore
    @State private var offset: CGSize = .zero
    @State private var flinging = false

    var body: some View {
        VStack(spacing: 12) {
            if store.hasAccess {
                header
                deck
                controls
            } else {
                accessView
            }
        }
        .padding()
        .task { store.load() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            store.refreshStatus()
        }
    }

    private var header: some View {
        VStack(spacing: 8) {
            HStack {
                Picker("", selection: $store.filter) {
                    ForEach(MediaFilter.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                Menu {
                    Toggle("Сначала старые", isOn: $store.oldestFirst)
                    Button("Сбросить пропущенные", role: .destructive) { store.resetProgress() }
                } label: {
                    Image(systemName: "ellipsis.circle").font(.title2)
                }
            }
            HStack {
                Label("Осталось \(store.queue.count)", systemImage: "photo.stack")
                Spacer()
                Label("Освобождено \(bytesString(store.freed))", systemImage: "leaf")
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
    }

    private var deck: some View {
        ZStack {
            if store.queue.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "checkmark.seal").font(.system(size: 56))
                    Text("Всё просмотрено")
                }
                .foregroundStyle(.secondary)
            }
            ForEach(Array(store.queue.prefix(2).enumerated()), id: \.element.localIdentifier) { i, asset in
                CardView(asset: asset, isTop: i == 0, offset: i == 0 ? offset : .zero)
                    .scaleEffect(i == 0 ? 1 : 0.94)
                    .zIndex(i == 0 ? 1 : 0)
                    .gesture(drag, including: i == 0 ? .all : .none)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var drag: some Gesture {
        DragGesture()
            .onChanged { if !flinging { offset = $0.translation } }
            .onEnded { v in
                if v.translation.width < -110 {
                    fling(.delete)
                } else if v.translation.width > 110 {
                    fling(.keep)
                } else {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { offset = .zero }
                }
            }
    }

    private var controls: some View {
        VStack(spacing: 12) {
            HStack(spacing: 28) {
                circleButton("xmark", .red) { fling(.delete) }
                    .disabled(store.queue.isEmpty)
                circleButton("arrow.uturn.backward", .yellow, small: true) { store.undo() }
                    .disabled(store.history.isEmpty)
                circleButton("checkmark", .green) { fling(.keep) }
                    .disabled(store.queue.isEmpty)
            }
            .disabled(flinging)

            Button {
                Task { await store.emptyTrash() }
            } label: {
                Label(store.trash.isEmpty ? "Корзина пуста"
                      : "Удалить \(store.trash.count) · \(bytesString(store.trashBytes))",
                      systemImage: "trash")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .controlSize(.large)
            .disabled(store.trash.isEmpty || store.deleting)
        }
    }

    private var accessView: some View {
        VStack(spacing: 16) {
            Image(systemName: "photo.on.rectangle.angled").font(.system(size: 56))
            Text("Нужен доступ к фото и видео").font(.headline)
            if store.status == .notDetermined {
                Button("Разрешить") { Task { await store.requestAccess() } }
                    .buttonStyle(.borderedProminent)
            } else {
                Button("Открыть настройки") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .frame(maxHeight: .infinity)
    }

    private func circleButton(_ icon: String, _ color: Color, small: Bool = false,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: small ? 20 : 28, weight: .bold))
                .frame(width: small ? 52 : 68, height: small ? 52 : 68)
                .background(color.opacity(0.18), in: Circle())
                .foregroundStyle(color)
        }
    }

    private func fling(_ action: SwipeAction) {
        guard !store.queue.isEmpty, !flinging else { return }
        flinging = true
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        withAnimation(.easeIn(duration: 0.2)) {
            offset = CGSize(width: action == .delete ? -700 : 700, height: offset.height)
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 200_000_000)
            var t = Transaction()
            t.disablesAnimations = true
            withTransaction(t) {
                store.swipe(action)
                offset = .zero
            }
            flinging = false
        }
    }
}
