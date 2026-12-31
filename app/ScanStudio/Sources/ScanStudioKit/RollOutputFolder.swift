import Foundation
import Darwin

/// Selection is observational. The engine still checks the live folders at admission.
enum RollOutputFolder {
    struct Problem: Error, Equatable { let message: String }

    private static func metadata(_ output: OutputRecipe) -> [(String, String)] {
        var result: [(String, String)] = []
        if output.archive.enabled { result.append(("Master TIFF", output.archive.destination)) }
        if output.positive.enabled {
            result.append(("Positive \(output.positive.fileFormat.rawValue.uppercased())", output.positive.destination))
        }
        if output.preview.enabled {
            result.append(("Positive \(output.preview.fileFormat.rawValue.uppercased())", output.preview.destination))
        }
        return result
    }

    private static func rule(_ roles: [String]) -> String {
        let name = roles.formatted(.list(type: .and))
        return "\(name) \(roles.count == 1 ? "needs" : "need") a folder inside the roll."
    }

    static func prompt(root: String, outputs: OutputRecipe) -> String {
        let roles = metadata(outputs).map(\.0)
        let detail = roles.isEmpty && outputs.rawExport.enabled
            ? "Raw exports can go outside this roll."
            : roles.isEmpty ? "Enable an output before scanning." : rule(roles)
        return "Roll folder\n\(root)\n\n\(detail)"
    }

    static func restriction(root: String, outputs: OutputRecipe) -> String? {
        let prefix = root.hasSuffix("/") ? root : root + "/"
        let rejected = metadata(outputs).compactMap { role, path -> String? in
            let inside = path.utf8.elementsEqual(root.utf8) || path.utf8.starts(with: prefix.utf8)
            return inside && !path.split(separator: "/").contains("..") ? nil : role
        }
        return rejected.isEmpty ? nil : rule(rejected)
    }

    static func selection(
        folder: URL, root: String, preview: (String) -> OutputRecipe
    ) -> Result<String, Problem> {
        var isDirectory: ObjCBool = false
        guard folder.isFileURL, root.hasPrefix("/"),
              FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            return .failure(Problem(message: "Choose an available folder."))
        }
        // Resolve a picked alias now. Use the roll's own spelling for this root
        // so the exact recipe sent to the engine is the one just validated.
        let physical = folder.resolvingSymlinksInPath().path
        let anchor = URL(fileURLWithPath: root).resolvingSymlinksInPath().path
        let prefix = anchor.hasSuffix("/") ? anchor : anchor + "/"
        let path: String
        if physical.utf8.elementsEqual(anchor.utf8) {
            path = root
        } else if physical.utf8.starts(with: prefix.utf8) {
            path = (root.hasSuffix("/") ? root : root + "/") + physical.dropFirst(prefix.count)
        } else {
            path = physical
        }
        guard path == path.trimmingCharacters(in: .whitespacesAndNewlines),
              access(path, W_OK | X_OK) == 0 else {
            return .failure(Problem(message: "Choose a writable folder without trailing spaces."))
        }
        let outputs = preview(path)
        if let reason = restriction(root: root, outputs: outputs) { return .failure(Problem(message: reason)) }
        var folders = metadata(outputs)
        if outputs.rawExport.enabled { folders.append(("Raw export", outputs.rawExport.destination)) }
        // OutputDestination appends at most one cleaned folder component.
        // A missing child can be created at scan time. Never create it here.
        for (role, destination) in folders where destination != path {
            var entry = stat()
            if lstat(destination, &entry) == 0 {
                if (entry.st_mode & S_IFMT) == S_IFDIR && access(destination, W_OK | X_OK) == 0 { continue }
            } else if errno == ENOENT {
                continue
            }
            return .failure(Problem(message: "\(role) needs a writable folder. Check the output folder name."))
        }
        return .success(path)
    }
}
