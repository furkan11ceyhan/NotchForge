import Foundation

public struct URLCleanResult: Equatable {
    public let cleanedURL: String
    public let removedCount: Int

    public init(cleanedURL: String, removedCount: Int) {
        self.cleanedURL = cleanedURL
        self.removedCount = removedCount
    }
}

public enum URLCleaner {
    public static let trackingParameterNames: Set<String> = [
        // Google & Ads
        "gclid", "gclsrc", "dclid", "gbraid", "wbraid", "_ga", "_gl", "_gac",
        // Meta / Facebook / Instagram
        "fbclid", "igshid", "igsh", "fb_action_ids", "fb_action_types", "fb_ref", "fb_source",
        // Microsoft / Bing
        "msclkid",
        // Twitter / X
        "s", "t", "twclid",
        // YouTube / Spotify / Sharing
        "si", "feature", "pp", "nd",
        // Email / Marketing
        "mc_cid", "mc_eid", "_hsenc", "_hsmi", "hsctatracking", "mkt_tok",
        "vero_id", "vero_conv", "oly_anon_id", "oly_enc_id", "rb_clickid",
        "wickedid", "yclid", "ymclid", "epik", "ttclid", "li_fat_id",
        // E-commerce / Analytics
        "spm", "scm", "ref", "ref_src", "ref_url", "referrer",
        "source", "src", "campaign", "ncid", "ocid", "sr_share",
        "ck_subscriber_id", "ml_subscriber", "ml_subscriber_hash",
        "guccounter", "guce_referrer", "guce_referrer_sig",
        "icid", "itid", "ito", "cmpid", "affid", "zanpid"
    ]

    public static let trackingPrefixes: [String] = [
        "utm_", "pk_", "mtm_", "matomo_", "piwik_", "hsa_", "ga_", "wt_"
    ]

    public static func isTrackingParameter(_ name: String) -> Bool {
        let lower = name.lowercased()
        if trackingParameterNames.contains(lower) {
            return true
        }
        return trackingPrefixes.contains { lower.hasPrefix($0) }
    }

    public static func clean(_ raw: String) -> URLCleanResult {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              components.host != nil,
              let queryItems = components.queryItems,
              !queryItems.isEmpty
        else {
            return URLCleanResult(cleanedURL: raw, removedCount: 0)
        }

        // Preserve short generic params like "t" on YouTube timestamp links or "s" on search pages.
        let host = (components.host ?? "").lowercased()
        let isYouTube = host.contains("youtube.com") || host.contains("youtu.be")
        let isTwitter = host.contains("twitter.com") || host.contains("x.com")

        var kept: [URLQueryItem] = []
        var removed = 0

        for item in queryItems {
            let lower = item.name.lowercased()
            let shouldKeepContextual: Bool = {
                if lower == "t" && isYouTube { return true }
                if lower == "t" && !isTwitter { return true }
                if lower == "s" && !isTwitter { return true }
                if lower == "src" && !host.contains("amazon") && item.value?.hasPrefix("http") == false {
                    return false
                }
                return false
            }()

            if !shouldKeepContextual && isTrackingParameter(lower) {
                removed += 1
            } else {
                kept.append(item)
            }
        }

        guard removed > 0 else {
            return URLCleanResult(cleanedURL: raw, removedCount: 0)
        }

        var updated = components
        updated.queryItems = kept.isEmpty ? nil : kept
        let result = updated.string ?? raw
        return URLCleanResult(cleanedURL: result, removedCount: removed)
    }
}
