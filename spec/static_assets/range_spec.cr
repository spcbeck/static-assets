require "../spec_helper"

describe StaticAssets::RangeParser do
  it "parses closed, open-ended, and suffix byte ranges" do
    closed = StaticAssets::RangeParser.parse("bytes=2-5", 10_i64)
    closed.status.should eq(StaticAssets::RangeStatus::Satisfied)
    closed.range.should eq(StaticAssets::ByteRange.new(2_i64, 5_i64))
    if byte_range = closed.range
      byte_range.length.should eq(4_i64)
      byte_range.content_range(10_i64).should eq("bytes 2-5/10")
    end

    open_end = StaticAssets::RangeParser.parse("bytes=6-", 10_i64)
    open_end.status.should eq(StaticAssets::RangeStatus::Satisfied)
    open_end.range.should eq(StaticAssets::ByteRange.new(6_i64, 9_i64))

    clamped = StaticAssets::RangeParser.parse("bytes=7-999", 10_i64)
    clamped.status.should eq(StaticAssets::RangeStatus::Satisfied)
    clamped.range.should eq(StaticAssets::ByteRange.new(7_i64, 9_i64))

    suffix = StaticAssets::RangeParser.parse("bytes=-4", 10_i64)
    suffix.status.should eq(StaticAssets::RangeStatus::Satisfied)
    suffix.range.should eq(StaticAssets::ByteRange.new(6_i64, 9_i64))

    large_suffix = StaticAssets::RangeParser.parse("bytes=-50", 10_i64)
    large_suffix.status.should eq(StaticAssets::RangeStatus::Satisfied)
    large_suffix.range.should eq(StaticAssets::ByteRange.new(0_i64, 9_i64))
  end

  it "detects unsatisfiable ranges" do
    StaticAssets::RangeParser.parse("bytes=10-", 10_i64).status.should eq(StaticAssets::RangeStatus::Unsatisfiable)
    StaticAssets::RangeParser.parse("bytes=5-2", 10_i64).status.should eq(StaticAssets::RangeStatus::Unsatisfiable)
    StaticAssets::RangeParser.parse("bytes=-0", 10_i64).status.should eq(StaticAssets::RangeStatus::Unsatisfiable)
    StaticAssets::RangeParser.parse("bytes=0-0", 0_i64).status.should eq(StaticAssets::RangeStatus::Unsatisfiable)
  end

  it "ignores non-bytes units and multi-range headers" do
    StaticAssets::RangeParser.parse("items=0-5", 10_i64).status.should eq(StaticAssets::RangeStatus::Ignored)
    StaticAssets::RangeParser.parse("bytes=0-1, 4-5", 10_i64).status.should eq(StaticAssets::RangeStatus::Ignored)
  end

  it "evaluates If-Range strong ETag and HTTP-date validators" do
    now = Time.utc(2026, 6, 1, 12, 0, 0)
    http_date = HTTP.format_time(now)

    StaticAssets::RangeParser.parse("bytes=0-3", 10_i64, etag: "\"abc\"", if_range: "\"abc\"").status.should eq(
      StaticAssets::RangeStatus::Satisfied
    )
    StaticAssets::RangeParser.parse("bytes=0-3", 10_i64, etag: "\"abc\"", if_range: "\"other\"").status.should eq(
      StaticAssets::RangeStatus::Ignored
    )
    # Weak ETags never match If-Range per RFC 9110
    StaticAssets::RangeParser.parse("bytes=0-3", 10_i64, etag: "W/\"abc\"", if_range: "W/\"abc\"").status.should eq(
      StaticAssets::RangeStatus::Ignored
    )
    StaticAssets::RangeParser.parse("bytes=0-3", 10_i64, last_modified: now, if_range: http_date).status.should eq(
      StaticAssets::RangeStatus::Satisfied
    )
  end
end
