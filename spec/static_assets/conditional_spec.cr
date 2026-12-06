require "../spec_helper"

describe StaticAssets::Conditional do
  it "matches If-None-Match weakly including wildcard and comma lists" do
    headers = HTTP::Headers{"If-None-Match" => "\"other\", W/\"abc-br\""}
    StaticAssets::Conditional.not_modified?(headers, "\"abc-br\"", nil).should be_true
    StaticAssets::Conditional.not_modified?(headers, "W/\"abc-br\"", nil).should be_true
    StaticAssets::Conditional.not_modified?(headers, "\"abc-gzip\"", nil).should be_false

    StaticAssets::Conditional.not_modified?(HTTP::Headers{"If-None-Match" => "*"}, "\"xyz\"", nil).should be_true
  end

  it "evaluates If-Modified-Since truncated to whole seconds" do
    mtime = Time.utc(2026, 6, 1, 12, 0, 0, nanosecond: 500_000_000)
    same_sec = HTTP::Headers{"If-Modified-Since" => HTTP.format_time(mtime)}
    earlier = HTTP::Headers{"If-Modified-Since" => HTTP.format_time(mtime - 10.seconds)}

    StaticAssets::Conditional.not_modified?(same_sec, nil, mtime).should be_true
    StaticAssets::Conditional.not_modified?(earlier, nil, mtime).should be_false
  end

  it "gives If-None-Match precedence over If-Modified-Since per RFC 9110" do
    mtime = Time.utc(2026, 6, 1, 12, 0, 0)
    headers = HTTP::Headers{
      "If-None-Match"     => "\"stale\"",
      "If-Modified-Since" => HTTP.format_time(mtime + 1.hour),
    }

    StaticAssets::Conditional.not_modified?(headers, "\"fresh\"", mtime).should be_false
  end
end
