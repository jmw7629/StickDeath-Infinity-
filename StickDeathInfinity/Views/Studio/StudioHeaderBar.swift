import SwiftUI

// ═══════════════════════════════════════════════════════════════════
// Compact Studio Back control. Tap saves/returns; its native hold menu
// preserves project commands and shared-room status without a navigation bar.
// ═══════════════════════════════════════════════════════════════════

struct StudioHeaderBar: View {
    @ObservedObject var vm: StudioViewModel
    var onDismiss: () -> Void = {}
    @ObservedObject private var room = StudioRoomBridge.shared

    private func roomStatus(_ status: RoomSessionCoordinator.StudioSyncStatus) -> some View {
        let dot: Color
        switch status.level {
        case .synced: dot = .green
        case .syncing: dot = .white.opacity(0.6)
        case .waiting, .paused, .diverged: dot = .orange
        case .conflict: dot = .red
        }
        return Menu {
            Text(status.detail)
            if status.level == .conflict {
                Button("Keep mine on top") { room.resolveConflict(keepMine: true) }
                    .accessibilityIdentifier("studio.room-sync.keep")
                Button("Discard mine", role: .destructive) { room.resolveConflict(keepMine: false) }
                    .accessibilityIdentifier("studio.room-sync.discard")
            }
        } label: {
            Label {
                Text(status.label)
            } icon: {
                Image(systemName: "circle.fill").foregroundStyle(dot)
            }
        }
        .accessibilityLabel(status.label)
        .accessibilityHint(status.detail)
        .accessibilityIdentifier("studio.room-sync")
    }

    var body: some View {
        HStack(spacing: 0) {
            // Tap is Back. Touch and hold exposes the same project commands,
            // without a permanent project title, save/export row or app menu.
            Menu {
                Text(vm.projectName)
                Text("\(vm.fps) FPS · \(vm.frames.count) frames · \(vm.studioLayers.count) layers")
                if let status = room.status { roomStatus(status) }
                Divider()

                Button(action: { Task { await vm.save() } }) {
                    Label("Save project — " + vm.saveTimeAgo, systemImage: "square.and.arrow.down")
                }
                .disabled(vm.isSaving)
                .accessibilityIdentifier("studio.save")
                .accessibilityLabel(vm.saveTimeAgo)

                Button(action: {
                    vm.activePanel = vm.activePanel == .export ? .none : .export
                }) {
                    Label("Export", systemImage: "arrow.up")
                }
                .accessibilityIdentifier("studio.export.open")

                Button(action: { vm.showToolbar.toggle() }) {
                    Label(vm.showToolbar ? "Hide tools" : "Show tools",
                          systemImage: vm.showToolbar ? "keyboard.chevron.compact.down" : "keyboard.chevron.compact.up")
                }
                .accessibilityLabel(vm.showToolbar ? "Hide toolbar" : "Show toolbar")
                .accessibilityIdentifier("studio.toolbar.toggle")

                Button(action: { vm.activePanel = .menu }) {
                    Label("Studio menu", systemImage: "ellipsis")
                }
                .accessibilityIdentifier("studio.menu.open")
            } label: {
                Label {
                    Text("Back").font(.specialElite(14))
                } icon: {
                    Image(systemName: "chevron.left").font(.system(size: 14, weight: .semibold))
                }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            } primaryAction: {
                onDismiss()
            }
            .menuIndicator(.hidden)
            .buttonStyle(.plain)
            .accessibilityLabel("Back to projects")
            .accessibilityValue(vm.saveTimeAgo)
            .accessibilityHint("Project: " + vm.projectName + ". Requests a save before returning. Touch and hold for Save, Export and Studio commands.")
            .accessibilityIdentifier("studio.back")
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 4)
        .frame(height: 44)
    }
}
