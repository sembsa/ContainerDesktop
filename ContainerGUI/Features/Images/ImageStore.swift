import Foundation
import Observation

@MainActor @Observable
final class ImageStore {
    var items: [ImageInfo] = []
    var isLoading = false
    var error: CLIError?

    private let cli = ContainerCLI.shared

    func refresh() async {
        if items.isEmpty { isLoading = true }
        defer { isLoading = false }
        do {
            items = try await cli.json(["image", "ls"], as: [ImageInfo].self)
            error = nil
        } catch let cliError as CLIError {
            error = cliError
        } catch {
            self.error = .command(exitCode: -1, stderr: error.localizedDescription)
        }
    }

    func remove(_ image: ImageInfo, force: Bool = false) async throws {
        var args = ["image", "rm"]
        if force { args.append("--force") }
        args.append(image.reference)
        try await cli.run(args)
        await refresh()
    }

    /// Untagged images only, unless `all`: then every image no container uses.
    func prune(all: Bool) async throws {
        try await cli.run(["image", "prune"] + (all ? ["--all"] : []))
        await refresh()
    }

    func tag(_ image: ImageInfo, newReference: String) async throws {
        try await cli.run(["image", "tag", image.reference, newReference])
        await refresh()
    }

    func inspect(_ reference: String) async throws -> [ImageInspect] {
        try await cli.json(["image", "inspect", reference], as: [ImageInspect].self, appendFormat: false)
    }
}
