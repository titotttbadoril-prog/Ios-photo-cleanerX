import Photos
import SwiftUI

enum SwipeAction { case delete, keep }

enum MediaFilter: String, CaseIterable, Identifiable {
    case all = "Всё", photos = "Фото", videos = "Видео"
    var id: String { rawValue }
}

struct Decision {
    let asset: PHAsset
    let action: SwipeAction
    let bytes: Int64
}

extension PHAsset {
    var fileSize: Int64 {
        PHAssetResource.assetResources(for: self).reduce(Int64(0)) { sum, r in
            sum + ((r.value(forKey: "fileSize") as? NSNumber)?.int64Value ?? 0)
        }
    }
}

func bytesString(_ b: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: b, countStyle: .file)
}

@MainActor
final class LibraryStore: ObservableObject {
    @Published var status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    @Published var filter: MediaFilter = .all { didSet { load() } }
    @Published var oldestFirst = true { didSet { load() } }
    @Published private(set) var queue: [PHAsset] = []
    @Published private(set) var history: [Decision] = []
    @Published private(set) var trash: [Decision] = []
    @Published private(set) var freed = Int64(UserDefaults.standard.integer(forKey: "freed"))
    @Published private(set) var deleting = false

    private var kept = Set(UserDefaults.standard.stringArray(forKey: "kept") ?? [])
    private let historyLimit = 500

    var hasAccess: Bool { status == .authorized || status == .limited }
    var trashBytes: Int64 { trash.reduce(0) { $0 + $1.bytes } }

    func requestAccess() async {
        status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        load()
    }

    func refreshStatus() {
        let s = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if s != status { status = s; load() }
    }

    func load() {
        guard hasAccess else { return }
        let opts = PHFetchOptions()
        opts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: oldestFirst)]
        let img = PHAssetMediaType.image.rawValue, vid = PHAssetMediaType.video.rawValue
        switch filter {
        case .all: opts.predicate = NSPredicate(format: "mediaType == %d || mediaType == %d", img, vid)
        case .photos: opts.predicate = NSPredicate(format: "mediaType == %d", img)
        case .videos: opts.predicate = NSPredicate(format: "mediaType == %d", vid)
        }
        let skip = kept.union(trash.map { $0.asset.localIdentifier })
        var items: [PHAsset] = []
        PHAsset.fetchAssets(with: opts).enumerateObjects { a, _, _ in
            if !skip.contains(a.localIdentifier) { items.append(a) }
        }
        queue = items
    }

    func swipe(_ action: SwipeAction) {
        guard !queue.isEmpty else { return }
        let asset = queue.removeFirst()
        let d = Decision(asset: asset, action: action, bytes: action == .delete ? asset.fileSize : 0)
        history.append(d)
        if history.count > historyLimit { history.removeFirst(history.count - historyLimit) }
        if action == .delete {
            trash.append(d)
        } else {
            kept.insert(asset.localIdentifier)
            saveKept()
        }
    }

    func undo() {
        guard let d = history.popLast() else { return }
        if d.action == .delete {
            trash.removeAll { $0.asset.localIdentifier == d.asset.localIdentifier }
        } else {
            kept.remove(d.asset.localIdentifier)
            saveKept()
        }
        queue.insert(d.asset, at: 0)
    }

    func emptyTrash() async {
        let batch = trash
        guard !batch.isEmpty, !deleting else { return }
        deleting = true
        defer { deleting = false }
        let assets = batch.map(\.asset) as NSArray
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.deleteAssets(assets)
            }
        } catch {
            return
        }
        let ids = Set(batch.map { $0.asset.localIdentifier })
        freed += batch.reduce(0) { $0 + $1.bytes }
        UserDefaults.standard.set(Int(freed), forKey: "freed")
        trash.removeAll { ids.contains($0.asset.localIdentifier) }
        history.removeAll { ids.contains($0.asset.localIdentifier) }
    }

    func resetProgress() {
        kept.removeAll()
        saveKept()
        history.removeAll { $0.action == .keep }
        load()
    }

    private func saveKept() {
        UserDefaults.standard.set(Array(kept), forKey: "kept")
    }
}
