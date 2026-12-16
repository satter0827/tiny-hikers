# frozen_string_literal: true

require "date"
require "open3"
require "pathname"
require "psych"

ROOT = File.expand_path("..", __dir__)
SPECS = "docs/specifications"
REQUIREMENTS = "#{SPECS}/requirements.md"
VERIFICATION = "#{SPECS}/verification.md"
LOG = "docs/engineering-log"
SPEC_SECTIONS = %w[目的 対象範囲 仕様 検証方法 関連文書].freeze
REQUIRED = {
  "README.md" => %w[開発状況],
  "AGENTS.md" => %w[公開前の確認],
  "SECURITY.md" => %w[報告に含める情報],
  "docs/README.md" => %w[文書の使い分け],
  "#{SPECS}/README.md" => %w[読み方 用語 更新規則],
  "#{LOG}/README.md" => %w[記録一覧 記録の追加方法],
  "docs/guides/README.md" => %w[ガイドの対象],
  "docs/guides/development.md" => %w[前提条件 操作手順 期待結果 問題発生時の対応]
}.merge(%w[requirements experience architecture verification lifecycle].to_h do |name|
  ["#{SPECS}/#{name}.md", SPEC_SECTIONS]
end).freeze
CONFIG = %w[LICENSE .github/workflows/checks.yml .github/dependabot.yml
            .github/pull_request_template.md .editorconfig .gitattributes .gitignore].freeze
ID = /\b(?:NFR|FR)-\d{3}\b/
PRIVATE_FILE = %r{
  (?:\A|/)(?:private|local|fixtures-private)/ |
  (?:\A|/)(?:\.env(?!\.example\z)(?:\..*)?|concept\.md|concept-prompt\.txt|
    nekoyama\.png|ios-paid-market-.*\.md)\z |
  \.(?:mobileprovision|provisionprofile|p8|p12|pem|cer|key|keychain(?:-db)?|secrets\.xcconfig)\z
}ix
PRIVATE_TEXT = %r{
  (?:/(?:Users|home)/|[A-Z]:[\\/]Users[\\/])[^/\s\\]+[\\/] |
  -----BEGIN\ (?:[A-Z0-9]+\ )*PRIVATE\ KEY----- |
  \b(?:gh[pousr]_[A-Za-z0-9]{36,}|github_pat_[A-Za-z0-9_]{40,})\b
}ix

