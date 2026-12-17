import SwiftUI

enum WelcomeStep: String, CaseIterable, Identifiable {
    case permissions = "Permissions"
    case transcription = "Transcription"
    case afterCall = "After a Call"

    var id: Self { self }
    var number: Int { (Self.allCases.firstIndex(of: self) ?? 0) + 1 }

    var symbol: String {
        switch self {
        case .permissions: "record.circle"
        case .transcription: "text.bubble"
        case .afterCall: "slider.horizontal.3"
        }
    }

    var title: String {
        switch self {
        case .permissions: "Your next call, captured."
        case .transcription: "Turn conversations into text."
        case .afterCall: "Choose what happens after a call."
        }
    }

    var lead: String {
        switch self {
        case .permissions: "Allow Screen Recording and Microphone so AnyRec can record your first call."
        case .transcription: "Download an on-device engine. Your audio stays on this Mac."
        case .afterCall: "Each of these can be changed later in Settings."
        }
    }
}
