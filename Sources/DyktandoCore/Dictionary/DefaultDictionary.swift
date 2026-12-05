import Foundation

/// Terms seeded into dictionary.txt on first run.
public enum DefaultDictionary {
    public static let terms: [String] = [
        "Appsmith", "PostHog", "Mixpanel", "Segment", "n8n", "Clay", "Claude Code", "MCP",
        "Next.js", "TypeScript", "HubSpot", "Salesforce", "Sanity", "Astro", "MotherDuck",
        "BigQuery", "PLG", "PQL", "GTM", "RunMend", "Maruda", "letdawid.work", "Toruń",
    ]

    /// Comma-separated form used as the Whisper prompt hint and in the cleanup prompt.
    public static func joined(_ terms: [String] = terms) -> String {
        terms.joined(separator: ", ")
    }
}
