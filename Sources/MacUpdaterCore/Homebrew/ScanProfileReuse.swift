package struct ScanProfileReuse {
    package let known: [CaskArtifactProfile]
    package let missing: [String]

    package init(tokens: Set<String>, info: BrewCaskInfo?) {
        known = info?.profiles.filter { tokens.contains($0.token) } ?? []
        missing = tokens.subtracting(known.map(\.token)).sorted()
    }
}
