require "http"

module StaticAssets
  # Evaluates RFC 9110 conditional GET/HEAD headers (`If-None-Match` and `If-Modified-Since`).
  module Conditional
    def self.not_modified?(headers : HTTP::Headers, etag : String?, last_modified : Time?) : Bool
      if if_none_match = headers["If-None-Match"]?
        return false if etag.nil?
        return matches_if_none_match?(if_none_match, etag)
      end

      if if_modified_since = headers["If-Modified-Since"]?
        return false if last_modified.nil?
        if parsed = HTTP.parse_time(if_modified_since.strip)
          return last_modified.to_unix <= parsed.to_unix
        end
      end

      false
    end

    private def self.matches_if_none_match?(header : String, etag : String) : Bool
      stripped = header.strip
      return true if stripped == "*"

      target = strip_weak(etag)
      split_etag_list(stripped).any? do |candidate|
        candidate == "*" || strip_weak(candidate) == target
      end
    end

    private def self.strip_weak(tag : String) : String
      trimmed = tag.strip
      trimmed.starts_with?("W/") ? trimmed[2..] : trimmed
    end

    private def self.split_etag_list(header : String) : Array(String)
      tags = [] of String
      current = IO::Memory.new
      in_quotes = false
      escaped = false

      header.each_char do |char|
        if escaped
          current << char
          escaped = false
        elsif char == '\\' && in_quotes
          current << char
          escaped = true
        elsif char == '"'
          in_quotes = !in_quotes
          current << char
        elsif char == ',' && !in_quotes
          token = current.to_s.strip
          tags << token unless token.empty?
          current.clear
        else
          current << char
        end
      end

      tail = current.to_s.strip
      tags << tail unless tail.empty?
      tags
    end
  end
end
