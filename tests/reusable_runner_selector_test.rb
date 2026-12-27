require "minitest/autorun"
require "yaml"
require "json"

class ReusableRunnerSelectorTest < Minitest::Test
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
