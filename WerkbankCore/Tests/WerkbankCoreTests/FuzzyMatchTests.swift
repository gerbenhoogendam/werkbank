import Testing
@testable import WerkbankCore

struct FuzzyMatchTests {
    @Test func volgordeVanTreffers() throws {
        let begin = try #require(FuzzyMatch.score("esm", in: "Esmee de Wit"))
        let woord = try #require(FuzzyMatch.score("esm", in: "Laptop Esmee inrichten"))
        let midden = try #require(FuzzyMatch.score("sme", in: "Esmee de Wit"))
        let gaten = try #require(FuzzyMatch.score("esw", in: "Esmee de Wit"))
        #expect(begin > woord)
        #expect(woord > midden)
        #expect(midden > gaten)
    }

    @Test func zonderAccentenEnHoofdletters() {
        #expect(FuzzyMatch.score("ideeen", in: "Ideeën voor de offerte") != nil)
        #expect(FuzzyMatch.score("TÓCH", in: "wie moeten er toch een licentie") != nil)
    }

    @Test func alleWoordenMoetenPassen() {
        #expect(FuzzyMatch.score("esmee laptop", in: "Laptop Esmee inrichten") != nil)
        #expect(FuzzyMatch.score("esmee printer", in: "Laptop Esmee inrichten") == nil)
    }

    @Test func geenTreffer() {
        #expect(FuzzyMatch.score("xyz", in: "Esmee de Wit") == nil)
        #expect(FuzzyMatch.score("", in: "Esmee") == nil)
        // Twee letters met gaten zijn te los.
        #expect(FuzzyMatch.score("ew", in: "Esmee de Wit") == nil)
    }

    @Test func titelWeegtZwaarder() throws {
        let titel = try #require(FuzzyMatch.best("esmee", title: "Esmee bellen", other: []))
        let rest = try #require(FuzzyMatch.best("esmee", title: "Bellen", other: ["met Esmee"]))
        #expect(titel > rest)
    }
}
