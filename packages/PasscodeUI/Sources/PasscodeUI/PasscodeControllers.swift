public enum PasscodeMode: Equatable {
    case install
    case change
    case disable
    case walletProtection(enabled: Bool)
    case walletBiometrics(enabled: Bool)
    case strictTouchId // ASSISTANT-HOOK
    case macPassword // ASSISTANT-HOOK
    case face // ASSISTANT-HOOK
    case faceChange(String, Int?) // ASSISTANT-HOOK
    case confirm // ASSISTANT-HOOK
}
