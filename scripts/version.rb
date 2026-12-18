# frozen_string_literal: true

require "open3"
require "tempfile"

# Shared by Xcode, the Mac packager and the PR checks.
class Version
  FILE = "App/Version.xcconfig"
  START = "1.0.0"
  attr_reader :name, :build

  def initialize(name, build)
    raise ArgumentError, "版は 1.0.0 の形式で指定してください。" unless /\A(?:0|[1-9]\d*)(?:\.(?:0|[1-9]\d*)){2}\z/.match?(name)
    raise ArgumentError, "ビルド番号は正の整数で指定してください。" unless /\A[1-9]\d*\z/.match?(build.to_s)
    @name = name
    @build = Integer(build)
  end

  def self.parse(text)
    version = new(text[/^MARKETING_VERSION = (.*)$/, 1], text[/^CURRENT_PROJECT_VERSION = (.*)$/, 1])
    raise ArgumentError, "版とビルド番号の定義を確認してください。" unless version.config == text
    version
  end

  def config
    "MARKETING_VERSION = #{name}\nCURRENT_PROJECT_VERSION = #{build}\n"
  end

  def next_build(requested)
    candidate = Version.new(requested || name, build + 1)
    if (candidate.name.split(".").map(&:to_i) <=> name.split(".").map(&:to_i)).negative?
      raise ArgumentError, "以前の版には戻せません。"
    end
    candidate
  end

  def self.git(*args)
    value, status = Open3.capture2("git", *args)
    abort "Gitの履歴を確認できませんでした。" unless status.success?
    value.chomp
  end

  def self.at(ref)
    return unless git("ls-tree", "--name-only", ref, "--", FILE) == FILE
    parse(git("show", "#{ref}:#{FILE}") + "\n")
  end

  def self.validate_change(base, proposed)
    return if base && base.config == proposed.config
    expected = base ? base.next_build(proposed.name) : new(START, 1)
    raise ArgumentError, "最新の develop から候補を準備し直してください。" unless proposed.config == expected.config
  end

  def self.prepare
    git("fetch", "origin", "develop")
    base = git("rev-parse", "origin/develop")
    previous = at(base)
    local = parse(File.read(FILE)) if File.file?(FILE)
    requested = ENV["VERSION"] || local&.name
    candidate = previous ? previous.next_build(requested) : new(requested || START, 1)
    validate_change(previous, candidate)
    branch = git("branch", "--show-current")
    abort "作業ブランチを選んでください。" if branch.empty? || branch == "main" || branch.start_with?("release/")
    abort "最新の develop を作業の起点にしてください。" unless git("merge-base", "HEAD", base) == base
    if local&.config == candidate.config
      puts "準備済み #{candidate.name} (#{candidate.build})"
      return
    end
    abort "変更のない最新の develop から始めてください。" unless git("rev-parse", "HEAD") == base && git("status", "--porcelain").empty?
    git("switch", "-c", "chore/prepare-#{candidate.name}-#{candidate.build}") if branch == "develop"
    Tempfile.create("version", File.dirname(FILE)) do |file|
      file.write(candidate.config)
      file.close
      File.rename(file.path, FILE)
    end
    puts "配布候補 #{candidate.name} (#{candidate.build}) の変更を develop 宛てのPRに含めてください。"
  end

  def verify(plist)
    { "CFBundleShortVersionString" => name, "CFBundleVersion" => build.to_s }.each do |key, expected|
      value, status = Open3.capture2("plutil", "-extract", key, "raw", "-expect", "string", plist)
      abort "#{key} が配布候補と一致しません。" unless status.success? && value.chomp == expected
    end
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    command = ARGV.fetch(0)
    if command == "prepare"
      Version.prepare
    else
      version = Version.parse(File.read(Version::FILE))
      case command
      when "check"
        Version.validate_change(Version.at(ARGV[1]), version) if ARGV[1]
      when "name" then puts version.name
      when "build" then puts version.build
      when "verify" then version.verify(ARGV.fetch(1))
      else abort "版の操作を確認してください。"
      end
    end
  rescue ArgumentError => e
    abort e.message
  end
end
