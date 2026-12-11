module StaticAssets
  # Configuration for `StaticAssets::Handler`.
  #
  # Defaults are tuned for Vite production builds served alongside `vite-crystal`:
  # `/build/assets/*` paths are marked `immutable` with a 1-year `max-age`,
  # `.br` and `.gz` precompressed sidecars are served automatically, and
  # non-immutable files default to `public, max-age=0, must-revalidate`.
  class Config
    # Root directory for `DiskStore` when no custom `store` is supplied. Defaults to `"public"`.
    property public_dir : String

    # Request path prefix handled by `StaticAssets::Handler`. Defaults to `"/"`.
    property url_prefix : String

    # Request path prefixes that receive `immutable_cache_control`. Defaults to `["/build/assets/"]`.
    property immutable_paths : Array(String)

    # Optional `Regex` for matching fingerprinted immutable paths. Defaults to `nil`.
    property immutable_pattern : Regex?

    # `Cache-Control` header emitted for immutable paths. Defaults to `"public, max-age=31536000, immutable"`.
    property immutable_cache_control : String

    # `Cache-Control` header emitted for non-immutable paths. Defaults to `"public, max-age=0, must-revalidate"`.
    property default_cache_control : String

    # Enables serving precompressed `.br` and `.gz` sidecar files matching `Accept-Encoding`. Defaults to `true`.
    property? precompressed : Bool

    # Emits `ETag` headers and honors conditional `If-None-Match` requests. Defaults to `true`.
    property? etag : Bool

    # Emits `Last-Modified` headers and honors conditional `If-Modified-Since` requests. Defaults to `true`.
    property? last_modified : Bool

    # Calls `call_next` when no asset matches; when `false`, responds with `404 Not Found`. Defaults to `true`.
    property? fallthrough : Bool

    # Optional directory index filename (e.g., `"index.html"`). Defaults to `nil`.
    property index_file : String?

    # Optional extra response headers merged onto served assets. Defaults to `nil`.
    property headers : Hash(String, String)?

    # Initializes a `StaticAssets::Config` with optional overrides.
    def initialize(
      @public_dir : String = "public",
      @url_prefix : String = "/",
      @immutable_paths : Array(String) = ["/build/assets/"],
      @immutable_pattern : Regex? = nil,
      @immutable_cache_control : String = "public, max-age=31536000, immutable",
      @default_cache_control : String = "public, max-age=0, must-revalidate",
      @precompressed : Bool = true,
      @etag : Bool = true,
      @last_modified : Bool = true,
      @fallthrough : Bool = true,
      @index_file : String? = nil,
      @headers : Hash(String, String)? = nil,
    )
    end

    # Creates a new `StaticAssets::Config` and yields it to the block.
    def self.new(& : self ->) : self
      config = new
      yield config
      config
    end

    # :nodoc:
    def normalized_prefix : String
      stripped = @url_prefix.strip.strip('/')
      stripped.empty? ? "" : "/#{stripped}"
    end

    # Returns `true` if `request_path` matches any `immutable_paths` prefix or `immutable_pattern`.
    def immutable?(request_path : String) : Bool
      if @immutable_paths.any? { |prefix| request_path.starts_with?(prefix) }
        return true
      end

      if pattern = @immutable_pattern
        return pattern.matches?(request_path)
      end

      false
    end
  end
end
