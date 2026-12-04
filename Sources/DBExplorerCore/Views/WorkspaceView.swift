import SwiftUI

/// Root split view for the multi-engine workspace.
public struct WorkspaceView: View {
    @ObservedObject var vm: WorkspaceViewModel

    public init(vm: WorkspaceViewModel) {
        self.vm = vm
    }

    public var body: some View {
        ZStack {
            HSplitView {
                ConnectionsSidebarView(vm: vm)
                    .frame(minWidth: 230, idealWidth: 270, maxWidth: 380)
                QueryWorkspaceView(vm: vm)
            }
            if vm.isShowingCommandPalette {
                Color.black.opacity(0.28)
                    .ignoresSafeArea()
                    .onTapGesture { vm.isShowingCommandPalette = false }
                CommandPaletteView(vm: vm)
            }
        }
        .sheet(isPresented: $vm.isShowingConnectionDialog) {
            ConnectionDialogView(vm: vm)
        }
        .sheet(isPresented: $vm.isShowingHistory) {
            QueryHistoryPanel(vm: vm)
        }
        .sheet(isPresented: Binding(
            get: { vm.mongoVM.isShowingNewDocSheet },
            set: { vm.mongoVM.isShowingNewDocSheet = $0 }
        )) {
            NewDocumentSheet(vm: vm.mongoVM)
        }
        .onChange(of: vm.activeTabId) { _ in
            vm.persistWorkspace()
            vm.evictInactiveResults()
        }
    }
}
