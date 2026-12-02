# Standalone Release API Contracts

← [Architecture](../architecture.md)

### Standalone release API contracts

The read-only response fields consumed by standalone release checks are described in
[GitHub releases](../api/github-releases.openapi.json),
[Firefox product details](../api/firefox-product-details.openapi.yaml),
[Thunderbird product details](../api/thunderbird-product-details.openapi.yaml) and
[Zed releases](../api/zed-releases.openapi.yaml). These describe Wega's consumed subset;
Wega does not install applications through these APIs. Bruno and UTM use built-in defaults
without changing the signed catalog. Catalog entries and explicitly injected repository
maps retain precedence; UTM additionally requires the macOS `UTM.dmg` artifact.
