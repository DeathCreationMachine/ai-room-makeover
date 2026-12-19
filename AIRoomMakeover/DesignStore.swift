import Foundation
import UIKit

/// Local library of saved designs. Original + result images are
/// files in Documents/Designs; metadata is one JSON file. Nothing
/// here is uploaded — the backend stores generation metadata only.
@MainActor
final class DesignStore: ObservableObject {
    @Published private(set) var projects: [DesignProject] = []

    private let directory: URL
    private var indexURL: URL { directory.appendingPathComponent("index.json") }

    init() {
        let documents = FileManager.default.urls(
            for: .documentDirectory, in: .userDomainMask)[0]
        directory = documents.appendingPathComponent("Designs", isDirectory: true)
        try? FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true)
        load()
    }

    func image(named file: String) -> UIImage? {
        UIImage(contentsOfFile: directory.appendingPathComponent(file).path)
    }

    func fileURL(named file: String) -> URL {
        directory.appendingPathComponent(file)
    }

    @discardableResult
    func save(original: UIImage, result: UIImage,
              roomType: String, style: String) -> DesignProject? {
        let id = UUID()
        let originalFile = "\(id.uuidString)-original.jpg"
        let resultFile = "\(id.uuidString)-result.jpg"
        guard let originalData = original.jpegData(compressionQuality: 0.88),
              let resultData = result.jpegData(compressionQuality: 0.92)
        else { return nil }
        do {
            try originalData.write(to: fileURL(named: originalFile))
            try resultData.write(to: fileURL(named: resultFile))
        } catch { return nil }
        let project = DesignProject(
            id: id,
            title: "\(style) \(roomType.lowercased())",
            roomType: roomType,
            style: style,
            createdAt: Date(),
            originalFile: originalFile,
            resultFile: resultFile)
        projects.insert(project, at: 0)
        persist()
        return project
    }

    func rename(_ project: DesignProject, to title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let index = projects.firstIndex(where: { $0.id == project.id })
        else { return }
        projects[index].title = trimmed
        persist()
    }

    func delete(_ project: DesignProject) {
        try? FileManager.default.removeItem(at: fileURL(named: project.originalFile))
        try? FileManager.default.removeItem(at: fileURL(named: project.resultFile))
        projects.removeAll { $0.id == project.id }
        persist()
    }

    private func load() {
        guard let data = try? Data(contentsOf: indexURL),
              let decoded = try? JSONDecoder().decode([DesignProject].self, from: data)
        else { return }
        projects = decoded.sorted { $0.createdAt > $1.createdAt }
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(projects) {
            try? data.write(to: indexURL)
        }
    }
}
