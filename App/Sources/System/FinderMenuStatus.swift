import FinderSync
import Observation

/// Only the user can enable a Finder extension; an app can open the settings page.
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
