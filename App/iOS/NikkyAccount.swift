import DoseiCore
import Foundation

/// Nikky のログイン状態。保存するのは Nikky のセッションの Cookie だけ（キーチェーン）。
enum NikkyAccount {
    private static let keychainAccount = "nikky-cookie"

    static var cookie: String? {
        get { Keychain.get(keychainAccount) }
        set { Keychain.set(newValue, for: keychainAccount) }
    }
}
