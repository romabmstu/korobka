import FinderSync
import Observation

/// Whether Korobka's items are in the Finder's context menu. macOS leaves the
/// switch to the user: an app can only show where it is.
@MainActor
@Observable
final class FinderMenuStatus {
    private(set) var isEnabled = FIFinderSyncController.isExtensionEnabled

    func refresh() {
        isEnabled = FIFinderSyncController.isExtensionEnabled
    }

    func showSwitch() {
        FIFinderSyncController.showExtensionManagementInterface()
    }
}
