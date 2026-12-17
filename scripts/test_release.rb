# frozen_string_literal: true

require "minitest/autorun"
require_relative "distribution"
require "tmpdir"

class ReleaseTest < Minitest::Test
  def test_initial_version_and_repeated_checks
    initial = Version.new("1.0.0", 1)
    Version.validate_change(nil, initial)
    Version.validate_change(initial, initial)
    assert_raises(ArgumentError) { Version.validate_change(nil, initial.next_build(nil)) }
    assert_equal initial.config, Version.parse(initial.config).config
  end

  def test_increment_and_version_change
    old = Version.new("1.9.0", 4)
    assert_equal "1.9.0", old.next_build(nil).name
    assert_equal 5, old.next_build("1.10.0").build
    Version.validate_change(old, old.next_build(nil))
    ["1.2.0", "1.9", "01.9.1", "1.9.0 beta", "1.9.0\n"].each do |value|
      assert_raises(ArgumentError) { old.next_build(value) }
    end
  end

  def test_stale_or_skipped_build
    old = Version.new("1.0.0", 5)
    [4, 5, 7].each do |n|
      assert_raises(ArgumentError) { Version.validate_change(old, Version.new("1.1.0", n)) }
    end
    assert_raises(ArgumentError) { Version.parse(old.config * 2) }
  end

  def test_prepare_in_a_disposable_repository
    command = File.expand_path("version.rb", __dir__)
    Dir.mktmpdir do |dir|
      Dir.chdir(dir) do
        Version.git("init", "-b", "develop")
        Version.git("config", "user.name", "Release Test")
        Version.git("config", "user.email", "test@example.invalid")
        Version.git("config", "commit.gpgsign", "false")
        Version.git("remote", "add", "origin", ".")
        Version.git("commit", "--allow-empty", "-m", "Initial")
        Dir.mkdir("App")
        2.times do
          result, status = Open3.capture2e({ "VERSION" => "1.0.0" }, RbConfig.ruby, command, "prepare")
          assert status.success?, result
          assert_equal Version.new("1.0.0", 1).config, File.read(Version::FILE)
        end
        Version.git("add", Version::FILE)
        Version.git("commit", "-m", "First")
        Version.git("switch", "develop")
        Version.git("merge", "--ff-only", "chore/prepare-1.0.0-1")
        result, status = Open3.capture2e({ "VERSION" => nil }, RbConfig.ruby, command, "prepare")
        assert status.success?, result
        assert_equal Version.new("1.0.0", 2).config, File.read(Version::FILE)
      end
    end
  end

  def test_publication_settings
    assert_equal 3, Distribution.missing({}).size
    assert_equal 3, Distribution.missing("privacyURL" => "https://example.com/privacy",
                                          "supportURL" => "http://localhost", "contactEmail" => "a@x.test").size
    %w[https://secret@support.apple.com https://127.0.0.1 https://a..b https://localhost.
       https://site.example.com https://help.internal].each do |url|
      refute Distribution.public_page?(url)
    end
    assert_empty Distribution.missing("privacyURL" => "https://apple.com/privacy",
                                      "supportURL" => "https://support.apple.com", "contactEmail" => "help@apple.com")
  end
end
