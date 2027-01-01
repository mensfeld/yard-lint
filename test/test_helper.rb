# frozen_string_literal: true

require 'warning'

$VERBOSE = true

if Warning.respond_to?(:categories)
  (Warning.categories - %i[experimental]).each do |cat|
    Warning[cat] = true
  end
end

Warning.process do |warning|
  next unless warning.include?(Dir.pwd)
  next if warning.include?('_test')
  next if warning.include?('vendor/')
  next if warning.include?('bundle/')
  next if warning.include?('.bundle/')
  next if warning.include?('character class has duplicated range')
  raise "Warning in your code: #{warning}"
end

require 'fileutils'
require 'tempfile'
require 'stringio'

# Coverage runs only on Ruby 4.1. The Gemfile does not install SimpleCov on other versions
if RUBY_ENGINE == 'ruby' && RUBY_VERSION.start_with?('4.1.')
  require 'simplecov'

  SimpleCov.start do
    skip '/test/'
    skip '/vendor/'

    minimum_coverage 95
  end
end

require 'minitest/autorun'
require 'mocha/minitest'

require 'yard-lint'

# Helper method for creating test configs without default exclusions
# This is needed for integration tests that use fixture files in test/fixtures/
# @param block [Proc] optional block for additional configuration
# @return [Yard::Lint::Config] config object with no exclusions
def test_config(&block)
  Yard::Lint::Config.new do |c|
    c.exclude = [] # Clear default exclusions that would filter out test/fixtures
    block&.call(c)
  end
end

# Clear YARD registry to ensure clean start
YARD::Registry.clear
