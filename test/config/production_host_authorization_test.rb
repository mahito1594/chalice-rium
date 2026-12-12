require "test_helper"

# Production rejects unknown Host headers, but Fly.io health checks hit /up without
# the public Host. Breaking either setting only shows up after a deploy, so evaluate
# config/environments/production.rb against a recorder instead of the test app.
class ProductionHostAuthorizationTest < ActiveSupport::TestCase
  # Accepts any `config.foo.bar = value` chain and remembers the assigned values.
  class ConfigRecorder
    def initialize
      @values = {}
    end

    def method_missing(name, *args)
      key = name.to_s
      if key.end_with?("=")
        @values[key.delete_suffix("=").to_sym] = args.first
      else
        @values[name] ||= ConfigRecorder.new
      end
    end

    def respond_to_missing?(*) = true
  end

  setup do
    recorder = ConfigRecorder.new
    app = Object.new
    app.define_singleton_method(:config) { recorder }
    app.define_singleton_method(:configure) { |&block| instance_eval(&block) }

    # Evaluate inside an anonymous module whose own `Rails` constant shadows the real one,
    # so `Rails.application.configure` in the file reaches the recorder.
    sandbox = Module.new
    sandbox.const_set(:Rails, Module.new { define_singleton_method(:application) { app } })
    path = Rails.root.join("config/environments/production.rb").to_s
    sandbox.module_eval(File.read(path), path)
    @config = recorder
  end

  def request_for(path)
    ActionDispatch::Request.new(Rack::MockRequest.env_for(path))
  end

  test "allows only the canonical host" do
    assert_equal [ "chalice.byrgenwerth.college" ], @config.hosts
  end

  test "excludes only the health check path from host authorization" do
    exclude = @config.host_authorization.fetch(:exclude)

    assert exclude.call(request_for("/up"))
    assert_not exclude.call(request_for("/"))
    assert_not exclude.call(request_for("/dungeons"))
  end
end
