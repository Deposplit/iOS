import Foundation

/// The pages on deposplit.com that Settings links to. Each URL serves both languages: the site
/// answers in whichever one the browser asks for, so the page opens in the phone's language.
/// Android's `Website.kt` and phon's settings page link to the same four.
enum Website {
    static let support = URL(string: "https://www.deposplit.com/support")!
    static let privacyPolicy = URL(string: "https://www.deposplit.com/legalese/pp")!
    static let termsOfService = URL(string: "https://www.deposplit.com/legalese/tos")!
    static let imprint = URL(string: "https://www.deposplit.com/legalese/imprint")!
}
