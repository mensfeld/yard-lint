# frozen_string_literal: true

# Proves that .yard-lint.yml files using YAML anchors/aliases (the common
# RuboCop-style config idiom) load instead of crashing with an unrescued
# Psych::AliasesNotEnabled (Psych 4+ rejects aliases by default), and that
# malformed YAML, a value Psych 4+ refuses (an unquoted date or time, a
# !ruby/object tag) and a config path that is a directory raise the gem's
# own InvalidConfigError instead of leaking a raw Psych::SyntaxError,
# Psych::DisallowedClass or Errno::EISDIR backtrace.
describe 'YAML config loading' do
  it 'loads config files that use anchors and aliases' do
    Dir.mktmpdir do |dir|
      config_path = File.join(dir, '.yard-lint.yml')
      File.write(config_path, <<~YAML)
        AllValidators:
          Exclude: &shared_excludes
            - 'spec/**/*'

        Documentation/UndocumentedObjects:
          Exclude: *shared_excludes
      YAML

      config = Yard::Lint::Config.from_file(config_path)

      assert_equal(['spec/**/*'], config.exclude)
      assert_equal(['spec/**/*'], config.validator_exclude('Documentation/UndocumentedObjects'))
    end
  end

  it 'raises InvalidConfigError for malformed YAML instead of a raw Psych error' do
    Dir.mktmpdir do |dir|
      config_path = File.join(dir, '.yard-lint.yml')
      File.write(config_path, "AllValidators:\n  Exclude: [unclosed\n")

      error = assert_raises(Yard::Lint::Errors::InvalidConfigError) do
        Yard::Lint::Config.from_file(config_path)
      end

      assert_includes(error.message, config_path)
    end
  end

  it 'raises InvalidConfigError for an unquoted date instead of a raw Psych error' do
    Dir.mktmpdir do |dir|
      config_path = File.join(dir, '.yard-lint.yml')
      File.write(config_path, "AllValidators:\n  MinCoverage: 2024-01-01\n")

      error = assert_raises(Yard::Lint::Errors::InvalidConfigError) do
        Yard::Lint::Config.from_file(config_path)
      end

      assert_includes(error.message, config_path)
      assert_includes(error.message, 'unspecified class: Date')
    end
  end

  it 'raises InvalidConfigError for an unquoted time instead of a raw Psych error' do
    Dir.mktmpdir do |dir|
      config_path = File.join(dir, '.yard-lint.yml')
      File.write(config_path, "AllValidators:\n  MinCoverage: 2024-01-01 10:00:00\n")

      error = assert_raises(Yard::Lint::Errors::InvalidConfigError) do
        Yard::Lint::Config.from_file(config_path)
      end

      assert_includes(error.message, config_path)
      assert_includes(error.message, 'unspecified class: Time')
    end
  end

  it 'raises InvalidConfigError for a disallowed Ruby object tag instead of a raw Psych error' do
    Dir.mktmpdir do |dir|
      config_path = File.join(dir, '.yard-lint.yml')
      File.write(config_path, "AllValidators: !ruby/object:Object {}\n")

      error = assert_raises(Yard::Lint::Errors::InvalidConfigError) do
        Yard::Lint::Config.from_file(config_path)
      end

      assert_includes(error.message, config_path)
      assert_includes(error.message, 'unspecified class: Object')
    end
  end

  it 'raises InvalidConfigError when the config path is a directory' do
    Dir.mktmpdir do |dir|
      error = assert_raises(Yard::Lint::Errors::InvalidConfigError) do
        Yard::Lint::Config.from_file(dir)
      end

      assert_includes(error.message, dir)
      assert_includes(error.message, 'expected a file, found a directory')
    end
  end
end
