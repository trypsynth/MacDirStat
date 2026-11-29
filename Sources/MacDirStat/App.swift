import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
	func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { true }
}

@main struct MacDirStatApp: App {
	@NSApplicationDelegateAdaptor private var delegate: AppDelegate
	@State private var model = Model()
	var body: some Scene {
		WindowGroup("MacDirStat") {
			ContentView()
				.environment(model)
				.frame(minWidth: 640, minHeight: 420)
		}
	}
}

struct ContentView: View {
	@Environment(Model.self) private var model
	var body: some View {
		if let root = model.root {
			TreeView(root: root)
		} else if model.scanning {
			ScanningView()
		} else {
			DrivesView()
		}
	}
}

struct DrivesView: View {
	@Environment(Model.self) private var model
	var body: some View {
		@Bindable var model = model
		VStack(spacing: 0) {
			List(model.volumes, selection: $model.selection) { v in
				HStack {
					Label(v.name, systemImage: "internaldrive")
					Spacer()
					Text("\((v.total - v.free).bytes) used of \(v.total.bytes)")
						.foregroundStyle(.secondary)
						.monospacedDigit()
				}
				.accessibilityElement(children: .combine)
			}
			.accessibilityLabel("Drives")
			HStack {
				Spacer()
				Button("Go") { Task { await model.go() } }
					.keyboardShortcut(.defaultAction)
					.disabled(model.selection == nil)
					.accessibilityHint("Scans the selected drive")
				if !model.hasFullDiskAccess {
					Button("Grant Full Disk Access") { model.openFullDiskAccessSettings() }
						.accessibilityHint("Opens System Settings so the scan can read every folder without asking")
				}
			}
			.padding()
		}
		.onAppear { model.refresh() }
		// Coming back from System Settings is when access may have changed.
		.onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in model.refresh() }
	}
}

struct ScanningView: View {
	@Environment(Model.self) private var model
	var body: some View {
		VStack(spacing: 12) {
			ProgressView(value: model.fraction) {
				Text("Scanning")
			} currentValueLabel: {
				Text(model.fraction, format: .percent.precision(.fractionLength(0)))
			}
			.frame(maxWidth: 360)
			Text("\(model.scanned.formatted()) items")
				.monospacedDigit()
				.accessibilityAddTraits(.updatesFrequently)
			Text(model.currentPath)
				.lineLimit(1)
				.truncationMode(.middle)
				.foregroundStyle(.secondary)
				.accessibilityLabel("Current folder \(model.currentPath)")
			Button("Stop") { model.stop() }
				.keyboardShortcut(.cancelAction)
		}
		.padding()
	}
}

struct TreeView: View {
	let root: Node
	@Environment(Model.self) private var model
	@State private var selection: Node?
	@FocusState private var focused: Bool
	var body: some View {
		Table(root.kids, children: \.children, selection: $selection) {
			TableColumn("Name") { Label($0.name, systemImage: $0.isDir ? "folder" : "doc") }
			TableColumn("Size") { Text($0.size.bytes).monospacedDigit() }
				.width(min: 70, ideal: 90)
			TableColumn("Share") { n in
				HStack {
					ProgressView(value: n.share).accessibilityHidden(true)
					Text(n.share, format: .percent.precision(.fractionLength(1)))
						.monospacedDigit()
						.frame(width: 48, alignment: .trailing)
						.accessibilityLabel("\(n.share.formatted(.percent.precision(.fractionLength(1)))) of parent")
				}
			}
			.width(min: 100, ideal: 150)
			TableColumn("Files") { Text($0.count.formatted()).monospacedDigit() }
				.width(min: 60, ideal: 80)
		}
		.contextMenu(forSelectionType: Node.self) { nodes in
			if let n = nodes.first {
				Button("Show in Finder") { model.showInFinder(n) }
				Button("Copy Path") { model.copyPath(n) }
			}
		}
		.accessibilityLabel("\(root.name) contents, sorted by size")
		.focused($focused)
		.onAppear {
			selection = root.kids.first
			focused = true
		}
		.navigationTitle("\(root.name): \(root.size.bytes)")
		.toolbar {
			Button("Drives", systemImage: "chevron.backward") { model.root = nil }
				.help("Back to drives")
		}
	}
}
