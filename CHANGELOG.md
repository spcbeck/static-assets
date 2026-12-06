# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.1.1] - 2026-12-06

### Fixed

- Replaced tuple-return multi-assignment with private typed `record` structs in `EncodingNegotiator` and `DiskStore` to avoid a Crystal `1.16` compiler bug while preserving identical runtime behavior.

## [0.1.0] - 2026-12-06

### Added

- Initial release of `static-assets` (`StaticAssets::Handler`, `StaticAssets::Config`, `StaticAssets::DiskStore`, `StaticAssets::MemoryStore`).
- Immutable `Cache-Control` rules tailored for Vite fingerprinted assets (`/build/assets/`) plus `immutable_pattern` regex matching.
- RFC 9110 `Accept-Encoding` negotiation for `.br` and `.gz` precompressed sidecars with `Vary: Accept-Encoding` and per-encoding `ETag` suffixes.
- `ETag` / `If-None-Match` and `Last-Modified` / `If-Modified-Since` conditional `304 Not Modified` responses.
- Byte `Range` (`206 Partial Content` / `416 Range Not Satisfiable`) and `If-Range` support.
- Symlink-safe path traversal guarding in `DiskStore` and `StaticAssets::Handler`.
- Compile-time `StaticAssets.embed_file` helper and `MemoryStore.from_dir` for single-binary deployments.
