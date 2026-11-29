import SwiftUI

struct Volume: Identifiable, Hashable, Sendable {
	let url: URL
	let name: String
	let total: Int64
	let free: Int64
	var id: URL { url }
	static func all() -> [Volume] {
		let keys: [URLResourceKey] = [.volumeNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityKey]
		let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []
		return urls.compactMap { url in
			guard let v = try? url.resourceValues(forKeys: Set(keys)) else { return nil }
			return Volume(url: url, name: v.volumeName ?? url.path, total: Int64(v.volumeTotalCapacity ?? 0), free: Int64(v.volumeAvailableCapacity ?? 0))
		}
	}
}

extension Int64 {
	var bytes: String { formatted(.byteCount(style: .file)) }
}

@MainActor @Observable final class Model {
	var volumes = Volume.all()
	var selection: Volume.ID? = URL(filePath: "/")
	var root: Node?
	var scanning = false
	var scanned = 0
	var fraction = 0.0
	var rootURL = URL(filePath: "/")
	var currentPath = ""
	private var progress: ScanProgress?
	private static let pollInterval = Duration.milliseconds(250)
	// Used space includes snapshots and other APFS volumes the scan never sees, so never claim done early.
	private static let maxFraction = 0.99
	func refresh() {
		volumes = Volume.all()
		if !volumes.contains(where: { $0.id == selection }) { selection = volumes.first?.id }
	}

	func go() async {
		guard let volume = volumes.first(where: { $0.id == selection }) else { return }
		let p = ScanProgress()
		progress = p
		scanned = 0
		fraction = 0
		currentPath = ""
		rootURL = volume.url
		scanning = true
		let used = Double(max(volume.total - volume.free, 1))
		let poll = Task {
			while !Task.isCancelled {
				scanned = p.count.load(ordering: .relaxed)
				fraction = min(Double(p.bytes.load(ordering: .relaxed)) / used, Self.maxFraction)
				currentPath = p.path.withLock { $0 }
				try? await Task.sleep(for: Self.pollInterval)
			}
		}
		root = await Task.detached(priority: .userInitiated) { Scanner.scan(volume.url.path, name: volume.name, progress: p) }.value
		poll.cancel()
		scanning = false
		if let root { AccessibilityNotification.Announcement("Scan complete. \(root.size.bytes) in \(root.count.formatted()) files.").post() }
	}

	func stop() {
		progress?.cancelled.store(true, ordering: .relaxed)
	}

	func showInFinder(_ node: Node) {
		NSWorkspace.shared.activateFileViewerSelecting([node.url(under: rootURL)])
	}

	func copyPath(_ node: Node) {
		NSPasteboard.general.clearContents()
		NSPasteboard.general.setString(node.url(under: rootURL).path, forType: .string)
		AccessibilityNotification.Announcement("Path copied").post()
	}
}
