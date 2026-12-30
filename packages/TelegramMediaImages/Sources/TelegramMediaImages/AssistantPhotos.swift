import Foundation
import TGUIKit
import TelegramMediaResources
import SwiftSignalKit
import TelegramCore

extension AssistantPhotoResource: LocalMediaBoxResource {}

public enum AssistantPhotos {
    public static var load: ((String) -> Signal<Data?, NoError>)?

    public static func signal(_ image: TelegramMediaImage, scale: CGFloat) -> Signal<ImageDataTransformation, NoError>? {
        guard let resource = image.representations.last?.resource as? AssistantPhotoResource, let load else { return nil }
        return load(resource.file) |> mapToSignal { data in
            data.map { .single(LoomMediaImages.localTransformation(data: $0, scale: scale, applyOrientation: true, isComplete: !resource.isSmall)) } ?? .complete()
        }
    }
}
