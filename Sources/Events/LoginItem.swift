import Observation
import ServiceManagement

@MainActor
protocol LoginItemService {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() throws
}

extension SMAppService: LoginItemService {}

/// macOS owns this preference. Reading it never registers the app.
@MainActor @Observable
final class LoginItem {
    private let service: any LoginItemService
    private(set) var status: SMAppService.Status = .notRegistered
    private(set) var updateFailed = false
    private(set) var failureReason: String?

    init(service: any LoginItemService = SMAppService.mainApp) {
        self.service = service
        refresh()
    }

    var isEnabled: Bool { status == .enabled }
    var requiresApproval: Bool { status == .requiresApproval }

    func refresh() {
        status = service.status
        updateFailed = false
        failureReason = nil
    }

    func setEnabled(_ enabled: Bool) {
        refresh()
        guard enabled != isEnabled, !requiresApproval else { return }
        var reason: String?
        do {
            if enabled {
                try service.register()
            } else {
                try service.unregister()
            }
        } catch {
            reason = error.localizedDescription
        }
        // A concurrent change in System Settings can also produce an error.
        // Always check the actual outcome before showing a warning.
        status = service.status
        updateFailed = enabled != isEnabled && !requiresApproval
        if updateFailed { failureReason = reason }
    }
}
