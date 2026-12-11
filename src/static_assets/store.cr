require "digest/sha256"
require "./encoding"
require "./mime_types"

module StaticAssets
  # Resolved asset representation selected for a given request and `Accept-Encoding`.
  struct ResolvedAsset
    getter content_type : String
    getter size : Int64
    getter last_modified : Time
    getter etag : String
    getter encoding : Encoding
    getter? has_compressed_variants : Bool
    getter file_path : String?
    getter bytes : Bytes?

    def initialize(
      @content_type : String,
      @size : Int64,
      @last_modified : Time,
      @etag : String,
      @encoding : Encoding,
      @has_compressed_variants : Bool,
      @file_path : String? = nil,
      @bytes : Bytes? = nil,
    )
    end

    # Streams the full representation or a byte sub-range directly to `io`.
    def write_to(io : IO, offset : Int64 = 0_i64, length : Int64? = nil) : Nil
      write_len = length || (@size - offset)
      return if write_len <= 0

      if slice = @bytes
        io.write(slice[offset, write_len])
        return
      end

      if path = @file_path
        File.open(path, "rb") do |file|
          file.seek(offset) if offset > 0
          IO.copy(file, io, limit: write_len)
        end
      end
    end
  end

  # Storage backend abstraction for `StaticAssets::Handler`.
  module Store
    # Resolves `relative_path` (slash-delimited, without leading `/`) and selects the
    # preferred representation according to `accept_encoding`.
    abstract def resolve(
      relative_path : String,
      accept_encoding : String?,
      precompressed : Bool = true,
    ) : ResolvedAsset?

    # Returns `true` if `relative_path` resolves to a directory (for `index_file` fallback).
    def directory?(relative_path : String) : Bool
      false
    end
  end

  # Filesystem-backed asset store with symlink-escape protection and `.br`/`.gz` sidecars.
  class DiskStore
    include Store

    private record SelectedVariant, path : String, info : File::Info, encoding : Encoding

    getter root : String

    def initialize(root : String = "public")
      @root = File.expand_path(root)
      @real_root = nil.as(String?)
    end

    def directory?(relative_path : String) : Bool
      real_root = resolve_real_root
      return false if real_root.nil?

      candidate = join_relative(real_root, relative_path)
      return false if candidate.nil?

      lstat = File.info?(candidate, follow_symlinks: false)
      return false if lstat.nil?

      resolved = lstat.symlink? ? File.realpath(candidate) : verify_non_symlink_parent(real_root, candidate)
      return false if resolved.nil? || !within_root?(real_root, resolved)

      lstat.symlink? ? File.directory?(resolved) : lstat.type.directory?
    rescue File::NotFoundError | File::Error
      false
    end

    def resolve(
      relative_path : String,
      accept_encoding : String?,
      precompressed : Bool = true,
    ) : ResolvedAsset?
      real_root = resolve_real_root
      return if real_root.nil?

      base_resolved = resolve_base_file(real_root, relative_path)
      return if base_resolved.nil?

      base_path, base_info, parent_real = base_resolved

      br_resolved = precompressed ? resolve_sidecar(real_root, parent_real, "#{base_path}.br") : nil
      gz_resolved = precompressed ? resolve_sidecar(real_root, parent_real, "#{base_path}.gz") : nil
      has_variants = !br_resolved.nil? || !gz_resolved.nil?

      encoding = EncodingNegotiator.negotiate(accept_encoding, !br_resolved.nil?, !gz_resolved.nil?)
      selected = select_variant(base_path, base_info, br_resolved, gz_resolved, encoding)

      ResolvedAsset.new(
        content_type: MimeTypes.for_path(base_path),
        size: selected.info.size,
        last_modified: base_info.modification_time,
        etag: build_weak_etag(base_info.size, base_info.modification_time, selected.encoding),
        encoding: selected.encoding,
        has_compressed_variants: has_variants,
        file_path: selected.path,
      )
    end

    private def select_variant(
      base_path : String,
      base_info : File::Info,
      br_resolved : {String, File::Info}?,
      gz_resolved : {String, File::Info}?,
      encoding : Encoding,
    ) : SelectedVariant
      resolved = case encoding
                 when Encoding::Brotli then br_resolved
                 when Encoding::Gzip   then gz_resolved
                 end

      if resolved
        return SelectedVariant.new(resolved[0], resolved[1], encoding)
      end

      SelectedVariant.new(base_path, base_info, Encoding::Identity)
    end

    private def resolve_real_root : String?
      if cached = @real_root
        return cached
      end

      resolved = File.realpath(@root)
      @real_root = resolved
      resolved
    rescue File::NotFoundError | File::Error
      nil
    end

    private def resolve_base_file(real_root : String, relative_path : String) : {String, File::Info, String}?
      candidate = join_relative(real_root, relative_path)
      return if candidate.nil?

      lstat = File.info?(candidate, follow_symlinks: false)
      return if lstat.nil?

      if lstat.symlink?
        resolved = File.realpath(candidate)
        return unless within_root?(real_root, resolved)

        info = File.info?(resolved, follow_symlinks: false)
        return unless info && info.type.file?

        parent_real = File.dirname(resolved)
        return unless within_root?(real_root, parent_real)

        return {resolved, info, parent_real}
      end

      return unless lstat.type.file?

      parent_real = File.realpath(File.dirname(candidate))
      return unless within_root?(real_root, parent_real)

      {File.join(parent_real, File.basename(candidate)), lstat, parent_real}
    rescue File::NotFoundError | File::Error
      nil
    end

    private def verify_non_symlink_parent(real_root : String, candidate : String) : String?
      parent_real = File.realpath(File.dirname(candidate))
      return unless within_root?(real_root, parent_real)

      File.join(parent_real, File.basename(candidate))
    end

    private def resolve_sidecar(
      real_root : String,
      parent_real : String,
      candidate_path : String,
    ) : {String, File::Info}?
      info = File.info?(candidate_path, follow_symlinks: false)
      return if info.nil?

      if info.symlink?
        resolved = File.realpath(candidate_path)
        return unless within_root?(real_root, resolved)

        target_info = File.info?(resolved, follow_symlinks: false)
        return unless target_info && target_info.type.file?

        return {resolved, target_info}
      end

      return unless info.type.file?

      {File.join(parent_real, File.basename(candidate_path)), info}
    rescue File::NotFoundError | File::Error
      nil
    end

    private def join_relative(base : String, relative_path : String) : String?
      trimmed = relative_path.lstrip('/')
      return if trimmed.empty? || trimmed.includes?('\0') || trimmed.includes?('\\')

      segments = trimmed.split('/')
      return if segments.any? { |seg| seg.empty? || seg == "." || seg == ".." }

      File.join(base, File.join(segments))
    end

    private def within_root?(real_root : String, target : String) : Bool
      return true if target == real_root
      prefix = real_root == "/" ? "/" : "#{real_root}/"
      target.starts_with?(prefix)
    end

    private def build_weak_etag(size : Int64, mtime : Time, encoding : Encoding) : String
      "W/\"#{size.to_s(16)}-#{mtime.to_unix.to_s(16)}#{encoding.etag_suffix}\""
    end
  end

  # In-memory asset store for single-binary deployments (`MemoryStore.from_dir` or `embed_file`).
  class MemoryStore
    include Store

    private record Entry,
      content_type : String,
      identity : Bytes,
      brotli : Bytes?,
      gzip : Bytes?,
      last_modified : Time,
      etag_base : String

    def initialize
      @entries = Hash(String, Entry).new
    end

    # Registers an asset in memory with a SHA-256 strong ETag and optional precompressed variants.
    def add(
      path : String,
      data : Bytes | String,
      content_type : String? = nil,
      last_modified : Time = Time.utc,
      brotli : (Bytes | String)? = nil,
      gzip : (Bytes | String)? = nil,
    ) : self
      normalized = normalize_key(path)
      raise ArgumentError.new("Asset path cannot be empty") if normalized.empty?

      identity = data.is_a?(String) ? data.to_slice : data
      br_bytes = to_bytes(brotli)
      gz_bytes = to_bytes(gzip)
      digest = Digest::SHA256.hexdigest(identity)[0, 16]

      @entries[normalized] = Entry.new(
        content_type: content_type || MimeTypes.for_path(normalized),
        identity: identity,
        brotli: br_bytes,
        gzip: gz_bytes,
        last_modified: last_modified,
        etag_base: digest,
      )
      self
    end

    # Loads an entire directory tree into memory, automatically pairing `.br` and `.gz` sidecars.
    def self.from_dir(dir : String) : MemoryStore
      store = new
      expanded = File.expand_path(dir)
      return store unless File.directory?(expanded)

      base_files = [] of String
      Dir.glob(File.join(expanded, "**", "*"), match: File::MatchOptions::DotFiles) do |full_path|
        next unless File.file?(full_path)
        next if full_path.ends_with?(".br") || full_path.ends_with?(".gz")
        base_files << full_path
      end

      base_files.each do |full_path|
        rel = Path[full_path].relative_to(expanded).to_posix.to_s
        data = File.read(full_path).to_slice
        info = File.info(full_path)
        br_path = "#{full_path}.br"
        gz_path = "#{full_path}.gz"

        store.add(
          rel,
          data,
          last_modified: info.modification_time,
          brotli: File.file?(br_path) ? File.read(br_path).to_slice : nil,
          gzip: File.file?(gz_path) ? File.read(gz_path).to_slice : nil,
        )
      end

      store
    end

    def size : Int32
      @entries.size
    end

    def has_key?(path : String) : Bool
      @entries.has_key?(normalize_key(path))
    end

    def resolve(
      relative_path : String,
      accept_encoding : String?,
      precompressed : Bool = true,
    ) : ResolvedAsset?
      normalized = normalize_key(relative_path)
      entry = @entries[normalized]?
      return if entry.nil?

      br_bytes = precompressed ? entry.brotli : nil
      gz_bytes = precompressed ? entry.gzip : nil
      has_variants = !br_bytes.nil? || !gz_bytes.nil?

      encoding = EncodingNegotiator.negotiate(accept_encoding, !br_bytes.nil?, !gz_bytes.nil?)
      chosen = case encoding
               when Encoding::Brotli then br_bytes || entry.identity
               when Encoding::Gzip   then gz_bytes || entry.identity
               else                       entry.identity
               end

      ResolvedAsset.new(
        content_type: entry.content_type,
        size: chosen.size.to_i64,
        last_modified: entry.last_modified,
        etag: "\"#{entry.etag_base}#{encoding.etag_suffix}\"",
        encoding: encoding,
        has_compressed_variants: has_variants,
        bytes: chosen,
      )
    end

    private def normalize_key(path : String) : String
      path.strip.lstrip('/')
    end

    private def to_bytes(value : (Bytes | String)?) : Bytes?
      case value
      when String then value.to_slice
      when Bytes  then value
      end
    end
  end
end
