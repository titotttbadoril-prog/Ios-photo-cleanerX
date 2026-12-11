import SwiftUI
import Photos
import AVFoundation

struct CardView: View {
    let asset: PHAsset
    let isTop: Bool
    let offset: CGSize

    @State private var image: UIImage?
    @State private var player: AVPlayer?
    @State private var size = ""
    @State private var muted = true

    var body: some View {
        ZStack(alignment: .bottom) {
            Color(white: 0.1)
            Group {
                if let player {
                    PlayerView(player: player)
                } else if let image {
                    Image(uiImage: image).resizable().scaledToFit()
                } else {
                    ProgressView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack(spacing: 6) {
                if asset.mediaType == .video {
                    Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    Text(duration)
                }
                Spacer()
                Text(asset.creationDate?.formatted(date: .abbreviated, time: .omitted) ?? "")
                Text("· \(size)")
            }
            .font(.footnote.weight(.medium))
            .padding(10)
            .background(.ultraThinMaterial)
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(alignment: .topLeading) { stamp("ОСТАВИТЬ", .green, -15).opacity(max(0, min(1, Double(offset.width) / 100.0))) }
        .overlay(alignment: .topTrailing) { stamp("УДАЛИТЬ", .red, 15).opacity(max(0, min(1, -Double(offset.width) / 100.0))) }
        .offset(offset)
        .rotationEffect(.degrees(Double(offset.width) / 22.0))
        .onTapGesture {
            guard let player else { return }
            player.isMuted.toggle()
            muted = player.isMuted
        }
        .task(id: asset.localIdentifier) { loadImage() }
        .task(id: isTop) { loadVideo() }
        .onDisappear { player?.pause() }
    }

    private var duration: String {
        let s = Int(asset.duration)
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    private func stamp(_ text: String, _ color: Color, _ angle: Double) -> some View {
        Text(text)
            .font(.title.weight(.heavy))
            .foregroundStyle(color)
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(color, lineWidth: 4))
            .rotationEffect(.degrees(angle))
            .padding(24)
    }

    private func loadImage() {
        size = bytesString(asset.fileSize)
        let o = PHImageRequestOptions()
        o.deliveryMode = .opportunistic
        o.isNetworkAccessAllowed = true
        PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: 1400, height: 1400),
                                              contentMode: .aspectFit, options: o) { img, _ in
            guard let img else { return }
            Task { @MainActor in image = img }
        }
    }

    private func loadVideo() {
        guard isTop, asset.mediaType == .video else { player?.pause(); return }
        if let player { player.play(); return }
        let o = PHVideoRequestOptions()
        o.isNetworkAccessAllowed = true
        o.deliveryMode = .automatic
        PHImageManager.default().requestPlayerItem(forVideo: asset, options: o) { item, _ in
            guard let item else { return }
            Task { @MainActor in
                let p = AVPlayer(playerItem: item)
                p.isMuted = muted
                player = p
                p.play()
            }
        }
    }
}

final class PlayerUIView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

struct PlayerView: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerUIView {
        let v = PlayerUIView()
        v.playerLayer.videoGravity = .resizeAspect
        v.playerLayer.player = player
        v.isUserInteractionEnabled = false
        return v
    }

    func updateUIView(_ v: PlayerUIView, context: Context) {
        v.playerLayer.player = player
    }
}
