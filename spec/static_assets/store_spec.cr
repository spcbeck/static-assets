require "../spec_helper"

private def must_resolve(
  store : StaticAssets::Store,
  path : String,
  accept_encoding : String?,
) : StaticAssets::ResolvedAsset
  asset = store.resolve(path, accept_encoding)
  asset.should_not be_nil
  asset || raise("Expected asset for #{path}")
end

describe StaticAssets::DiskStore do
  it "resolves files with precompressed sidecars and distinct ETags" do
    with_temp_dir do |dir|
      assets_dir = File.join(dir, "build", "assets")
      Dir.mkdir_p(assets_dir)
      File.write(File.join(assets_dir, "app.js"), "console.log('raw');\n")
      File.write(File.join(assets_dir, "app.js.br"), "br-bytes")
      File.write(File.join(assets_dir, "app.js.gz"), "gz-bytes")

      store = StaticAssets::DiskStore.new(dir)

      br = must_resolve(store, "build/assets/app.js", "gzip, br")
      br.encoding.should eq(StaticAssets::Encoding::Brotli)
      br.content_type.should eq("text/javascript; charset=utf-8")
      br.size.should eq(8_i64)
      br.etag.should end_with("-br\"")
      br.has_compressed_variants?.should be_true

      gz = must_resolve(store, "build/assets/app.js", "gzip")
      gz.encoding.should eq(StaticAssets::Encoding::Gzip)
      gz.etag.should end_with("-gzip\"")

      raw = must_resolve(store, "build/assets/app.js", nil)
      raw.encoding.should eq(StaticAssets::Encoding::Identity)
      raw.etag.should_not eq(br.etag)
      raw.has_compressed_variants?.should be_true
    end
  end

  it "blocks path traversal and symlink escapes outside root" do
    with_temp_dir do |root|
      with_temp_dir do |outside|
        File.write(File.join(outside, "secret.txt"), "top-secret")
        File.write(File.join(root, "public.txt"), "ok")
        File.symlink(File.join(outside, "secret.txt"), File.join(root, "escape.txt"))
        File.symlink(File.join(outside, "secret.txt"), File.join(root, "public.txt.br"))

        store = StaticAssets::DiskStore.new(root)
        store.resolve("../secret.txt", nil).should be_nil
        store.resolve("escape.txt", nil).should be_nil
        store.resolve("a\\b.txt", nil).should be_nil

        # Symlinked .br sidecar pointing outside root must be rejected, falling back to safe identity file
        safe = must_resolve(store, "public.txt", "br")
        safe.encoding.should eq(StaticAssets::Encoding::Identity)
        safe.has_compressed_variants?.should be_false
      end
    end
  end
end

describe StaticAssets::MemoryStore do
  it "loads a directory tree into memory with paired .br/.gz sidecars and strong SHA-256 ETags" do
    with_temp_dir do |dir|
      sub = File.join(dir, "build", "assets")
      Dir.mkdir_p(sub)
      File.write(File.join(sub, "main.css"), "body { color: #000; }\n")
      File.write(File.join(sub, "main.css.br"), "br-css")
      File.write(File.join(sub, "main.css.gz"), "gz-css")
      File.write(File.join(dir, "logo.svg"), "<svg></svg>")

      store = StaticAssets::MemoryStore.from_dir(dir)
      store.size.should eq(2)
      store.has_key?("build/assets/main.css").should be_true
      store.has_key?("build/assets/main.css.br").should be_false

      br = must_resolve(store, "build/assets/main.css", "br")
      br.encoding.should eq(StaticAssets::Encoding::Brotli)
      br.etag.starts_with?('"').should be_true
      br.etag.should end_with("-br\"")

      io = IO::Memory.new
      br.write_to(io)
      io.to_s.should eq("br-css")
    end
  end

  it "supports compile-time StaticAssets.embed_file bytes" do
    embedded = StaticAssets.embed_file("#{__DIR__}/../../shard.yml")
    store = StaticAssets::MemoryStore.new
    store.add("shard.yml", embedded, content_type: "text/yaml")

    asset = must_resolve(store, "shard.yml", nil)
    asset.content_type.should eq("text/yaml")
    asset.size.should eq(embedded.size.to_i64)
  end
end