# The project uses inline relative links and ATX headings. Skip fenced examples.
def markdown_lines(content)
  fence = nil
  content.lines.each_with_index.map do |line, index|
    marker = line[/\A {0,3}(```+|~~~+)/, 1]
    if marker
      fence = fence ? (marker == fence ? nil : fence) : marker
    elsif !fence
      [line.chomp, index + 1]
    end
  end.compact
end

def anchors(lines)
  lines.map do |line, _|
    title = line[/\A\#{1,6} +(.+)/, 1]
    title.strip.downcase.gsub(/[^\p{L}\p{M}\p{N}_ -]/, "").tr(" ", "-") if title
  end.compact
end

def check_log(path, lines, errors)
  name = File.basename(path)
  date = name[/\A(\d{4}-\d{2}-\d{2})-[a-z0-9]+(?:-[a-z0-9]+)*\.md\z/, 1]
  begin
    Date.iso8601(date.to_s)
  rescue ArgumentError
    errors << "#{path}: invalid log date or filename"
  end
  %w[背景 検討事項 結果 判断 残課題].each do |heading|
    errors << "#{path}: missing section #{heading}" unless lines.any? { |l, _| l == "## #{heading}" }
  end
end

def check_links(path, line, number, files, headings, errors)
  line.scan(/\[[^\]]*\]\(([^)\s]+)\)/).flatten.each do |link|
    next if link.match?(%r{\A(?:https?://|mailto:)}i)

    target, section = link.split("#", 2)
    relative = target.empty? ? path : File.join(File.dirname(path), target)
    dest = Pathname(relative).cleanpath.to_s
    if target.start_with?("/") || !files.key?(dest)
      errors << "#{path}:#{number}: missing file for relative link"
    elsif section && !headings.fetch(dest, []).include?(section)
      errors << "#{path}:#{number}: missing link target ##{section}"
    end
  end
end

def check_requirements(docs, errors)
  rows = docs.fetch(REQUIREMENTS, []).select { |line, _| line.match?(/\A\|\s*#{ID}\s*\|/) }
  ids = rows.map { |line, _| line[ID] }
  errors << "#{REQUIREMENTS}: empty requirement table" if ids.empty?
  tests = docs.fetch(VERIFICATION, []).map(&:first).select { |l| l.start_with?("**対象要件**") }
  covered = tests.join("\n").scan(ID)
  rows.each do |line, number|
    id = line[ID]
    errors << "#{REQUIREMENTS}:#{number}: duplicate #{id}" if ids.count(id) > 1
    errors << "#{VERIFICATION}: no test for #{id}" unless covered.include?(id)
    next if line.match?(/\]\((?:architecture|experience)\.md#/) && line.include?("](verification.md#")

    errors << "#{REQUIREMENTS}:#{number}: missing design or verification link for #{id}"
  end
  docs.each do |path, lines|
    lines.each do |line, number|
      line.scan(ID).each do |id|
        errors << "#{path}:#{number}: undefined #{id}" unless ids.include?(id)
      end
    end
  end
end

Dir.chdir(ROOT)
list, status = Open3.capture2("git", "ls-files", "-z", "--cached", "--others", "--exclude-standard")
abort "Unable to enumerate repository files." unless status.success?
errors = []
files = list.split("\0").uniq.select { |path| File.file?(path) || File.symlink?(path) }.to_h { |path| [path, true] }
docs = {}
(REQUIRED.keys + CONFIG).each do |path|
  errors << "#{path}: missing required file" unless files.key?(path)
end

files.each_key do |path|
  if PRIVATE_FILE.match?(path) || File.symlink?(path)
    errors << "#{path}: private file or symbolic link"
    next
  end

  content = File.binread(path).force_encoding("UTF-8")
  if !content.valid_encoding? || content.include?("\0")
    errors << "#{path}: expected UTF-8 text" if REQUIRED.key?(path) || CONFIG.include?(path) || path.end_with?(".md", ".yml", ".yaml")
    next
  end

  errors << "#{path}: expected one final newline" unless content.end_with?("\n") && !content.end_with?("\n\n")
  content.each_line.with_index(1) do |line, number|
    errors << "#{path}:#{number}: trailing whitespace or CRLF" if line.match?(/[ \t\r]+$/)
    errors << "#{path}:#{number}: possible private content" if PRIVATE_TEXT.match?(line)
  end

  if path.end_with?(".yml", ".yaml")
    begin
      Psych.parse_stream(content)
    rescue Psych::SyntaxError => e
      errors << "#{path}:#{e.line}: invalid YAML"
    end
  end
  next unless path.end_with?(".md")

  lines = docs[path] = markdown_lines(content)
  next unless REQUIRED.key?(path) || path.start_with?("docs/")

  errors << "#{path}: expected one top-level title" unless lines.count { |l, _| l.start_with?("# ") } == 1
  REQUIRED.fetch(path, []).each do |heading|
    errors << "#{path}: missing section #{heading}" unless lines.any? { |l, _| l == "## #{heading}" }
  end
  check_log(path, lines, errors) if path.start_with?("#{LOG}/") && path != "#{LOG}/README.md"
end

headings = docs.transform_values { |lines| anchors(lines) }
docs.each do |path, lines|
  lines.each { |line, number| check_links(path, line, number, files, headings, errors) }
end
check_requirements(docs, errors)
abort errors.join("\n") unless errors.empty?
puts "Documentation checks passed."
