import SwiftUI

/// One payment for the project in words, the same as in the launcher on a PC (its paymentHistory.ts).
struct Payment: Identifiable {
    let id, amount, what, how, status, period, refund, transaction: String
    let at: Int, test, receipt, refundable: Bool

    init(_ j: Json) {
        let money = { Self.money(j.int($0), j.text("currency")) }, provider = j.text("provider"), method = j.text("method"), state = j.text("status")
        id = j.text("id")
        at = j.int("at")
        amount = money("amount")
        (test, receipt, refundable) = (j.yes("test"), !j.text("receipt").isEmpty, j.yes("refundable"))
        transaction = j.text("transaction")

        let days = j.int("days"), times: String
        if j.text("kind") == "monthly" { times = j.yes("renewal") ? t("odnowienie subskrypcji", "subscription renewal") : t("co miesiąc", "monthly") } else {
            times = days > 0 ? t("jednorazowo, \(days) dni", "once, \(days) days") : t("jednorazowo", "once")
        }
        what = t(j.text("tierName"), j.text("tierNameEn")) + " · " + times

        let providers = ["stripe": "Stripe", "paypal": "PayPal"]
        let methods = ["card": t("karta", "card"), "blik": "BLIK", "p24": "Przelewy24", "paypal": "PayPal", "link": "Link", "klarna": "Klarna", "revolut_pay": "Revolut Pay", "sepa_debit": "SEPA"]
        how = [providers[provider] ?? provider, method == provider ? "" : methods[method] ?? method].filter { !$0.isEmpty }.joined(separator: " · ")

        switch state {
        case "paid": status = t("opłacona", "paid")
        case "pending": status = t("oczekuje", "pending")
        case "failed": status = t("nieudana", "failed")
        case "refunded": status = t("zwrócona", "refunded")
        case "partially_refunded": status = t("częściowo zwrócona", "partly refunded") + " (\(money("refundedAmount")))"
        case "disputed": status = t("spór", "disputed")
        case "mismatch": status = t("do wyjaśnienia", "being looked into")
        default: status = state
        }

        if let p = j.object("period") {
            let end = p.has("to") ? Self.day(p.int("to")) : t("bez terminu", "no end"), ended = Self.day(p.int("endedAt"))
            period = Self.day(p.int("from")) + " – " + end + (p.has("endedAt") ? t(" (zakończone \(ended))", " (ended \(ended))") : "")
        } else { period = "" }

        let r = j.object("refund") ?? [:], answer = r.text("answer")
        switch r.text("status") {
        case "pending": refund = t("Prośba o zwrot: oczekuje na decyzję", "Refund request: waiting for a decision")
        case "approved": refund = t("Zwrot zaakceptowany, pieniądze są w drodze", "Refund accepted, the money is on its way")
        case "rejected": refund = t("Prośba o zwrot odrzucona", "Refund request rejected") + (answer.isEmpty ? "" : ": " + answer)
        case "refunded": refund = state.contains("refunded") ? "" : t("Zwrócono", "Refunded")
        default: refund = ""
        }
    }

    private static var place: Locale { Locale(identifier: t("pl_PL", "en_GB")) }
    static func day(_ ms: Int, _ hour: Date.FormatStyle.TimeStyle = .omitted) -> String {
        Date(timeIntervalSince1970: Double(ms) / 1000).formatted(Date.FormatStyle(date: .abbreviated, time: hour, locale: place))
    }
    /// Amounts come in the currency's smallest part.
    static func money(_ minor: Int, _ currency: String) -> String { (Decimal(minor) / 100).formatted(.currency(code: currency.uppercased()).locale(place)) }
}

/// The account's own payments for the project. Paying and asking for a refund happen on the website, as on a PC.
struct Payments: View {
    @Environment(\.dismiss) private var dismiss
    private static let some = 10
    @State private var from = 0
    @State private var got: (at: Int, list: [Payment], total: Int)?
    @State private var trouble: String?
    @State private var asking = false

    var body: some View {
        ZStack {
            Color.panel.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(t("Historia płatności", "Payment history")).font(.outfit(18, bold: true)).accessibilityAddTraits(.isHeader)
                        Spacer(minLength: 0)
                        Tool(sign: Sign.close, name: t("Zamknij", "Close")) { dismiss() }
                    }
                    if let trouble { Note(trouble, .bad) } else if got == nil { Note(t("Wczytuję…", "Loading…")) }
                    if let got {
                        if got.list.isEmpty { Note(t("Nie ma jeszcze żadnych płatności.", "There are no payments yet.")) }
                        ForEach(got.list) { one($0) }
                        HStack {
                            if got.at > 0 { Small(t("Nowsze", "Newer")) { from = max(0, got.at - Self.some) } }
                            if got.at + Self.some < got.total { Small(t("Starsze", "Older")) { from = got.at + Self.some } }
                        }
                    }
                }
                .padding(20)
            }
        }
        .font(.outfit(15)).foregroundStyle(Color.ink).preferredColorScheme(Dress.shared.scheme)
        .task(id: from) { await load() }
    }

    private func load() async {
        do {
            let j = try await Social.shared.call("GET", "/v1/me/support/payments?limit=\(Self.some)&offset=\(from)")
            got = (from, j.list("payments").map(Payment.init), j.int("total"))
            trouble = nil
        } catch {
            if Task.isCancelled { return }
            trouble = (error as? SocialError)?.status == 404 ? t("Ten serwer nie pokazuje płatności.", "This server does not show payments.") : error.localizedDescription
            // so that the same button asks again
            if let got { from = got.at }
        }
    }

    private func one(_ p: Payment) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(p.what).frame(maxWidth: .infinity, alignment: .leading)
                Text(p.amount)
            }
            .font(.outfit(15, bold: true))
            Note([Payment.day(p.at, .shortened), p.how, p.status, p.test ? "TEST" : ""].filter { !$0.isEmpty }.joined(separator: " · "))
            if !p.period.isEmpty { Note(t("Korzyści: ", "Benefits: ") + p.period) }
            if !p.refund.isEmpty { Note(p.refund, .gold) }
            if !p.transaction.isEmpty { Note(t("Transakcja: ", "Transaction: ") + p.transaction).textSelection(.enabled) }
            if p.receipt || p.refundable {
                Flow {
                    if p.receipt { Small(t("Potwierdzenie", "Receipt")) { receipt(p) }.disabled(asking) }
                    if p.refundable, let url = URL(string: Social.shared.server + t("/konto#wsparcie", "/account#wsparcie")) { Small(t("Poproś o zwrot", "Ask for a refund")) { UIApplication.shared.open(url) } }
                }
                .padding(.top, 4)
            }
        }
        .padding(12).glass(12, fill: .well)
    }

    private func receipt(_ p: Payment) {
        asking = true
        Task {
            defer { asking = false }
            do {
                let address = try await Social.shared.call("GET", "/v1/me/support/payments/\(p.id)/receipt").text("url")
                guard address.hasPrefix("https://"), let url = URL(string: address) else { throw Problem(t("Potwierdzenie nie jest jeszcze dostępne.", "The receipt is not available yet.")) }
                trouble = nil
                await UIApplication.shared.open(url)
            } catch { trouble = error.localizedDescription }
        }
    }
}
