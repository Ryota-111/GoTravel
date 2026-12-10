import Combine
import SwiftUI

/// フォトマップの写真を、確認なしですぐ消して「元に戻す」を出す（4.2）。
///
/// それまでは「この写真を削除しますか？」の確認が、押したボタンのすぐそば（画面の下の端）に小さく出て押しにくかった。
/// 消すとすぐ並びから外し、5秒のあいだ「元に戻す」を出す。ファイルを本当に消すのは、そのあと
///（続けて別の写真を消したとき・画面を閉じたときも、前の分はそこで消す）
@MainActor
final class PhotoMapUndo: ObservableObject {
    static let shared = PhotoMapUndo()

    struct Pending {
        let albumId: String
        let removed: [(fileName: String, index: Int)]
        let id = UUID()
    }

    @Published private(set) var pending: Pending?
    private var timer: Task<Void, Never>?

    private init() {
        // アプリを閉じたら、待たずに消す（終了されてファイルだけ残らないように）
        NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification,
                                               object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { PhotoMapUndo.shared.commit() }
        }
    }

    func delete(_ fileNames: [String], from albumId: String) {
        commit()
        let removed = AlbumManager.shared.detachPhotoMapPhotos(fileNames, from: albumId)
        guard !removed.isEmpty else { return }
        let item = Pending(albumId: albumId, removed: removed)
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { pending = item }
        timer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled, self?.pending?.id == item.id else { return }
            self?.commit()
        }
    }

    func undo() {
        guard let pending else { return }
        timer?.cancel()
        AlbumManager.shared.reattachPhotoMapPhotos(pending.removed, to: pending.albumId)
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { self.pending = nil }
    }

    /// ファイルを本当に消す（並びにもう無いものだけ）
    func commit() {
        timer?.cancel()
        guard let pending else { return }
        let still = Set(AlbumManager.shared.albums.flatMap(\.photoFileNames))
        for entry in pending.removed where !still.contains(entry.fileName) {
            JapanPhotoManager.shared.removeFile(entry.fileName)
        }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { self.pending = nil }
    }
}

/// 「写真を削除しました　元に戻す」の帯
struct PhotoMapUndoBanner: View {
    @ObservedObject private var undo = PhotoMapUndo.shared

    var body: some View {
        if let pending = undo.pending {
            HStack(spacing: 14) {
                Image(systemName: "trash")
                    .foregroundColor(.white.opacity(0.8))
                Text(pending.removed.count == 1 ? String(localized: "写真を削除しました")
                                                : String(localized: "\(pending.removed.count)枚の写真を削除しました"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.white)
                Spacer(minLength: 8)
                Button {
                    undo.undo()
                } label: {
                    Text("元に戻す")
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(.black)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .background(Capsule().fill(Color.white))
                }
                .buttonStyle(.plain)
            }
            .padding(.leading, 18)
            .padding(.trailing, 8)
            .padding(.vertical, 8)
            .background(Capsule().fill(Color(white: 0.15).opacity(0.95)))
            .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
            .padding(.horizontal, 16)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .accessibilityElement(children: .combine)
            .accessibilityAction(named: Text("元に戻す")) { undo.undo() }
        }
    }
}
