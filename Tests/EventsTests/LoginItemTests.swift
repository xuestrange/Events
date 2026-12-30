import ServiceManagement
import Testing
@testable import Events

@MainActor
private final class TestLoginService: LoginItemService {
    var status: SMAppService.Status = .notRegistered
    var needsApproval = false
    var fail = false
    var registrations = 0
    var removals = 0

    enum Failure: Error { case refused }

    func register() throws {
        registrations += 1
        if fail { throw Failure.refused }
        status = needsApproval ? .requiresApproval : .enabled
    }

    func unregister() throws {
        removals += 1
        if fail { throw Failure.refused }
        status = .notRegistered
    }
}

@MainActor
struct LoginItemTests {
    private let service = TestLoginService()

    @Test func readsAndRefreshesSystemChoiceWithoutChangingIt() {
        let item = LoginItem(service: service)
        #expect(!item.isEnabled)
        service.status = .enabled
        item.refresh()
        #expect(item.isEnabled)
        service.status = .requiresApproval
        item.refresh()
        #expect(item.requiresApproval && !item.isEnabled)
        #expect(service.registrations == 0 && service.removals == 0)
    }

    @Test func switchRegistersAndRemovesOnlyOnAChange() {
        let item = LoginItem(service: service)
        item.setEnabled(true)
        item.setEnabled(true)
        #expect(item.isEnabled && !item.updateFailed)
        #expect(LoginItem(service: service).isEnabled)
        item.setEnabled(false)
        item.setEnabled(false)
        #expect(!item.isEnabled && !item.updateFailed)
        #expect(service.registrations == 1 && service.removals == 1)
    }

    @Test func approvalIsSeparateFromEnabledAndCannotBeBypassed() {
        service.needsApproval = true
        let item = LoginItem(service: service)
        item.setEnabled(true)
        #expect(item.requiresApproval && !item.isEnabled && !item.updateFailed)
        item.setEnabled(true)
        #expect(service.registrations == 1)
        service.status = .enabled
        item.refresh()
        #expect(item.isEnabled && !item.requiresApproval)
    }

    @Test func failedChangesKeepTheRealStateAndAllowRetry() {
        let item = LoginItem(service: service)
        service.fail = true
        item.setEnabled(true)
        #expect(!item.isEnabled && item.updateFailed)
        #expect(item.failureReason != nil)
        service.fail = false
        item.setEnabled(true)
        #expect(item.isEnabled && !item.updateFailed)
        #expect(item.failureReason == nil)
        service.fail = true
        item.setEnabled(false)
        #expect(item.isEnabled && item.updateFailed)
    }
}
