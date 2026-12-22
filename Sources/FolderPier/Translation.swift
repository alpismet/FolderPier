import Foundation

func tr(_ key: String) -> String {
    #if PACKAGED_APP
    let resources = Bundle.main
    #else
    let resources = Bundle.module
    #endif
    return resources.localizedString(forKey: key, value: nil, table: "Localizable")
}
