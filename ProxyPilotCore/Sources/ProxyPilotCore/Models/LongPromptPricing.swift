import Foundation

/// Replacement rates for long prompts. A tier applies when a request's total
/// prompt tokens, cache reads and writes included, are strictly greater than
/// `minimumPromptTokens`. A nil rate keeps the model's base rate.
public struct LongPromptPricing: Codable, Hashable, Sendable {
    public let minimumPromptTokens: Int
    public let promptPricePer1M: Double?
    public let completionPricePer1M: Double?
    public let promptCacheHitPricePer1M: Double?
    public let promptCacheWritePricePer1M: Double?

    public init(
        minimumPromptTokens: Int,
        promptPricePer1M: Double? = nil,
        completionPricePer1M: Double? = nil,
        promptCacheHitPricePer1M: Double? = nil,
        promptCacheWritePricePer1M: Double? = nil
    ) {
        func sanitized(_ price: Double?) -> Double? {
            price.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        }
        self.minimumPromptTokens = minimumPromptTokens
        self.promptPricePer1M = sanitized(promptPricePer1M)
        self.completionPricePer1M = sanitized(completionPricePer1M)
        self.promptCacheHitPricePer1M = sanitized(promptCacheHitPricePer1M)
        self.promptCacheWritePricePer1M = sanitized(promptCacheWritePricePer1M)
    }
}

/// One element of a model catalog's `pricing.overrides` array, with prices in
/// USD per single token.
///
/// Decoding never throws. An entry the estimator cannot apply yields a nil
/// `tier`, so one unexpected row cannot discard a provider's whole model list.
public struct CatalogPriceOverride: Decodable, Sendable {
    public let tier: LongPromptPricing?

    private struct Key: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    public init(from decoder: Decoder) throws {
        guard let entry = try? decoder.container(keyedBy: Key.self),
              // Time-of-day entries are conditions this estimator does not evaluate.
              !entry.allKeys.contains(where: { $0.stringValue.hasPrefix("utc_") }),
              let threshold = try? entry.decode(Int.self, forKey: Key(stringValue: "min_prompt_tokens")),
              threshold >= 0 else {
            tier = nil
            return
        }
        func perMillion(_ name: String) -> Double? {
            let key = Key(stringValue: name)
            let perToken = (try? entry.decode(String.self, forKey: key)).flatMap(Double.init)
                ?? (try? entry.decode(Double.self, forKey: key))
            return perToken.map { $0 * 1_000_000 }
        }
        let candidate = LongPromptPricing(
            minimumPromptTokens: threshold,
            promptPricePer1M: perMillion("prompt"),
            completionPricePer1M: perMillion("completion"),
            promptCacheHitPricePer1M: perMillion("input_cache_read"),
            promptCacheWritePricePer1M: perMillion("input_cache_write")
        )
        let replacesSomething = candidate.promptPricePer1M != nil
            || candidate.completionPricePer1M != nil
            || candidate.promptCacheHitPricePer1M != nil
            || candidate.promptCacheWritePricePer1M != nil
        tier = replacesSomething ? candidate : nil
    }
}
