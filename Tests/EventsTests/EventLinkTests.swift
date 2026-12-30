import Foundation
import Testing
@testable import Events

struct EventLinkTests {
    private struct Link: Equatable {
        let text: String
        let destination: String

        init(_ text: String, to destination: String? = nil) {
            self.text = text
            self.destination = destination ?? text
        }
    }

    private func links(in value: AttributedString) -> [Link] {
        value.runs.compactMap { run in
            guard let url = run.link else { return nil }
            return Link(String(value[run.range].characters), to: url.absoluteString)
        }
    }

    private func check(_ text: String, _ expected: [Link], at location: SourceLocation = #_sourceLocation) {
        let result = EventLinks.attributed(text)
        #expect(String(result.characters) == text, sourceLocation: location)
        #expect(links(in: result) == expected, sourceLocation: location)
    }

    @Test func plainTextStaysIntact() {
        check("", [])
        check("  Meet at the east entrance.\n第二层，会议室 3B。  ", [])
    }

    @Test func multipleWebLinksKeepQueriesAndFragmentsWithoutSentencePunctuation() {
        let first = "https://meet.example.com/join?id=42&room=blue#agenda"
        let second = "http://example.com/notes#section-2"
        check("Join (\(first)), then review \(second).", [Link(first), Link(second)])
    }

    @Test func emojiAndChinesePunctuationPreserveExactLinkRanges() {
        let first = "https://example.com/meeting"
        let second = "https://example.com/slides"
        let third = "https://example.com/notes"
        // The emoji occupy multiple UTF-16 code units before the detected ranges.
        check("👩🏽‍💻 会议（\(first)），📌 资料：\(second)，记录：\(third)。",
              [Link(first), Link(second), Link(third)])
    }

    @Test func parenthesesInTheURLStayLinkedWithoutTheClosingPunctuation() {
        let address = "https://example.com/about_(team)"
        check("Read (\(address)), then join.", [Link(address)])
    }

    @Test func linksOnSeparateLinesKeepLineBreaksAndVisibleAddresses() throws {
        let first = "https://example.com/day/1"
        let second = "www.example.com/day/2"
        let text = "\(first)\n\n\(second)\n"
        let result = EventLinks.attributed(text)
        #expect(String(result.characters) == text)
        let found = links(in: result)
        try #require(found.count == 2)
        #expect(found[0] == Link(first))
        #expect(found[1].text == second)
        #expect(["https://\(second)", "http://\(second)"].contains(found[1].destination))
    }

    @Test func dedicatedEventURLIsClickableInFull() throws {
        let address = "https://example.com/invite?name=Project%20Review&day=2#room"
        let url = try #require(URL(string: address))
        let result = EventLinks.attributed(url: url)
        #expect(String(result.characters) == address)
        #expect(links(in: result) == [Link(address)])
    }

    @Test(arguments: ["file:///tmp/agenda.ics", "javascript:void(0)"])
    func unsafeSchemesStayUnlinkedInNotesAndEventURL(_ address: String) throws {
        let safe = "https://example.com/agenda"
        check("\(address)\n\(safe)", [Link(safe)])
        let url = try #require(URL(string: address))
        #expect(links(in: EventLinks.attributed(url: url)).isEmpty)
    }
}
