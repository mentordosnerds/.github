require "minitest/autorun"
require "yaml"
require "json"
require "tmpdir"
require "open3"
require "fileutils"

class SyncSourceBranchTest < Minitest::Test
  WORKFLOW = YAML.load_file(File.expand_path("../.github/workflows/sync-upstream.yml", __dir__))

  def matrix(parent_branch)
    Dir.mktmpdir do |dir|
      bin = File.join(dir, "bin")
      FileUtils.mkdir_p(bin)
      File.write(File.join(bin, "curl"), "#!/bin/sh\ncat \"$METADATA\"\n")
      FileUtils.chmod(0755, File.join(bin, "curl"))
      metadata = {"default_branch" => "main"}
      metadata["parent"] = {"clone_url" => "https://example.org/parent.git", "default_branch" => parent_branch} if parent_branch
      File.write(File.join(dir, "metadata.json"), JSON.generate(metadata))
      File.write(File.join(dir, "repos.json"), JSON.generate([{"full_name" => "demo/fork", "clone_url" => "https://example.org/fork.git", "url" => "https://example.org/api/fork"}]))
      env = {"PATH" => "#{bin}:#{ENV.fetch('PATH')}", "METADATA" => File.join(dir, "metadata.json"), "GITHUB_OUTPUT" => File.join(dir, "output")}
      steps = WORKFLOW.fetch("jobs").fetch("set-matrix").fetch("steps")
      commands = steps.select { |step| %w[get-parents set-matrix].include?(step["id"]) }.map { |step| step.fetch("run").gsub(/\$\{\{ secrets.GITHUB_TOKEN \}\}/, "synthetic") }
      _, err, status = Open3.capture3(env, "bash", "-eo", "pipefail", "-c", commands.join("\n"), chdir: dir)
      result = status.success? ? JSON.parse(File.read(File.join(dir, "matrix.json"))) : nil
      [result, status.success?, err]
    end
  end

  def test_different_and_matching_source_branches
    %w[master main].each do |source|
      result, ok, err = matrix(source)
      assert ok, err
      entry = result.fetch("include").fetch(0)
      inputs = WORKFLOW.fetch("jobs").fetch("sync").fetch("steps").fetch(0).fetch("with")
      %w[upstream_branch downstream_branch].zip([source, "main"]).each do |input, expected|
        key = inputs.fetch(input).match(/matrix\.([A-Za-z]+)/)[1]
        assert_equal expected, entry.fetch(key)
      end
    end
  end

  def test_missing_parent_is_rejected
    result, ok, = matrix(nil)
    refute ok
    assert_nil result
  end
end
