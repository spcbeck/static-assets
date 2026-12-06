require "../spec_helper"

private class DownstreamMarker
  include HTTP::Handler

  getter? called : Bool = false
  getter last_path : String? = nil

  def call(context : HTTP::Server::Context) : Nil
    @called = true
    @last_path = context.request.path
    context.response.status = HTTP::Status::OK
    context.response.print("downstream")
  end
end

describe StaticAssets::Handler do
  it "applies immutable caching to Vite /build/assets/* and short revalidation to other paths" do
    with_temp_dir do |dir|
      assets_dir = File.join(dir, "build", "assets")
      Dir.mkdir_p(assets_dir)
      File.write(File.join(assets_dir, "app-abc123.mjs"), "export const ok = true;\n")
      File.write(File.join(dir, "robots.txt"), "User-agent: *\n")

      handler = StaticAssets.handler(dir)

      res_js = dispatch_request(handler, "GET", "/build/assets/app-abc123.mjs")
      res_js.status.should eq(HTTP::Status::OK)
      res_js.headers["Cache-Control"].should eq("public, max-age=31536000, immutable")
      res_js.headers["Content-Type"].should eq("text/javascript; charset=utf-8")
      res_js.headers["Accept-Ranges"].should eq("bytes")
      res_js.headers.has_key?("Vary").should be_false
      res_js.body.should eq("export const ok = true;\n")

      res_robots = dispatch_request(handler, "GET", "/robots.txt")
      res_robots.status.should eq(HTTP::Status::OK)
      res_robots.headers["Cache-Control"].should eq("public, max-age=0, must-revalidate")
      res_robots.body.should eq("User-agent: *\n")
    end
  end

  it "negotiates precompressed .br/.gz, sets Vary: Accept-Encoding, and answers 304 Not Modified" do
    with_temp_dir do |dir|
      assets_dir = File.join(dir, "build", "assets")
      Dir.mkdir_p(assets_dir)
      File.write(File.join(assets_dir, "style.css"), "body{margin:0}\n")
      File.write(File.join(assets_dir, "style.css.br"), "br-payload")
      File.write(File.join(assets_dir, "style.css.gz"), "gz-payload")

      handler = StaticAssets.handler(dir)

      res_br = dispatch_request(handler, "GET", "/build/assets/style.css", HTTP::Headers{"Accept-Encoding" => "gzip, br"})
      res_br.status.should eq(HTTP::Status::OK)
      res_br.headers["Content-Encoding"].should eq("br")
      res_br.headers["Vary"].should eq("Accept-Encoding")
      res_br.body.should eq("br-payload")
      br_etag = res_br.headers["ETag"]

      res_304 = dispatch_request(
        handler,
        "GET",
        "/build/assets/style.css",
        HTTP::Headers{"Accept-Encoding" => "br", "If-None-Match" => br_etag}
      )
      res_304.status.should eq(HTTP::Status::NOT_MODIFIED)
      res_304.body.should eq("")

      # Changing Accept-Encoding to gzip produces a distinct ETag and must NOT match br's ETag
      res_gz = dispatch_request(
        handler,
        "GET",
        "/build/assets/style.css",
        HTTP::Headers{"Accept-Encoding" => "gzip", "If-None-Match" => br_etag}
      )
      res_gz.status.should eq(HTTP::Status::OK)
      res_gz.headers["Content-Encoding"].should eq("gzip")
      res_gz.body.should eq("gz-payload")
    end
  end

  it "handles HEAD, 206 Partial Content, and 416 Range Not Satisfiable" do
    store = StaticAssets::MemoryStore.new
    store.add("data.txt", "0123456789")
    handler = StaticAssets.handler(store: store)

    head = dispatch_request(handler, "HEAD", "/data.txt")
    head.status.should eq(HTTP::Status::OK)
    head.headers["Content-Length"].should eq("10")
    head.body.should eq("")

    partial = dispatch_request(handler, "GET", "/data.txt", HTTP::Headers{"Range" => "bytes=2-5"})
    partial.status.should eq(HTTP::Status::PARTIAL_CONTENT)
    partial.headers["Content-Range"].should eq("bytes 2-5/10")
    partial.headers["Content-Length"].should eq("4")
    partial.body.should eq("2345")

    unsat = dispatch_request(handler, "GET", "/data.txt", HTTP::Headers{"Range" => "bytes=99-"})
    unsat.status.should eq(HTTP::Status::RANGE_NOT_SATISFIABLE)
    unsat.headers["Content-Range"].should eq("bytes */10")
  end

  it "respects url_prefix, index_file, custom headers, method pass-through, and fallthrough" do
    store = StaticAssets::MemoryStore.new
    store.add("assets/index.html", "<h1>Docs</h1>")
    store.add("assets/app.woff2", "font-bytes")

    handler = StaticAssets.handler(url_prefix: "/static", store: store) do |config|
      config.index_file = "index.html"
      config.immutable_pattern = /\.woff2\z/
      config.headers = {"Cross-Origin-Resource-Policy" => "cross-origin"}
    end

    # Matching prefix + custom immutable_pattern + custom headers
    font = dispatch_request(handler, "GET", "/static/assets/app.woff2")
    font.status.should eq(HTTP::Status::OK)
    font.headers["Content-Type"].should eq("font/woff2")
    font.headers["Cache-Control"].should eq("public, max-age=31536000, immutable")
    font.headers["Cross-Origin-Resource-Policy"].should eq("cross-origin")

    # Directory index resolution
    index = dispatch_request(handler, "GET", "/static/assets/")
    index.status.should eq(HTTP::Status::OK)
    index.body.should eq("<h1>Docs</h1>")

    # Non-matching prefix falls through
    downstream = DownstreamMarker.new
    miss_prefix = dispatch_request(handler, "GET", "/api/health", next_handler: downstream)
    miss_prefix.status.should eq(HTTP::Status::OK)
    miss_prefix.body.should eq("downstream")
    downstream.called?.should be_true

    # Non-GET/HEAD falls through
    downstream_post = DownstreamMarker.new
    post_res = dispatch_request(handler, "POST", "/static/assets/app.woff2", next_handler: downstream_post)
    post_res.body.should eq("downstream")
    downstream_post.called?.should be_true

    # fallthrough = false returns 404 directly
    strict_handler = StaticAssets.handler(store: store) do |config|
      config.fallthrough = false
    end
    strict_res = dispatch_request(strict_handler, "GET", "/missing.js")
    strict_res.status.should eq(HTTP::Status::NOT_FOUND)
  end

  it "rejects traversal attempts with 400 Bad Request without calling downstream" do
    with_temp_dir do |dir|
      File.write(File.join(dir, "ok.txt"), "ok")
      handler = StaticAssets.handler(dir)
      downstream = DownstreamMarker.new

      bad = dispatch_request(handler, "GET", "/%2e%2e/etc/passwd", next_handler: downstream)
      bad.status.should eq(HTTP::Status::BAD_REQUEST)
      downstream.called?.should be_false
    end
  end
end
