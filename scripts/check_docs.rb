# frozen_string_literal: true

require "date"
require "open3"
require "pathname"
require "psych"

ROOT = File.expand_path("..", __dir__)
SPECS = "docs/specifications"
REQUIREMENTS = "#{SPECS}/requirements.md"
LOG = "docs/engineering-log"
SPEC_SECTIONS = %w[目的 対象範囲 仕様 検証方法 関連文書].freeze
REQUIRED = {
  "README.md" => %w[開発状況],
  "CHANGELOG.md" => %w[未配布],
  "AGENTS.md" => %w[公開前の確認],
  "SECURITY.md" => %w[報告に含める情報],
  "docs/README.md" => %w[文書の使い分け],
  "#{SPECS}/README.md" => %w[読み方 用語 更新規則],
  "#{LOG}/README.md" => %w[記録一覧 記録の追加方法],
  "docs/guides/README.md" => %w[ガイドの対象],
  "docs/guides/release.md" => %w[候補を作る 実機で確認する 安定版に取り込む],
  "docs/guides/development.md" => %w[前提条件 操作手順 期待結果 問題発生時の対応]
}.merge(%w[requirements experience architecture verification lifecycle].to_h do |name|
  ["#{SPECS}/#{name}.md", SPEC_SECTIONS]
end).freeze
CONFIG = %w[LICENSE .github/workflows/checks.yml .github/workflows/device-verification.yml .github/dependabot.yml
            .github/pull_request_template.md .editorconfig .gitattributes .gitignore].freeze
ID = /(?<![A-Za-z0-9_])(?:NFR|FR)-\d{3}(?![A-Za-z0-9_])/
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

def anchor(line)
  title = line[/\A\#{1,6} +(.+)/, 1]
  title.strip.downcase.gsub(/[^\p{L}\p{M}\p{N}_ -]/, "").tr(" ", "-") if title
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

# Match each row to its own sections, even when two requirements share one section.
def requirement_sections(docs)
  sections = {}
  %w[experience architecture verification].each do |name|
    section = nil
    docs.fetch("#{SPECS}/#{name}.md", []).each do |line, number|
      if line.start_with?("#")
        section = nil
        next unless line.start_with?("### ")

        key = "#{name}.md##{anchor(line)}"
        section = sections[key] = { number: number, ids: [], kind: name == "verification" ? "test" : "design" }
      elsif section && line.start_with?("**対象要件**")
        section[:ids].concat(line.scan(ID))
      end
    end
  end
  sections
end

def valid_state?(state, id, docs)
  return true if state == "計画中"

  evidence = state[/\A\[(?:実装済み|検証済み|保留)\]\(([^)]+)\)\z/, 1]
  return false unless evidence

  return true if evidence.match?(%r{\Ahttps://github\.com/satter0827/tiny-hikers/pull/[1-9]\d*(?:#.+)?\z})

  log = evidence[%r{\A\.\./engineering-log/(\d{4}-\d{2}-\d{2}-[^/]+\.md)(?:#.+)?\z}, 1]
  log && docs.fetch("#{LOG}/#{log}", []).any? { |line, _| line.scan(ID).include?(id) }
end

def check_requirements(docs, errors)
  sections = requirement_sections(docs)
  entries = {}
  rows = docs.fetch(REQUIREMENTS, []).drop_while { |line, _| line != "## 仕様" }
  rows.drop(1).each do |line, number|
    break if line.start_with?("## ")
    next unless line.start_with?("|")
    next if line.start_with?("| ID |", "|---")

    cells = line.split("|").drop(1).map(&:strip)
    id, title, state, design, test = cells
    location = "#{REQUIREMENTS}:#{number}"
    unless cells.size == 5 && id.match?(/\A#{ID}\z/) && !title.empty?
      errors << "#{location}: expected ID, requirement, status, design and verification"
      next
    end
    errors << "#{location}: duplicate #{id}" if entries.key?(id)
    errors << "#{location}: invalid status or missing evidence for #{id}" unless valid_state?(state, id, docs)

    entries[id] = ["#{location}  #{id}  #{title}  #{state}"]
    { "design" => design, "test" => test }.each do |kind, link|
      target = link[/\A\[[^\]]+\]\(([^)]+)\)\z/, 1]
      section = sections[target]
      if section && section[:kind] == kind && section[:ids].include?(id)
        file, heading = target.split("#", 2)
        entries[id] << "#{SPECS}/#{file}:#{section[:number]}  #{heading}"
      else
        errors << "#{location}: no #{kind} for #{id} at linked section"
      end
    end
  end
  errors << "#{REQUIREMENTS}: empty requirement table" if entries.empty?
  docs.each do |path, lines|
    lines.each do |line, number|
      line.scan(ID).each do |id|
        errors << "#{path}:#{number}: undefined #{id}" unless entries.key?(id)
      end
    end
  end
  entries
end

return unless $PROGRAM_NAME == __FILE__

abort "Usage: ruby scripts/check_docs.rb [requirement-ID]" if ARGV.size > 1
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

headings = docs.transform_values { |lines| lines.map { |line, _| anchor(line) }.compact }
log_index = docs.fetch("#{LOG}/README.md", []).map(&:first)
docs.each do |path, lines|
  lines.each { |line, number| check_links(path, line, number, files, headings, errors) }
  next unless path.start_with?("#{LOG}/") && path != "#{LOG}/README.md"

  link = "](#{File.basename(path)})"
  errors << "#{path}: missing entry in log index" unless log_index.any? { |row| row.include?(link) }
end
entries = check_requirements(docs, errors)
abort errors.join("\n") unless errors.empty?
if ARGV.first
  entry = entries[ARGV.first]
  abort "Unknown requirement. Choose from #{entries.keys.join(', ')}." unless entry
  puts entry
end
puts "Documentation checks passed."
