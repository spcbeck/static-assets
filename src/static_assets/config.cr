module StaticAssets
  # Configuration for `StaticAssets::Handler`.
  #
  # Defaults are tuned for Vite production builds served alongside `vite-crystal`:
  # `/build/assets/*` paths are marked `immutable` with a 1-year `max-age`,
  # `.br` and `.gz` precompressed sidecars are served automatically, and
  # non-immutable files default to `public, max-age=0, must-revalidate`.
  class Config
    property public_dir : String
    property url_prefix : String
    property immutable_paths : Array(String)
    property immutable_pattern : Regex?
    property immutable_cache_control : String
    property default_cache_control : String
    property? precompressed : Bool
    property? etag : Bool
    property? last_modified : Bool
    property? fallthrough : Bool
    property index_file : String?
    property headers : Hash(String, String)?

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

    def self.new(& : self ->) : self
      config = new
      yield config
      config
    end

    # Returns `url_prefix` normalized to a leading `/` without a trailing `/` (or `""` for root `"/"`).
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
