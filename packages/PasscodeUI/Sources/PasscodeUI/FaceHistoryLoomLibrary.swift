import AppKit
import FaceCheck
import LoomCore
import LoomTelegram
import LoomUI

@available(macOS 14.0, *)
enum FaceHistoryLoomLibrary {
    private static let mostShown = 300

    static func make(_ journal: FaceJournal) -> LoomLibraries {
        let libraries = LoomLibraries([LoomTelegramLibraries.faceHistory])
        libraries.implementSource("faceHistory.state") { _, _, update in
            let reload = {
                journal.events { events in
                    let record = record(events)
                    DispatchQueue.main.async { update(record) }
                }
            }
            reload()
            let observer = NotificationCenter.default.addObserver(forName: FaceJournal.changed, object: nil, queue: .main) { _ in reload() }
            return { NotificationCenter.default.removeObserver(observer) }
        }
        return libraries
    }

    static func record(_ events: [FaceEvent]) -> Value {
        return .record([
            "ready": .bool(true),
            "count": .int(events.count),
            "events": .list(events.prefix(mostShown).map { event in
                .record([
                    "id": .string(event.id),
                    "date": .double(event.date.timeIntervalSince1970.rounded(.down)),
                    "place": .string(event.place.rawValue),
                    "outcome": .string(event.outcome.rawValue),
                    "suspicious": .bool(event.outcome.isSuspicious),
                    "picture": .bool(event.hasPicture),
                ])
            }),
            "checks": .list(events.map { event in
                .record([
                    "date": .double(event.date.timeIntervalSince1970),
                    "place": .string(event.place.rawValue),
                    "outcome": .string(event.outcome.rawValue),
                    "likeness": .double(event.likeness),
                    "live": .double(event.live),
                    "reason": event.reason.map(Value.string) ?? .null,
                    "seconds": event.seconds.map(Value.double) ?? .null,
                ])
            }),
        ])
    }

    static func media(_ element: Element, _ journal: FaceJournal) -> LoomNativeControl? {
        let id = element.style.image
        guard id.hasPrefix("faceHistory:") else { return nil }
        return FaceHistoryPicture(String(id.dropFirst("faceHistory:".count)), journal)
    }
}

@available(macOS 14.0, *)
private final class FaceHistoryPicture: LoomNativeControl {
    let view = NSView()

    init(_ id: String, _ journal: FaceJournal) {
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.gray.withAlphaComponent(0.2).cgColor
        view.layer?.cornerRadius = 10
        view.layer?.masksToBounds = true
        view.layer?.contentsGravity = .resizeAspectFill
        journal.picture(id) { data in
            let picture = data.flatMap(NSImage.init(data:))
            DispatchQueue.main.async { [weak self] in self?.view.layer?.contents = picture }
        }
    }

    func update(_ element: Element, theme: LoomTheme, animated: Bool) {
    }
}
