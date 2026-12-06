require "http"
require "uri"
require "./conditional"
require "./config"
require "./range"
require "./store"

module StaticAssets
  # `HTTP::Handler` for serving production static assets with immutable caching,
  # `ETag` / `304 Not Modified`, Brotli/Gzip precompression, `Accept-Ranges` / `206`,
  # and strict path-traversal rejection.
  class Handler
    include HTTP::Handler

    getter config : Config
    getter store : Store

    def initialize(@config : Config = Config.new, store : Store? = nil)
      @store = store || DiskStore.new(@config.public_dir)
    end

    def call(context : HTTP::Server::Context) : Nil
      method = context.request.method
      unless method == "GET" || method == "HEAD"
        call_next(context)
        return
      end

      raw_path = context.request.path
      rel_raw = strip_prefix(raw_path)
      if rel_raw.nil?
        call_next(context)
        return
      end

      sanitized = sanitize_path(rel_raw)
      if sanitized.nil?
        context.response.respond_with_status(HTTP::Status::BAD_REQUEST)
        return
      end

      resolved = resolve_asset_with_index(
        sanitized,
        raw_path.ends_with?('/'),
        context.request.headers["Accept-Encoding"]?,
      )

      if resolved.nil?
        if @config.fallthrough?
          call_next(context)
        else
          context.response.respond_with_status(HTTP::Status::NOT_FOUND)
        end
        return
      end

      serve_asset(context, resolved, raw_path, head: method == "HEAD")
    end

    private def strip_prefix(request_path : String) : String?
      prefix = @config.normalized_prefix
      return request_path if prefix.empty?
      return "/" if request_path == prefix

      prefix_slash = "#{prefix}/"
      request_path[prefix.size..] if request_path.starts_with?(prefix_slash)
    end

    private def sanitize_path(raw_path : String) : String?
      decoded = URI.decode(raw_path)
      return if decoded.includes?('\0') || decoded.includes?('\\')

      parts = [] of String
      decoded.split('/').each do |segment|
        next if segment.empty? || segment == "."
        if segment == ".."
          return if parts.empty?
          parts.pop
        else
          parts << segment
        end
      end

      parts.join('/')
    rescue ArgumentError
      nil
    end

    private def resolve_asset_with_index(
      sanitized : String,
      trailing_slash : Bool,
      accept_encoding : String?,
    ) : ResolvedAsset?
      if sanitized.empty?
        if index = @config.index_file
          return @store.resolve(index.lstrip('/'), accept_encoding, @config.precompressed?)
        end
        return
      end

      unless trailing_slash
        if asset = @store.resolve(sanitized, accept_encoding, @config.precompressed?)
          return asset
        end
      end

      if index = @config.index_file
        if trailing_slash || @store.directory?(sanitized)
          @store.resolve("#{sanitized}/#{index.lstrip('/')}", accept_encoding, @config.precompressed?)
        end
      end
    end

    private def serve_asset(
      context : HTTP::Server::Context,
      asset : ResolvedAsset,
      request_path : String,
      head : Bool,
    ) : Nil
      etag = @config.etag? ? asset.etag : nil
      last_modified = @config.last_modified? ? asset.last_modified : nil

      apply_response_headers(context.response.headers, asset, request_path, etag, last_modified)

      if Conditional.not_modified?(context.request.headers, etag, last_modified)
        context.response.status = HTTP::Status::NOT_MODIFIED
        return
      end

      write_range_or_body(context, asset, etag, last_modified, head)
    end

    private def apply_response_headers(
      headers : HTTP::Headers,
      asset : ResolvedAsset,
      request_path : String,
      etag : String?,
      last_modified : Time?,
    ) : Nil
      headers["Content-Type"] = asset.content_type
      headers["Cache-Control"] = @config.immutable?(request_path) ? @config.immutable_cache_control : @config.default_cache_control
      headers["Vary"] = "Accept-Encoding" if asset.has_compressed_variants?
      headers["Accept-Ranges"] = "bytes"

      if encoding_header = asset.encoding.content_encoding
        headers["Content-Encoding"] = encoding_header
      end

      headers["ETag"] = etag if etag
      headers["Last-Modified"] = HTTP.format_time(last_modified) if last_modified

      if custom = @config.headers
        custom.each do |name, value|
          headers[name] = value
        end
      end
    end

    private def write_range_or_body(
      context : HTTP::Server::Context,
      asset : ResolvedAsset,
      etag : String?,
      last_modified : Time?,
      head : Bool,
    ) : Nil
      response = context.response
      range_result = RangeParser.parse(
        context.request.headers["Range"]?,
        asset.size,
        etag: etag,
        last_modified: last_modified,
        if_range: context.request.headers["If-Range"]?,
      )

      case range_result.status
      when RangeStatus::Unsatisfiable
        response.status = HTTP::Status::RANGE_NOT_SATISFIABLE
        response.headers["Content-Range"] = "bytes */#{asset.size}"
      when RangeStatus::Satisfied
        if byte_range = range_result.range
          response.status = HTTP::Status::PARTIAL_CONTENT
          response.headers["Content-Range"] = byte_range.content_range(asset.size)
          response.content_length = byte_range.length
          asset.write_to(response, byte_range.first, byte_range.length) unless head
        end
      when RangeStatus::None, RangeStatus::Ignored
        response.status = HTTP::Status::OK
        response.content_length = asset.size
        asset.write_to(response) unless head
      end
    end
  end
end
