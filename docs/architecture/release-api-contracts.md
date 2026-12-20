# Standalone Release API Contracts

← [Architecture](../architecture.md)

### Standalone release API contracts

The read-only response fields consumed by standalone release checks are described in
[GitHub releases](../api/github-releases.openapi.json),
[Firefox product details](../api/firefox-product-details.openapi.yaml),
[Thunderbird product details](../api/thunderbird-product-details.openapi.yaml),
[Zed releases](../api/zed-releases.openapi.yaml) and
[Microsoft Edge packages](../api/microsoft-edge-products.openapi.yaml). These describe Wega's consumed subset;
Wega does not install applications through these APIs. Bruno and UTM use built-in defaults
without changing the signed catalog. Catalog entries and explicitly injected repository
maps retain precedence; UTM additionally requires the macOS `UTM.dmg` artifact.

Microsoft Edge compares published packages for exact Stable, Beta and Dev bundle
identities. Its enterprise feed does not establish client rollout eligibility. The action
opens the official download page and no artifact URL from the API is used for installation.
