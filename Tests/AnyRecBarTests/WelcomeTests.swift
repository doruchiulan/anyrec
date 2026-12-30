import Testing
@testable import AnyRecBar

@Suite("Welcome")
@MainActor
struct WelcomeTests {
    @Test("setup continues without the optional permissions, never without a required one")
    func requiredPermissions() {
        let rows: [(name: String, screen: Bool, microphone: Bool, optional: Bool, ready: Bool)] = [
            ("only the required two", true, true, false, true),
            ("all four", true, true, true, true),
            ("no Screen Recording", false, true, true, false),
            ("no Microphone", true, false, true, false),
        ]
        for row in rows {
            let access = WelcomeAccess()
            access.screen = row.screen
            access.microphone = row.microphone
            access.accessibility = row.optional
            access.notifications = row.optional
            #expect(access.requiredGranted == row.ready, "\(row.name)")
        }
    }

    @Test("Setup explains which call features need Accessibility")
    func callPermission() {
        let detail = WelcomeAccess.Item.accessibility.detail
        #expect(detail.contains("automatic recording"))
        #expect(detail.contains("reminders"))
    }

    @Test("the call-start choice reads and writes Settings' two switches")
    func callStart() {
        let rows: [(offer: Bool, automatic: Bool, choice: CallStart)] = [
            (true, false, .offer),
            (true, true, .automatic),
            (false, true, .automatic),
            (false, false, .nothing),
        ]
        for row in rows {
            #expect(CallStart(offer: row.offer, automatic: row.automatic) == row.choice)
        }
        #expect(CallStart.allCases.map(\.offers) == [true, true, false])
    }
}
