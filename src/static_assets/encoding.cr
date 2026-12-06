module StaticAssets
  # Content encoding selected during `Accept-Encoding` negotiation.
  enum Encoding
    Identity
    Gzip
    Brotli

    # Returns the HTTP `Content-Encoding` header value, or `nil` for identity encoding.
    def content_encoding : String?
      case self
      when Brotli   then "br"
      when Gzip     then "gzip"
      when Identity then nil
      end
    end

    # Returns the precompressed sidecar file extension, or `nil` for uncompressed files.
    def file_extension : String?
      case self
      when Brotli   then ".br"
      when Gzip     then ".gz"
      when Identity then nil
      end
    end

    # Returns an ETag suffix so compressed and uncompressed variants never collide under RFC 9110.
    def etag_suffix : String
      case self
      when Brotli then "-br"
      when Gzip   then "-gzip"
      else             ""
      end
    end
  end

  # RFC 9110 `Accept-Encoding` content negotiation over `br`, `gzip`, and `identity`.
  module EncodingNegotiator
    private record QualityValues, br : Float64?, gzip : Float64?, wildcard : Float64?
    private record ParsedCoding, name : String, quality : Float64?

    def self.negotiate(
      accept_encoding : String?,
      available_br : Bool,
      available_gzip : Bool,
    ) : Encoding
      return Encoding::Identity unless available_br || available_gzip
      header = accept_encoding.try(&.strip)
      return Encoding::Identity if header.nil? || header.empty?

      qualities = collect_q_values(header)
      effective_br = available_br ? (qualities.br || qualities.wildcard || 0.0) : 0.0
      effective_gzip = available_gzip ? (qualities.gzip || qualities.wildcard || 0.0) : 0.0

      select_encoding(effective_br, effective_gzip)
    end

    private def self.collect_q_values(header : String) : QualityValues
      br_q : Float64? = nil
      gzip_q : Float64? = nil
      wildcard_q : Float64? = nil

      header.split(',') do |part|
        parsed = parse_coding(part)
        quality = parsed.quality
        next if parsed.name.empty? || quality.nil?

        case parsed.name
        when "br"             then br_q = quality
        when "gzip", "x-gzip" then gzip_q = quality
        when "*"              then wildcard_q = quality
        end
      end

      QualityValues.new(br_q, gzip_q, wildcard_q)
    end

    private def self.select_encoding(br_q : Float64, gzip_q : Float64) : Encoding
      br_ok = br_q > 0.0
      gzip_ok = gzip_q > 0.0

      if br_ok && gzip_ok
        br_q >= gzip_q ? Encoding::Brotli : Encoding::Gzip
      elsif br_ok
        Encoding::Brotli
      elsif gzip_ok
        Encoding::Gzip
      else
        Encoding::Identity
      end
    end

    private def self.parse_coding(part : String) : ParsedCoding
      segments = part.split(';')
      coding = segments[0].strip.downcase
      return ParsedCoding.new("", nil) if coding.empty?

      qvalue = 1.0
      segments.each_with_index do |param, idx|
        next if idx == 0
        stripped = param.strip.downcase
        next unless stripped.starts_with?("q=")

        parsed = stripped[2..].to_f64?
        return ParsedCoding.new(coding, nil) if parsed.nil? || parsed < 0.0 || parsed > 1.0
        qvalue = parsed
      end

      ParsedCoding.new(coding, qvalue)
    end
  end
end
