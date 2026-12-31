enum Source: String, CaseIterable {
    case zoom = "Zoom"
    case slack = "Slack"
    case chrome = "Google Chrome"
    case safari = "Safari"
    case zen = "Zen"
    case system = "Cały dźwięk Maca"

    // First match owns the lifetime of the capture. Helpers never broaden the filter to other apps.
    var bundleIDs: [String] {
        switch self {
        case .zoom: return ["us.zoom.ZoomMeeting", "us.zoom.xos"]
        case .slack: return ["com.tinyspeck.slackmacgap", "com.tinyspeck.slackmacgap.helper"]
        case .chrome: return ["com.google.Chrome", "com.google.Chrome.helper"]
        case .safari: return ["com.apple.Safari"]
        case .zen: return ["app.zen-browser.zen"]
        case .system: return []
        }
    }

    var scope: String {
        switch self {
        case .system: return "Wszystkie aplikacje, także powiadomienia i inne rozmowy, aż do wybrania Stop."
        case .chrome, .safari, .zen: return "Wszystkie karty i okna przeglądarki \(rawValue), także prywatne."
        case .zoom, .slack: return "Cały dźwięk aplikacji \(rawValue), w tym powiadomienia."
        }
    }
}
