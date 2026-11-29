import Foundation
import Synchronization

final class Node: Identifiable, Hashable, @unchecked Sendable {
	let name: String
	let isDir: Bool
	var size: Int64 = 0
	var count = 0
	var share = 0.0
	var kids: [Node] = []
	// Parents own their kids, so the back link can skip weak's per-object side table cost.
	unowned(unsafe) var parent: Node?
	var children: [Node]? { kids.isEmpty ? nil : kids }
	var id: Node { self }
	init(name: String, isDir: Bool, parent: Node?) {
		self.name = name
		self.isDir = isDir
		self.parent = parent
	}

	static func == (a: Node, b: Node) -> Bool { a === b }

	func hash(into h: inout Hasher) { h.combine(ObjectIdentifier(self)) }

	func url(under root: URL) -> URL {
		var names: [String] = []
		var n = self
		while let p = n.parent {
			names.append(n.name)
			n = p
		}
		return names.reversed().reduce(root) { $0.appending(component: $1) }
	}
}

final class ScanProgress: Sendable {
	let count = Atomic<Int>(0)
	let bytes = Atomic<Int64>(0)
	let cancelled = Atomic<Bool>(false)
	let path = Mutex("")
}

enum Scanner {
	private static let nameOffset = MemoryLayout<FTSENT>.offset(of: \.fts_name)!
	private static let progressStride = 4096
	// On the boot volume, user data lives on a separate APFS Data volume reached through firmlinks (/Users, /Applications, ...).
	// Allow that device, but skip its real mount point so nothing is counted twice.
	private static let dataVolume = "/System/Volumes/Data"
	static func scan(_ root: String, name: String, progress: ScanProgress) -> Node? {
		var devices: Set<dev_t> = [device(root)]
		if root == "/" { devices.insert(device(dataVolume)) }
		var paths: [UnsafeMutablePointer<CChar>?] = [strdup(root), nil]
		defer { free(paths[0]) }
		guard let fts = fts_open(&paths, FTS_PHYSICAL | FTS_NOCHDIR, nil) else { return nil }
		defer { fts_close(fts) }
		var stack: [Node] = []
		var top: Node?
		var seen = 0
		var seenBytes: Int64 = 0
		while let e = fts_read(fts) {
			seen += 1
			if seen % progressStride == 0 {
				if progress.cancelled.load(ordering: .relaxed) { return nil }
				progress.count.store(seen, ordering: .relaxed)
				progress.bytes.store(seenBytes, ordering: .relaxed)
			}
			switch Int32(e.pointee.fts_info) {
			case FTS_D:
				let path = String(cString: e.pointee.fts_path)
				if path == dataVolume || !devices.contains(e.pointee.fts_statp.pointee.st_dev) {
					fts_set(fts, e, FTS_SKIP)
					continue
				}
				progress.path.withLock { $0 = path }
				let n = Node(name: top == nil ? name : entryName(e), isDir: true, parent: stack.last)
				stack.last?.kids.append(n)
				stack.append(n)
				top = top ?? n
				e.pointee.fts_pointer = Unmanaged.passUnretained(n).toOpaque()
			case FTS_DP, FTS_DNR, FTS_ERR:
				// An unreadable directory comes back as DNR/ERR in place of DP, so close whatever this entry opened.
				guard e.pointee.fts_pointer != nil else { continue }
				let n = stack.removeLast()
				n.kids.sort { $0.size > $1.size }
				for k in n.kids { k.share = n.size > 0 ? Double(k.size) / Double(n.size) : 0 }
				stack.last?.size += n.size
				stack.last?.count += n.count
			case FTS_F, FTS_SL, FTS_SLNONE, FTS_DEFAULT:
				guard let parent = stack.last else { continue }
				let n = Node(name: entryName(e), isDir: false, parent: parent)
				// Allocated blocks, so sparse files and APFS compression show real disk use.
				n.size = Int64(e.pointee.fts_statp.pointee.st_blocks) * 512
				n.count = 1
				seenBytes += n.size
				parent.kids.append(n)
				parent.size += n.size
				parent.count += 1
			default:
				continue
			}
		}
		top?.share = 1
		return top
	}

	private static func device(_ path: String) -> dev_t {
		var s = stat()
		return lstat(path, &s) == 0 ? s.st_dev : 0
	}

	// fts_name is a C flexible array member, so read it straight from the entry's memory.
	private static func entryName(_ e: UnsafeMutablePointer<FTSENT>) -> String {
		let p = UnsafeRawPointer(e).advanced(by: nameOffset).assumingMemoryBound(to: UInt8.self)
		return String(decoding: UnsafeBufferPointer(start: p, count: Int(e.pointee.fts_namelen)), as: UTF8.self)
	}
}
