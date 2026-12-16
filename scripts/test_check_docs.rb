# frozen_string_literal: true

require_relative "check_docs"

# Small fixtures keep these tests independent of the product copy and its current status.
ROW = "| FR-101 | 道を描く | 計画中 | [設計](experience.md#手描き) | [検証](verification.md#描画) |"
LOG_FILE = "2026-01-02-test.md"

def inspect_table(row)
  docs = {
    REQUIREMENTS => markdown_lines("## 仕様\n#{row}\n## 検証方法\n"),
    "#{SPECS}/experience.md" => markdown_lines("### 手描き\n**対象要件**　FR-101\n### その他\n"),
    "#{SPECS}/verification.md" => markdown_lines("### その他\n### 描画\n**対象要件**　FR-101\n"),
    "#{LOG}/#{LOG_FILE}" => markdown_lines("FR-101 の検証記録\n")
  }
  errors = []
  entries = check_requirements(docs, errors)
  [entries, errors]
end

def expect_error(row, message)
  _, errors = inspect_table(row)
  return if errors.any? { |error| error.include?(message) }

  abort "Expected #{message.inspect} for #{row.inspect}, got #{errors.inspect}"
end

entries, errors = inspect_table(ROW)
abort errors.join("\n") unless errors.empty?
locations = entries.fetch("FR-101").map { |line| line.split.first }
expected = %w[requirements.md:2 experience.md:1 verification.md:2].map { |name| "#{SPECS}/#{name}" }
abort "Incorrect requirement locations" unless locations == expected

# A valid link alone cannot prove that a requirement points to the correct section.
expect_error(ROW.sub("#描画", "#その他"), "no test for FR-101")
expect_error(ROW.sub("#手描き", "#その他"), "no design for FR-101")
expect_error(ROW.sub("FR-101", "FR-10"), "expected ID")
expect_error(ROW.sub("道を描く", ""), "expected ID")
expect_error("#{ROW}\n#{ROW}", "duplicate FR-101")
expect_error(ROW.sub("道を描く", "要件FR-999を満たす"), "undefined FR-999")
expect_error(ROW.sub("計画中", "着手済み"), "invalid status")
expect_error(ROW.sub("計画中", "検証済み"), "missing evidence")
expect_error(ROW.sub("計画中", "[検証済み](../engineering-log/README.md)"), "missing evidence")
expect_error(ROW.sub("計画中", "[検証済み](https://example.com/pull/1)"), "missing evidence")

log = "[検証済み](../engineering-log/#{LOG_FILE})"
pr = "[実装済み](https://github.com/satter0827/tiny-hikers/pull/1)"
[log, pr].each do |state|
  _, errors = inspect_table(ROW.sub("計画中", state))
  abort errors.join("\n") unless errors.empty?
end
abort "Unrelated evidence accepted" if valid_state?(log, "FR-102", { "#{LOG}/#{LOG_FILE}" => [["FR-101", 1]] })
puts "Requirement checks passed."
