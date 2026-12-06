require "../spec_helper"

describe StaticAssets::EncodingNegotiator do
  it "prefers brotli over gzip when both are available and accepted equally" do
    result = StaticAssets::EncodingNegotiator.negotiate("gzip, deflate, br", true, true)
    result.should eq(StaticAssets::Encoding::Brotli)
  end

  it "respects explicit q-values" do
    result = StaticAssets::EncodingNegotiator.negotiate("br;q=0.5, gzip;q=0.9", true, true)
    result.should eq(StaticAssets::Encoding::Gzip)
  end

  it "skips encodings with q=0" do
    StaticAssets::EncodingNegotiator.negotiate("br;q=0, gzip;q=0.8", true, true).should eq(StaticAssets::Encoding::Gzip)
    StaticAssets::EncodingNegotiator.negotiate("br;q=0, gzip;q=0", true, true).should eq(StaticAssets::Encoding::Identity)
  end

  it "handles wildcard and x-gzip aliases" do
    StaticAssets::EncodingNegotiator.negotiate("x-gzip", false, true).should eq(StaticAssets::Encoding::Gzip)
    StaticAssets::EncodingNegotiator.negotiate("*", true, true).should eq(StaticAssets::Encoding::Brotli)
    StaticAssets::EncodingNegotiator.negotiate("*;q=0", true, true).should eq(StaticAssets::Encoding::Identity)
  end

  it "falls back to identity when header is missing or no compressed variants exist" do
    StaticAssets::EncodingNegotiator.negotiate(nil, true, true).should eq(StaticAssets::Encoding::Identity)
    StaticAssets::EncodingNegotiator.negotiate("", true, true).should eq(StaticAssets::Encoding::Identity)
    StaticAssets::EncodingNegotiator.negotiate("br, gzip", false, false).should eq(StaticAssets::Encoding::Identity)
  end
end
