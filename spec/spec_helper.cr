require "file_utils"
require "http/client"
require "spec"
require "../src/static_assets"

def with_temp_dir(& : String ->) : Nil
  dir = File.tempname("static-assets-spec")
  Dir.mkdir_p(dir)
  begin
    yield dir
  ensure
    FileUtils.rm_rf(dir)
  end
end

def dispatch_request(
  handler : StaticAssets::Handler,
  method : String,
  path : String,
  headers : HTTP::Headers = HTTP::Headers.new,
  next_handler : HTTP::Handler? = nil,
) : HTTP::Client::Response
  handler.next = next_handler if next_handler
  io = IO::Memory.new
  request = HTTP::Request.new(method, path, headers)
  response = HTTP::Server::Response.new(io)
  context = HTTP::Server::Context.new(request, response)
  handler.call(context)
  response.close
  io.rewind
  HTTP::Client::Response.from_io(io, ignore_body: method == "HEAD", decompress: false)
end
