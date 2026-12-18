# frozen_string_literal: true

require "json"
require "uri"
require_relative "version"

module Distribution
  CONFIG = "Sources/HikersUI/Resources/Publication.json"
  module_function

  def public_host?(host)
    labels = host.to_s.downcase.split(".", -1)
    return false unless labels.size >= 2 && labels.last.match?(/[a-z]/)
    return false if %w[localhost test invalid example local internal].include?(labels.last)
    return false if %w[example.com example.net example.org].include?(labels.last(2).join("."))
    labels.all? { |label| label.match?(/\A[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\z/) }
  end

  def public_page?(value)
    url = URI.parse(value.to_s)
    value.to_s.start_with?("https://") && url.is_a?(URI::HTTPS) && !url.userinfo &&
      (1..65_535).cover?(url.port) && public_host?(url.host)
  rescue URI::InvalidURIError
    false
  end

  def missing(config)
    missing = %w[privacyURL supportURL].reject { |key| public_page?(config[key]) }
    address = config["contactEmail"].to_s
    unless address.match?(URI::MailTo::EMAIL_REGEXP) && public_host?(address.split("@").last)
      missing << "contactEmail"
    end
    missing
  end
end

if $PROGRAM_NAME == __FILE__
  config = JSON.parse(File.read(Distribution::CONFIG))
  missing = Distribution.missing(config)
  abort "配布前に公開用の設定を確認してください。未設定または無効な項目は #{missing.join('、')} です。" unless missing.empty?
  %w[ja en ko zh-Hant].each do |language|
    support = File.read("docs/publication/support.#{language}.md")
    abort "サポート原稿の連絡先を確認してください (#{language})。" unless support.include?(config.fetch("contactEmail")) && !support.include?("{{contactEmail}}")
    abort "プライバシーポリシーを確認してください (#{language})。" unless File.size?("docs/publication/privacy.#{language}.md")
  end
  Version.parse(File.read(Version::FILE))
  puts "公開設定の形式を確認しました。公開ページの内容と連絡先は実際に開いて確認してください。"
end
