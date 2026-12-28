import Foundation
import HTMLBubbles
import WidgetEngineXPC

func installWidgetEngineService() {
    WidgetEngineXPC.install(resolvingServiceName: { WidgetEngineXPC.embeddedServiceName() ?? "org.darkgroup.messenger.WidgetService" }) // ASSISTANT-HOOK
    HTMLWidgetSnapshot.previewHostFactory = { html, theme, width, options, renderer in
        WidgetEngineXPC.makePreviewHost(html: html, theme: theme, width: width, options: options, renderer: renderer)
    }
}
