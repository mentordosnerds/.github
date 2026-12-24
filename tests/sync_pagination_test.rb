require "minitest/autorun"
require "yaml"
require "json"
require "tmpdir"
require "open3"
require "fileutils"

class SyncPaginationTest < Minitest::Test
  WORKFLOW = YAML.load_file(File.expand_path("../.github/workflows/sync-upstream.yml", __dir__))

  def discover(count, fail_later = false)
    Dir.mktmpdir do |dir|
      bin = File.join(dir, "bin")
      FileUtils.mkdir_p(bin)
      File.write(File.join(bin, "gh"), <<~'RUBY')
        #!/usr/bin/env ruby
        require "json"
        abort "later page failed" if ENV["FAIL_LATER"] == "1" && ARGV.include?("--paginate")
        count = Integer(ENV.fetch("COUNT"))
        repos = count.times.map { |i| {full_name: "demo/fork-#{i}", clone_url: "https://example.org/fork-#{i}.git", url: "https://example.org/api/fork-#{i}"} }
        pages = repos.each_slice(30).to_a
        pages = [[]] if pages.empty?
        pages = pages.take(1) unless ARGV.include?("--paginate")
        puts JSON.generate(ARGV.include?("--slurp") ? pages : pages.first)
      RUBY
      File.write(File.join(bin, "curl"), <<~SH)
        #!/bin/sh
        case "$*" in
          *orgs/*) gh api repos ;;
          *) printf '%s\n' '{"default_branch":"main","parent":{"default_branch":"master","clone_url":"https://example.org/parent.git"}}' ;;
        esac
      SH
      FileUtils.chmod(0755, Dir[File.join(bin, "*")])
      env = {"PATH" => "#{bin}:#{ENV.fetch('PATH')}", "GITHUB_REPOSITORY" => "demo/config", "COUNT" => count.to_s, "FAIL_LATER" => fail_later ? "1" : "0", "GITHUB_OUTPUT" => File.join(dir, "output")}
      commands = WORKFLOW.fetch("jobs").fetch("set-matrix").fetch("steps").map { |s| s.fetch("run").gsub(/\$\{\{ secrets.GITHUB_TOKEN \}\}/, "synthetic") }
      _, err, status = Open3.capture3(env, "bash", "-e", "-c", commands.join("\n"), chdir: dir)
      result = status.success? ? JSON.parse(File.read(File.join(dir, "matrix.json"))) : nil
      [result, status.success?, err]
    end
  end

  def test_one_page_two_pages_and_empty
    [1, 30, 31, 0].each do |count|
      result, ok, err = discover(count)
      assert ok, err
      names = result.fetch("include").map { |entry| entry.fetch("name") }
      assert_equal count, names.length
      assert_equal names.uniq, names
    end
    assert_includes WORKFLOW.fetch("jobs").fetch("sync").fetch("if"), "include[0]"
  end

  def test_later_page_failure_stops_discovery
    result, ok, err = discover(31, true)
    refute ok
    assert_nil result
    assert_includes err, "later page failed"
  end
end
