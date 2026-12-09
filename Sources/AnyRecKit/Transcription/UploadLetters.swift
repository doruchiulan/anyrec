import Foundation

/// The diarising model letters each upload from "A" on its own, so a call cut into several
/// uploads would put different people under one letter. The first upload keeps its letters;
/// each later one is given letters no earlier upload used.
struct UploadLetters {
    private var used: Set<String> = []
    private var current: [String: String] = [:]
    private var uploads = 0

    mutating func nextUpload() {
        uploads += 1
        current = [:]
    }

    mutating func letter(for heard: String) -> String {
        if let known = current[heard] { return known }
        var letter = heard
        if uploads > 1 {
            var index = 0
            while used.contains(VoiceSeparation.letter(index)) { index += 1 }
            letter = VoiceSeparation.letter(index)
        }
        used.insert(letter)
        current[heard] = letter
        return letter
    }
}
