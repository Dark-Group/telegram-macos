import AssistantKit
import os.log

func installAssistantHooks() {
    guard AssistantSettings().isEnabled else { return }
    os_log("AssistantKit is on")
}
