require "mime"

module StaticAssets
  # MIME type resolver with deterministic modern web defaults (`.mjs`, `.woff2`, `.avif`, `.webp`, `.wasm`, `.svg`, `.map`).
  module MimeTypes
    MODERN_TYPES = {
      ".mjs"         => "text/javascript; charset=utf-8",
      ".js"          => "text/javascript; charset=utf-8",
      ".css"         => "text/css; charset=utf-8",
      ".html"        => "text/html; charset=utf-8",
      ".htm"         => "text/html; charset=utf-8",
      ".json"        => "application/json",
      ".map"         => "application/json",
      ".webmanifest" => "application/manifest+json",
      ".svg"         => "image/svg+xml",
      ".woff2"       => "font/woff2",
      ".woff"        => "font/woff",
      ".avif"        => "image/avif",
      ".webp"        => "image/webp",
      ".png"         => "image/png",
      ".jpg"         => "image/jpeg",
      ".jpeg"        => "image/jpeg",
      ".gif"         => "image/gif",
      ".ico"         => "image/x-icon",
      ".wasm"        => "application/wasm",
      ".txt"         => "text/plain; charset=utf-8",
      ".xml"         => "application/xml",
    }

    def self.for_path(path : String) : String
      ext = File.extname(path).downcase
      MODERN_TYPES[ext]? || MIME.from_filename?(path) || "application/octet-stream"
    end
  end
end
