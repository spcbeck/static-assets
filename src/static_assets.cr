require "./static_assets/version"
require "./static_assets/config"
require "./static_assets/encoding"
require "./static_assets/range"
require "./static_assets/conditional"
require "./static_assets/mime_types"
require "./static_assets/store"
require "./static_assets/handler"

# Production static asset `HTTP::Handler` for Crystal.
#
# Provides immutable caching defaults tuned for Vite fingerprinted builds,
# `ETag`/`Last-Modified` conditional `304` responses, Brotli/Gzip precompressed
# content negotiation, byte `Range`/`206` support, and optional in-memory storage.
module StaticAssets
  # Builds a `StaticAssets::Handler` configured via a `Config` block.
  def self.handler(
    public_dir : String = "public",
    url_prefix : String = "/",
    store : Store? = nil,
    & : Config ->
  ) : Handler
    config = Config.new
    config.public_dir = public_dir
    config.url_prefix = url_prefix
    yield config
    Handler.new(config, store)
  end

  # Builds a `StaticAssets::Handler` with explicit directories or defaults.
  def self.handler(
    public_dir : String = "public",
    url_prefix : String = "/",
    store : Store? = nil,
  ) : Handler
    config = Config.new
    config.public_dir = public_dir
    config.url_prefix = url_prefix
    Handler.new(config, store)
  end

  # Embeds a file at compile time as `Bytes` for use with `MemoryStore#add`.
  macro embed_file(path)
    {{ read_file(path) }}.to_slice
  end
end
