# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)

# プラグインの文言（config/locales）。日本語と英語で、キーと差し込む値の名前（%{...}）がそろっていること。
# 置き換えの間違いで、日本語の「ほか %{count} 件」が %{number} になり、画面に %{number} がそのまま出たため。
class LocalesTest < ActiveSupport::TestCase
  LOCALES_DIR = File.expand_path('../../config/locales', __dir__)

  def messages(locale)
    YAML.load_file(File.join(LOCALES_DIR, "#{locale}.yml")).fetch(locale)
  end

  def placeholders(text)
    text.to_s.scan(/%\{(\w+)\}/).flatten.sort
  end

  def test_japanese_and_english_have_same_keys
    assert_equal messages('ja').keys.sort, messages('en').keys.sort
  end

  def test_japanese_and_english_have_same_placeholders
    ja = messages('ja')
    en = messages('en')
    differences = ja.keys.reject { |key| placeholders(ja[key]) == placeholders(en[key]) }
                    .map { |key| "#{key}: ja=#{placeholders(ja[key])} en=#{placeholders(en[key])}" }

    assert_empty differences
  end
end
