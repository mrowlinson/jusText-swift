import CryptoKit
import Foundation
import Testing
@testable import jusText

@Suite("Stoplist data integrity")
struct TestStoplists {

    // HEAD-derived expectations, computed from the upstream clone
    // (129eee7 justext/stoplists/*.txt) at backport time: line count
    // (split on "\n", trailing newline ignored) and SHA-256 of the raw
    // file bytes. P6 (38c888f) removed Latin entries from 25 non-Latin
    // stoplists; P7 (3eebf99) regenerated Slovak. Guards the copies
    // against silent drift (SHOULD-7).
    private let expected: [String: (lines: Int, sha256: String)] = [
        "Arabic": (lines: 2762, sha256: "e4ff9411cad4910d82ba31b5994c604eedee3cf652b4d6a13e3f7ff4fa4a37d3"),
        "Armenian": (lines: 2908, sha256: "790129914a260458dda2ada68d84259786efef73a2651eb0dbba1a161ef0396b"),
        "Belarusian": (lines: 4418, sha256: "be40189f02442d595c264764c1ad67b287453f38177c42be930cccb0a21c2621"),
        "Belarusian_Taraskievica": (lines: 4098, sha256: "e7343e8b3dc28ca740e0c376e83303ba7c9dbeeb5930a24be3215a2420492ca0"),
        "Bengali": (lines: 1089, sha256: "9d95956305d982c331a5aaa6da25578632df696a70c8c204d44d520970f6a3e4"),
        "Bulgarian": (lines: 1134, sha256: "1d31c35292636b609b3b14e384c16c45635779d2a99a06b58c5148182d0bb9d0"),
        "Chuvash": (lines: 2588, sha256: "0dce7f173ce4ec0e4ef5b6fb144d9fe1e953957fffa641aed82f47a76f795850"),
        "Georgian": (lines: 5433, sha256: "64dd535281512e97a44234767989432eae6d78bda9f68b2a5c1877e2c11c8af9"),
        "Greek": (lines: 626, sha256: "9791dd0b44eaecfeb0fc9da90b6cc411c48dc84163137e4cc0bb7ff37bdf202d"),
        "Gujarati": (lines: 404, sha256: "76c0f60226c57a64257cb99814d84c940f769245e32b69d659d4e4bdc1b53ab8"),
        "Hebrew": (lines: 4270, sha256: "d2e82447f109977533381d13de0a6788742e1722317c9d5e40ea5cf2b8901bb4"),
        "Hindi": (lines: 373, sha256: "1dc4400357982b9b897a987b59a0176a5d9beedc618bab2038d6f7f6d0c52fe4"),
        "Kannada": (lines: 7060, sha256: "e7c27bfb0a6be591b9c5d9f97d231b9f6b176780d5d98b5c5561ab5805f7ba18"),
        "Kazakh": (lines: 3671, sha256: "a4691fadd91ea71a53c145cebd56fe19aaa5a36a8a3b2930986979c3d993b0db"),
        "Korean": (lines: 13061, sha256: "914b56cad8f9067d7adae2f9cabcc430adc82d55f17dad0430d1046160123918"),
        "Kyrgyz": (lines: 3872, sha256: "df3783009cdebc4d7c28fb9dc4f9557170ece2f09f9dc3d8eedec244f5ded463"),
        "Macedonian": (lines: 928, sha256: "abaab7f3b0a1637d0961f17297f4c90cd4605dbc7f4ca0b8aa6d0f1db0dc2f0a"),
        "Malayalam": (lines: 11782, sha256: "9f951c30d9dde06cd2577b32a76645231662ac18415e4120a04737bbadab2a61"),
        "Marathi": (lines: 2151, sha256: "4f3a0c48cbf7502bc9a04050a99ac230d3bbffe6f04cff06b71c1a743cb3933e"),
        "Nepali": (lines: 1540, sha256: "856bd65d1cd14d47613fb5771b7c23d3e63d0bb0049ea196dde61c8b31aba997"),
        "Newar": (lines: 88, sha256: "68f2afec4414bb0324ed8ae7ff21cd904fe98fffbde1dec4f0009979dff16c5b"),
        "Russian": (lines: 5088, sha256: "51f359758c231057938b32349926397d1b5deb5ba9b054ebc9e3bb798366dd08"),
        "Tamil": (lines: 6281, sha256: "da94af7857236a664e67bbc40372457c3b9dd3a3246b8be358061e2369a8f831"),
        "Telugu": (lines: 4566, sha256: "00f151ead1bf9b87cf52ab47e5d0e171e625d55dcddb856aa1a740ab0e5607a9"),
        "Ukrainian": (lines: 5025, sha256: "1a6abad58ddf17ad46fbe5418f2cab018f3be7a78066ac655f4810b70477969c"),
        "Slovak": (lines: 2417, sha256: "2e2d688980e18c77a82a751131ea8b8c24a42051587ec37dfc24ddaa5f083f79"),
    ]

    @Test func testBackportedStoplistsMatchUpstreamHEAD() throws {
        for (language, exp) in expected {
            let url = try #require(
                Bundle.module.url(forResource: language, withExtension: "txt", subdirectory: "Stoplists"))
            let data = try Data(contentsOf: url)
            let hex = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            #expect(hex == exp.sha256, "\(language) sha256")
            let text = String(decoding: data, as: UTF8.self)
            var lines = text.components(separatedBy: "\n")
            if text.hasSuffix("\n") { lines.removeLast() }
            #expect(lines.count == exp.lines, "\(language) line count")
        }
    }
}
