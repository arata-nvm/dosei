import DoseiCore
import Foundation

/// Nikky のログイン状態。保存するのは Nikky のセッションの Cookie だけ（iCloud キーチェーン。iPhone と Mac で共有される）。
enum NikkyAccount {
    private static let keychainAccount = "nikky-cookie"

    static var cookie: String? {
        get { Keychain.get(keychainAccount) }
        set { Keychain.set(newValue, for: keychainAccount) }
    }
}
