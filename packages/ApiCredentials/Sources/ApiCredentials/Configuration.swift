import Foundation

public enum Configuration : String {
    enum Error: Swift.Error {
        case missingKey, invalidValue
    }
    case source = "SOURCE"
    case apiId = "ASSISTANT_API_ID" // ASSISTANT-HOOK
    case apiHash = "ASSISTANT_API_HASH" // ASSISTANT-HOOK
    
    public static func value(for key: Configuration) -> String? {
        guard let value = Bundle.main.infoDictionary?[key.rawValue] as? String else {
            return nil
        }
        return value
    }
}
