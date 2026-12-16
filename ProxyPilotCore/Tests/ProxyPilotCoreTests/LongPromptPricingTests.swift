import XCTest
@testable import ProxyPilotCore

final class LongPromptPricingTests: XCTestCase {
    /// The shape and prices OpenRouter publishes for `anthropic/claude-haiku-5.5`.
    private let haiku = #"""
    {"data":[{"id":"anthropic/claude-haiku-5.5","context_length":1000000,"pricing":{
      "prompt":"0.0000001","completion":"0.0000005",
      "input_cache_read":"0.00000001","input_cache_write":"0.000000125",
      "overrides":[{"min_prompt_tokens":100000,"prompt":"0.0000005","completion":"0.0000025",
        "input_cache_read":"0.00000005","input_cache_write":"0.000000625","input_cache_write_1h":"0.000001"}]}}]}
    """#

    private func parse(_ json: String) throws -> UpstreamModel {
        try XCTUnwrap(ModelDiscovery.parseModelMetadata(from: Data(json.utf8)).first)
    }

    private func catalog(pricing: String) -> String {
        #"{"data":[{"id":"m","pricing":"# + pricing + "}]}"
    }

    /// A billed request: 140,046 prompt tokens, 140,042 of them cache writes,
    /// and 1,136 completion tokens. The provider charged $0.09036825; the flat
    /// base rates give $0.01807365.
    func testBilledLongPromptRequestIsPricedAtTheLongPromptRate() throws {
        let cost = try parse(haiku).estimatedCostUSD(
            promptTokens: 140_046, completionTokens: 1_136,
            promptCacheHitTokens: 0, promptCacheMissTokens: 140_046, promptCacheWriteTokens: 140_042)
        XCTAssertEqual(try XCTUnwrap(cost), 0.09036825, accuracy: 0.000000001)
    }

    func testThresholdIsStrictlyGreaterThan() throws {
        let model = try parse(haiku)
        XCTAssertEqual(try XCTUnwrap(model.estimatedCostUSD(promptTokens: 100_000, completionTokens: 0)),
                       0.01, accuracy: 0.000000001)
        XCTAssertEqual(try XCTUnwrap(model.estimatedCostUSD(promptTokens: 100_001, completionTokens: 0)),
                       0.0500005, accuracy: 0.000000001)
    }

    func testCachedTokensCountTowardTheThreshold() throws {
        let cost = try parse(haiku).estimatedCostUSD(
            promptTokens: 200_000, completionTokens: 0,
            promptCacheHitTokens: 199_000, promptCacheMissTokens: 1_000)
        // 199,000 reads at $0.05/M plus 1,000 uncached at $0.50/M.
        XCTAssertEqual(try XCTUnwrap(cost), 0.01045, accuracy: 0.000000001)
    }

    func testSplitCountersSelectTheTierWhenPromptTotalOmitsCachedTokens() throws {
        let cost = try parse(haiku).estimatedCostUSD(
            promptTokens: 1_000, completionTokens: 0,
            promptCacheHitTokens: 199_000, promptCacheMissTokens: 1_000)
        XCTAssertEqual(try XCTUnwrap(cost), 0.01045, accuracy: 0.000000001)
    }

    func testHighestMatchingThresholdWins() throws {
        let model = try parse(catalog(pricing: #"""
        {"prompt":"0.000001","completion":"0.000001","overrides":[
          {"min_prompt_tokens":200000,"prompt":"0.000004"},
          {"min_prompt_tokens":100000,"prompt":"0.000002"}]}
        """#))
        XCTAssertEqual(try XCTUnwrap(model.estimatedCostUSD(promptTokens: 150_000, completionTokens: 0)),
                       0.3, accuracy: 0.000000001)
        XCTAssertEqual(try XCTUnwrap(model.estimatedCostUSD(promptTokens: 250_000, completionTokens: 0)),
                       1.0, accuracy: 0.000000001)
    }

    func testRatesAnOverrideOmitsKeepTheBaseRate() throws {
        let model = try parse(catalog(pricing: #"""
        {"prompt":"0.000002","completion":"0.000006","input_cache_read":"0.0000005",
         "input_cache_write":"0.000003","overrides":[{"min_prompt_tokens":200000,"prompt":"0.000004"}]}
        """#))
        let cost = model.estimatedCostUSD(
            promptTokens: 300_000, completionTokens: 100_000,
            promptCacheHitTokens: 100_000, promptCacheMissTokens: 200_000, promptCacheWriteTokens: 100_000)
        // reads 0.05 (base) + uncached 0.4 (tier) + writes 0.3 (base) + output 0.6 (base)
        XCTAssertEqual(try XCTUnwrap(cost), 1.35, accuracy: 0.000000001)
    }

    func testModelWithoutCachePricesKeepsFlatPromptPricingAboveThreshold() throws {
        let model = try parse(catalog(pricing: #"""
        {"prompt":"0.00003","completion":"0.00018",
         "overrides":[{"min_prompt_tokens":272000,"prompt":"0.00006","completion":"0.00027"}]}
        """#))
        let cost = model.estimatedCostUSD(
            promptTokens: 300_000, completionTokens: 0,
            promptCacheHitTokens: 100_000, promptCacheMissTokens: 200_000)
        XCTAssertEqual(try XCTUnwrap(cost), 18.0, accuracy: 0.000000001)
    }

    func testTimeOfDayOverridesAreIgnored() throws {
        let model = try parse(catalog(pricing: #"""
        {"prompt":"0.000001","completion":"0.000001","overrides":[
          {"utc_start":0,"utc_end":100,"prompt":"0.000009"},
          {"utc_days":["monday"],"prompt":"0.000009"},
          {"min_prompt_tokens":10,"utc_start":0,"utc_end":100,"prompt":"0.000009"}]}
        """#))
        XCTAssertTrue(model.longPromptPricing.isEmpty)
    }

    func testMalformedOverridesNeverDiscardTheModel() throws {
        for overrides in [#""soon""#, #"{"min_prompt_tokens":1}"#, "null",
                          #"[7,"x",null,{"min_prompt_tokens":"many","prompt":"0.1"},{"min_prompt_tokens":5}]"#] {
            let model = try parse(catalog(pricing:
                #"{"prompt":"0.000001","completion":"0.000001","overrides":"# + overrides + "}"))
            XCTAssertEqual(try XCTUnwrap(model.promptPricePer1M), 1, accuracy: 0.000001, overrides)
            XCTAssertTrue(model.longPromptPricing.isEmpty, overrides)
        }
    }

    func testOneMalformedEntryKeepsTheOthers() throws {
        let model = try parse(catalog(pricing: #"""
        {"prompt":"0.000001","overrides":[7,{"min_prompt_tokens":100,"prompt":"0.000002"}]}
        """#))
        XCTAssertEqual(model.longPromptPricing.map(\.minimumPromptTokens), [100])
    }

    func testTiersSurviveEncodingVariantsAndTheSharedCatalog() throws {
        let model = try parse(haiku)
        XCTAssertEqual(model.longPromptPricing.count, 1)
        XCTAssertEqual(try JSONDecoder().decode(UpstreamModel.self, from: JSONEncoder().encode(model)), model)
        XCTAssertEqual(model.exactoVariant.longPromptPricing, model.longPromptPricing)

        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try ModelCatalogStore.save([model], provider: "openrouter", endpoint: "fixture", root: root)
        let resolved = ModelCatalogStore.model(
            id: model.id, provider: .openRouter,
            snapshot: ModelCatalogStore.load(provider: "openrouter", endpoint: "fixture", root: root))
        XCTAssertEqual(resolved?.longPromptPricing, model.longPromptPricing)
    }

    func testModelsCachedWithoutTiersStillDecode() throws {
        let data = Data(#"{"id":"old","promptPricePer1M":1,"completionPricePer1M":2,"supportedParameters":[]}"#.utf8)
        XCTAssertTrue(try JSONDecoder().decode(UpstreamModel.self, from: data).longPromptPricing.isEmpty)
    }
}
