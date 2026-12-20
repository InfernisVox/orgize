import Foundation
import Testing
@testable import OrguysCore

@Suite struct ReceiptTests {
    let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 12))!
    func day(_ d: Date?) -> [Int?] {
        guard let d else { return [] }
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d); return [c.year, c.month, c.day]
    }

    @Test func supermarket() {
        let r = ReceiptParser.parse(["REWE", "Musterstr. 12", "12345 Berlin", "UID Nr.: DE812706034", "EUR", "MILCH 1,09 B", "BROT 2,49 B",
                                     "SUMME EUR 13,58", "Geg. BAR EUR 20,00", "Rückgeld BAR EUR 6,42", "Datum: 12.03.2026", "Uhrzeit: 14:35:10 Uhr",
                                     "Steuer % Netto Steuer Brutto", "B= 7,0% 12,69 0,89 13,58"], now: now)
        #expect(r.merchant == "REWE" && r.cents == 1358 && r.category == .personal)
        #expect(day(r.date) == [2026, 3, 12])
    }

    @Test func invoiceWithAmountOnNextRow() {
        let r = ReceiptParser.parse(["Rechnung Nr. 4711", "Buchhandlung am Markt GmbH", "5. Februar 2026", "Nettobetrag 1.100,00 €", "MwSt 19,00 % 209,00 €",
                                     "Gesamtbetrag", "1.309,00 €"], now: now)
        #expect(r.merchant == "Buchhandlung am Markt GmbH" && r.cents == 130900 && r.category == .training)
        #expect(day(r.date) == [2026, 2, 5])
    }

    @Test func noLabelTakesLargestAndIgnoresDatesAndFutures() {
        #expect(ReceiptParser.total(["Kaffee 3,20", "Kuchen 4,50", "Bar 20,00", "12.03.2026"]) == 450)
        #expect(ReceiptParser.amounts("am 12.03.2026 um 19,00%") == [])
        #expect(ReceiptParser.date(["gültig bis 31.12.2030", "01.04.26 12:00"], now: now).map { day($0) } == [2026, 4, 1])
        #expect(ReceiptParser.parse([], now: now) == .init())
    }

    @Test func money() {
        #expect(Money.parse("1.234,56 €") == 123456 && Money.parse("12.50") == 1250 && Money.parse("12") == 1200 && Money.parse("1.234") == 123400)
        #expect(Money.parse("abc") == nil && Money.parse("") == nil && Money.parse("3,5") == 350)
        #expect(Money.text(123456) == "1.234,56" && Money.text(5) == "0,05" && Money.text(100000000) == "1.000.000,00")
    }

    @Test func exportIsSafe() {
        let r = Receipt(file: "x.jpg", merchant: "=A/B", date: now, cents: 1250, category: .travel)
        #expect(ReceiptExport.fileName(r) == "2026-12-20 =A-B 12,50 EUR.jpg")
        let csv = ReceiptExport.csv([(r, "Fahrt & Reise/x.jpg")])
        #expect(csv.contains("20.12.2026;\"'=A/B\";\"Fahrt & Reise\";12,50;"))
    }
}
