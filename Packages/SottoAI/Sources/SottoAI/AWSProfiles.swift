import Foundation

public enum AWSProfiles {
    /// Profile names in file order. Empty if the file can't be read.
    public static func names(
        configFile: URL = .homeDirectory.appending(path: ".aws/config")
    ) -> [String] {
        guard let config = try? String(contentsOf: configFile, encoding: .utf8) else { return [] }
        return names(in: config)
    }

    static func names(in config: String) -> [String] {
        var names: [String] = []
        for line in config.split(whereSeparator: \.isNewline) {
            // `[default]`, `[profile work]` or `[profile "my work"]`; other sections aren't profiles.
            guard let match = line.wholeMatch(of: /\s*\[\s*(?:(default)|profile\s+"?([^"\]]+?)"?)\s*\].*/),
                  let name = match.1 ?? match.2
            else { continue }
            if !names.contains(String(name)) { names.append(String(name)) }
        }
        return names
    }
}
