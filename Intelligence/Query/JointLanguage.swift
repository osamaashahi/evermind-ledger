import Foundation
@testable import QueryLedger

enum JointLanguage {
    static func mentions(_ input: ChatInput, _ history: History, _ lexicon: Lexicon) -> [String] {
        Evidence(input: normalized(input), lexicon: lexicon, history: history, reference: nil).mentions
    }

    /// Normalize English calendar idioms first. QuestionDates still performs
    /// all boundary calculations against the captured day.
    static func normalized(_ input: ChatInput) -> ChatInput {
        var words = Lexicon.tokens(input.text)
        while let first = words.first, ["please", "alright", "okay", "ok", "hey"].contains(first) {
            words.removeFirst()
        }
        while let end = words.last, ["thanks", "please"].contains(end) { words.removeLast() }
        var result = [String]()
        var i = 0
        while i < words.count {
            let tail = words[i...]
            let unit = words[i]
            if ["week", "month", "year"].contains(unit) {
                if tail.dropFirst().starts(with: ["so", "far"]) || tail.dropFirst().starts(with: ["we're", "in"]) {
                    if ["this", "current", "same", "that"].contains(result.last ?? "") {
                        result.append(unit)
                    } else { result += ["this", unit] }
                    i += 3
                    continue
                }
                if tail.dropFirst().starts(with: ["before", "this"]) {
                    result += ["last", unit]
                    i += 3
                    if words.indices.contains(i) && words[i] == "one" { i += 1 }
                    continue
                }
            }
            if unit == "calendar" && ["this", "last", "current", "previous"].contains(result.last ?? "") {
                i += 1
                continue
            }
            if ["full", "whole", "entire", "complete"].contains(unit), tail.count > 1,
               ["ledger", "history"].contains(words[i + 1]) {
                result += ["all", "time"]
                i += 2
                continue
            }
            if ["since", "from"].contains(unit) {
                var j = i + 1
                if words.indices.contains(j) && words[j] == "the" { j += 1 }
                if words.indices.contains(j + 1) && ["beginning", "start"].contains(words[j]) && words[j + 1] == "of" {
                    j += 2
                    if words.indices.contains(j) && ["the", "this"].contains(words[j]) { j += 1 }
                    if words.indices.contains(j) && ["week", "month", "year"].contains(words[j]) {
                        result += ["this", words[j]]
                        i = j + 1
                        if words.indices.contains(i + 1) && ["through", "to"].contains(words[i]) && words[i+1] == "today" {
                            i += 2
                        }
                        continue
                    }
                }
            }
            result.append(unit)
            i += 1
        }
        return ChatInput(text: result.joined(separator: " "), day: input.day, format: input.format,
                         currency: input.currency, chatID: input.chatID)
    }
}

extension Evidence {
    /// Only Q3 uses this view. Keep Q1/Q2 tokenization stable for paired replay.
    init(joint original: Evidence) {
        let words = Set(original.tokens)
        var windows = original.dates
        if windows.count >= 2 {
            if Set(windows).count == 1 {
                windows = [windows[0]]
            } else if windows.contains(.all) && !words.isDisjoint(with: ["not", "instead", "across"]) &&
                        words.isDisjoint(with: ["compare", "versus", "vs"]) {
                windows = [.all]
            }
        }
        self.tokens = original.tokens
        self.mentions = original.mentions
        self.dates = windows
        self.history = original.history
        self.reference = original.reference
        self.unseenReference = original.unseenReference
        self.unsafe = original.unsafe
    }
}
