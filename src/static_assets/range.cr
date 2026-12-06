require "http"

module StaticAssets
  # Resolved inclusive byte interval for HTTP `206 Partial Content` responses.
  struct ByteRange
    getter first : Int64
    getter last : Int64

    def initialize(@first : Int64, @last : Int64)
    end

    # Number of bytes covered by this inclusive range.
    def length : Int64
      @last - @first + 1_i64
    end

    # Formats the `Content-Range` response header value for `total` bytes.
    def content_range(total : Int64) : String
      "bytes #{@first}-#{@last}/#{total}"
    end
  end

  # Outcome of evaluating `Range` and `If-Range` request headers.
  enum RangeStatus
    None
    Satisfied
    Unsatisfiable
    Ignored
  end

  # Result returned by `RangeParser.parse`.
  record RangeResult, status : RangeStatus, range : ByteRange? = nil

  # RFC 9110 single byte-range and `If-Range` parser.
  module RangeParser
    def self.parse(
      header : String?,
      total_size : Int64,
      etag : String? = nil,
      last_modified : Time? = nil,
      if_range : String? = nil,
    ) : RangeResult
      raw = header.try(&.strip)
      return RangeResult.new(RangeStatus::None) if raw.nil? || raw.empty?

      unless if_range_matches?(if_range, etag, last_modified)
        return RangeResult.new(RangeStatus::Ignored)
      end

      return RangeResult.new(RangeStatus::Ignored) unless raw.size > 6 && raw[0, 6].downcase == "bytes="

      spec = raw[6..].strip
      # Multi-range requests are ignored per RFC 9110 and served as full 200 OK.
      return RangeResult.new(RangeStatus::Ignored) if spec.empty? || spec.includes?(',')

      evaluate_spec(spec, total_size)
    end

    private def self.evaluate_spec(spec : String, total_size : Int64) : RangeResult
      dash_idx = spec.index('-')
      return RangeResult.new(RangeStatus::Ignored) unless dash_idx
      return RangeResult.new(RangeStatus::Unsatisfiable) if total_size <= 0

      start_part = spec[0, dash_idx].strip
      end_part = spec[(dash_idx + 1)..].strip

      if start_part.empty?
        parse_suffix_range(end_part, total_size)
      else
        parse_explicit_range(start_part, end_part, total_size)
      end
    end

    private def self.parse_suffix_range(end_part : String, total_size : Int64) : RangeResult
      suffix = end_part.to_i64?
      return RangeResult.new(RangeStatus::Ignored) if suffix.nil?
      return RangeResult.new(RangeStatus::Unsatisfiable) if suffix <= 0

      first = Math.max(0_i64, total_size - suffix)
      RangeResult.new(RangeStatus::Satisfied, ByteRange.new(first, total_size - 1))
    end

    private def self.parse_explicit_range(start_part : String, end_part : String, total_size : Int64) : RangeResult
      first = start_part.to_i64?
      return RangeResult.new(RangeStatus::Ignored) if first.nil? || first < 0

      if end_part.empty?
        return RangeResult.new(RangeStatus::Unsatisfiable) if first >= total_size
        return RangeResult.new(RangeStatus::Satisfied, ByteRange.new(first, total_size - 1))
      end

      last = end_part.to_i64?
      return RangeResult.new(RangeStatus::Ignored) if last.nil? || last < 0
      return RangeResult.new(RangeStatus::Unsatisfiable) if first > last || first >= total_size

      RangeResult.new(RangeStatus::Satisfied, ByteRange.new(first, Math.min(last, total_size - 1)))
    end

    private def self.if_range_matches?(if_range : String?, etag : String?, last_modified : Time?) : Bool
      candidate = if_range.try(&.strip)
      return true if candidate.nil? || candidate.empty?

      if candidate.starts_with?('"') || candidate.starts_with?("W/\"")
        # Weak ETags never satisfy strong If-Range comparison per RFC 9110 §13.1.5.
        return false if candidate.starts_with?("W/") || etag.nil? || etag.starts_with?("W/")
        return candidate == etag
      end

      return false if last_modified.nil?
      parsed_time = HTTP.parse_time(candidate)
      return false if parsed_time.nil?

      last_modified.to_unix == parsed_time.to_unix
    end
  end
end
