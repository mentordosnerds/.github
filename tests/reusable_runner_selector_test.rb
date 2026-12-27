require "minitest/autorun"
require "yaml"
require "json"
require "open3"

class ReusableRunnerSelectorTest < Minitest::Test
  def test_pages_uses_npm_without_a_separate_npx_binary
    path = File.expand_path("../.github/workflows/cloudflare-pages-cleanup.yml", __dir__)
    script = YAML.load_file(path).fetch("jobs").fetch("cleanup").fetch("steps").last.fetch("run")
    wrapper = script[/^wrangler\(\) \{\n.*?^\}/m]
    refute_nil wrapper

    # Only the wrapper runs. An empty tool path keeps this test offline.
    probe = <<~BASH
      npm() { printf '%s\\0' "$@"; }
      #{wrapper}
      wrangler "$@"
    BASH
    args = ["pages", "deployment", "list", "--project-name", "fixture project", "--json"]
    out, err, status = Open3.capture3({"PATH" => "/nonexistent"}, "/bin/bash", "-ec", probe, "probe", *args)
    assert status.success?, err
    assert_equal ["exec", "--yes", "--package=wrangler@4.127.1", "--", "wrangler", *args], out.split("\0")
  end

  {"docker-build-push" => "build", "cloudflare-pages-cleanup" => "cleanup"}.each do |workflow, job|
    define_method("test_#{job}_runner_selector") do
      path = File.expand_path("../.github/workflows/#{workflow}.yml", __dir__)
      config = YAML.load_file(path)
      # Psych may decode the unquoted YAML key "on" as true.
      triggers = config.fetch("on") { config.fetch(true) }
      assert_equal ["workflow_call"], triggers.keys
      selector = triggers.fetch("workflow_call").fetch("inputs").fetch("runs-on")
      assert_equal "string", selector.fetch("type")
      refute selector.fetch("required", false)
      assert_equal ["ubuntu-latest"], JSON.parse(selector.fetch("default"))

      runner = config.fetch("jobs").fetch(job).fetch("runs-on")
      assert_equal '${{ fromJSON(inputs.runs-on) }}', runner
      assert_equal 1, File.read(path).scan(/inputs\.runs-on\b/).length
    end
  end
end
