# frozen_string_literal: true

require 'English'
require 'tmpdir'

# Proves that the CLI reports a clean error (not a raw Ruby backtrace) for an
# unknown command-line flag, for a missing -c config file, for a circular
# inherit_from, for a bad inherit_gem value, for a bad inherit_from value, for
# a config or todo file that is a directory, for an unquoted date or time in a
# config or todo file, and for a null byte in an inherit_gem path, in the
# normal run, --check-todo, --auto-gen-config and --update.
# Previously these escaped as raw backtraces: OptionParser::InvalidOption from
# the unrescued `.parse!`, ConfigFileNotFoundError and CircularDependencyError
# from the config-load rescues, and Errno::EISDIR, TypeError,
# Psych::DisallowedClass and ArgumentError from YAML loading and path building.
describe 'CLI error handling' do
  attr_reader :bin_path

  before do
    @bin_path = File.expand_path('../../bin/yard-lint', __dir__)
  end

  def backtrace?(output)
    output.match?(/yard-lint:\d+:in /) || output.include?("\tfrom ")
  end

  it 'reports an unknown flag without a backtrace' do
    output = `#{bin_path} --definitely-not-a-flag 2>&1`

    assert_equal(1, $CHILD_STATUS.exitstatus)
    refute(backtrace?(output), "unknown flag dumped a backtrace:\n#{output}")
    assert_match(/invalid option|unknown|--definitely-not-a-flag/i, output)
  end

  [[], %w[--check-todo], %w[--auto-gen-config]].each do |flags|
    it "reports a missing -c config file without a backtrace (#{flags.first || 'normal run'})" do
      Dir.mktmpdir do |dir|
        output = `#{bin_path} #{flags.join(' ')} -c #{dir}/missing.yml #{dir} 2>&1`

        assert_equal(1, $CHILD_STATUS.exitstatus)
        refute(backtrace?(output), "missing config dumped a backtrace:\n#{output}")
        assert_match(%r{\AConfiguration Error: Config file not found: #{Regexp.escape(dir)}/missing\.yml\Z}, output)
        refute_path_exists(File.join(dir, '.yard-lint-todo.yml'))
      end
    end

    it "reports a circular inherit_from without a backtrace (#{flags.first || 'normal run'})" do
      Dir.mktmpdir do |dir|
        File.write(File.join(dir, 'a.yml'), "inherit_from: b.yml\n")
        File.write(File.join(dir, 'b.yml'), "inherit_from: a.yml\n")

        output = `#{bin_path} #{flags.join(' ')} -c #{dir}/a.yml #{dir} 2>&1`

        assert_equal(1, $CHILD_STATUS.exitstatus)
        refute(backtrace?(output), "circular inherit_from dumped a backtrace:\n#{output}")
        assert_match(%r{\AConfiguration Error: Circular dependency detected: #{Regexp.escape(dir)}/[ab]\.yml\Z}, output)
      end
    end
  end

  [['normal run', []], ['--check-todo', %w[--check-todo]], ['--auto-gen-config', %w[--auto-gen-config]]].each do |label, flags|
    it "reports an inherit_gem file that is a directory without a backtrace (#{label})" do
      Dir.mktmpdir do |dir|
        File.write(File.join(dir, 'c.yml'), "inherit_gem:\n  yard: lib\n")

        output = `#{bin_path} #{flags.join(' ')} -c #{dir}/c.yml #{dir} 2>&1`

        assert_equal(1, $CHILD_STATUS.exitstatus)
        refute(backtrace?(output), "directory inherit_gem dumped a backtrace:\n#{output}")
        assert_equal(
          "Configuration Error:\nInvalid inherit_gem file 'lib' in gem 'yard': expected a file, found a directory",
          output.strip
        )
      end
    end
  end

  [
    ['an empty value', "inherit_gem:\n  yard:\n", "Invalid inherit_gem value for 'yard': must not be empty"],
    ['a value that is not a Hash', "inherit_gem: shared.yml\n", 'Invalid inherit_gem: must be a Hash, got String']
  ].each do |label, yaml, message|
    it "reports an inherit_gem with #{label} without a backtrace" do
      Dir.mktmpdir do |dir|
        File.write(File.join(dir, 'c.yml'), yaml)

        output = `#{bin_path} -c #{dir}/c.yml #{dir} 2>&1`

        assert_equal(1, $CHILD_STATUS.exitstatus)
        refute(backtrace?(output), "bad inherit_gem dumped a backtrace:\n#{output}")
        assert_equal("Configuration Error:\n#{message}", output.strip)
      end
    end
  end

  it 'reports a config file whose YAML is not a Hash without a backtrace' do
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, 'c.yml'), "- a\n")

      output = `#{bin_path} -c #{dir}/c.yml #{dir} 2>&1`

      assert_equal(1, $CHILD_STATUS.exitstatus)
      refute(backtrace?(output), "non-Hash config dumped a backtrace:\n#{output}")
      assert_equal("Configuration Error:\nInvalid config in #{dir}/c.yml: expected a Hash, got Array", output.strip)
    end
  end

  [[], %w[--check-todo], %w[--auto-gen-config]].each do |flags|
    it "reports an inherit_from that names a directory without a backtrace (#{flags.first || 'normal run'})" do
      Dir.mktmpdir do |dir|
        FileUtils.mkdir_p(File.join(dir, 'sub'))
        File.write(File.join(dir, 'c.yml'), "inherit_from: sub\n")

        output = `#{bin_path} #{flags.join(' ')} -c #{dir}/c.yml #{dir} 2>&1`

        assert_equal(1, $CHILD_STATUS.exitstatus)
        refute(backtrace?(output), "directory inherit_from dumped a backtrace:\n#{output}")
        assert_equal(
          "Configuration Error:\nInvalid config in #{dir}/sub: expected a file, found a directory",
          output.strip
        )
      end
    end
  end

  it 'reports a -c config path that is a directory without a backtrace' do
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, 'cfg'))

      output = `#{bin_path} -c #{dir}/cfg #{dir} 2>&1`

      assert_equal(1, $CHILD_STATUS.exitstatus)
      refute(backtrace?(output), "directory config path dumped a backtrace:\n#{output}")
      assert_equal(
        "Configuration Error:\nInvalid config in #{dir}/cfg: expected a file, found a directory",
        output.strip
      )
    end
  end

  it 'reports a discovered .yard-lint.yml that is a directory without a backtrace' do
    Dir.mktmpdir do |tmp|
      dir = File.realpath(tmp)
      FileUtils.mkdir_p(File.join(dir, '.yard-lint.yml'))

      output = Dir.chdir(dir) { `#{bin_path} . 2>&1` }

      assert_equal(1, $CHILD_STATUS.exitstatus)
      refute(backtrace?(output), "directory .yard-lint.yml dumped a backtrace:\n#{output}")
      assert_equal(
        "Configuration Error:\nInvalid config in #{dir}/.yard-lint.yml: expected a file, found a directory",
        output.strip
      )
    end
  end

  it 'reports a .yard-lint-todo.yml that is a directory with --check-todo without a backtrace' do
    Dir.mktmpdir do |tmp|
      dir = File.realpath(tmp)
      FileUtils.mkdir_p(File.join(dir, '.yard-lint-todo.yml'))

      output = Dir.chdir(dir) { `#{bin_path} --check-todo . 2>&1` }

      assert_equal(1, $CHILD_STATUS.exitstatus)
      refute(backtrace?(output), "directory todo file dumped a backtrace:\n#{output}")
      assert_equal(
        "Configuration Error:\nInvalid config in #{dir}/.yard-lint-todo.yml: expected a file, found a directory",
        output.strip
      )
    end
  end

  it 'reports an unquoted date in the todo file with --check-todo without a backtrace' do
    Dir.mktmpdir do |tmp|
      dir = File.realpath(tmp)
      File.write(File.join(dir, '.yard-lint-todo.yml'), "Tags/Order:\n  Exclude:\n    - 2024-01-01\n")

      output = Dir.chdir(dir) { `#{bin_path} --check-todo . 2>&1` }

      assert_equal(1, $CHILD_STATUS.exitstatus)
      refute(backtrace?(output), "date in the todo file dumped a backtrace:\n#{output}")
      assert_match(
        %r{Invalid YAML in #{Regexp.escape(dir)}/\.yard-lint-todo\.yml: .*unspecified class: Date},
        output
      )
    end
  end

  [
    ['a Hash', "inherit_from:\n  a: b\n", 'Invalid inherit_from: must be a String or an Array of Strings, got Hash'],
    ['an Integer', "inherit_from: 42\n", 'Invalid inherit_from: must be a String or an Array of Strings, got Integer'],
    ['a path with a null byte', "inherit_from: \"a\\0b\"\n", 'Invalid inherit_from: path contains null byte']
  ].each do |label, yaml, message|
    it "reports an inherit_from that is #{label} without a backtrace" do
      Dir.mktmpdir do |dir|
        File.write(File.join(dir, 'c.yml'), yaml)

        output = `#{bin_path} -c #{dir}/c.yml #{dir} 2>&1`

        assert_equal(1, $CHILD_STATUS.exitstatus)
        refute(backtrace?(output), "bad inherit_from dumped a backtrace:\n#{output}")
        assert_equal("Configuration Error:\n#{message}", output.strip)
      end
    end
  end

  [
    ['Date', '2024-01-01'],
    ['Time', '2024-01-01 10:00:00']
  ].each do |klass, value|
    it "reports an unquoted #{klass} in the config without a backtrace" do
      Dir.mktmpdir do |dir|
        File.write(File.join(dir, 'c.yml'), "AllValidators:\n  MinCoverage: #{value}\n")

        output = `#{bin_path} -c #{dir}/c.yml #{dir} 2>&1`

        assert_equal(1, $CHILD_STATUS.exitstatus)
        refute(backtrace?(output), "unquoted #{klass} dumped a backtrace:\n#{output}")
        assert_match(
          %r{Configuration Error:\nInvalid YAML in #{Regexp.escape(dir)}/c\.yml: .*unspecified class: #{klass}},
          output
        )
      end
    end
  end

  it 'reports an unquoted date in an inherited file without a backtrace' do
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, 'c.yml'), "inherit_from: base.yml\n")
      File.write(File.join(dir, 'base.yml'), "AllValidators:\n  MinCoverage: 2024-01-01\n")

      output = `#{bin_path} -c #{dir}/c.yml #{dir} 2>&1`

      assert_equal(1, $CHILD_STATUS.exitstatus)
      refute(backtrace?(output), "date in an inherited file dumped a backtrace:\n#{output}")
      assert_match(
        %r{Invalid YAML in #{Regexp.escape(dir)}/base\.yml: .*unspecified class: Date},
        output
      )
    end
  end

  it 'reports an unquoted date with --update without a backtrace' do
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, 'c.yml'), "AllValidators:\n  MinCoverage: 2024-01-01\n")

      output = `#{bin_path} --update -c #{dir}/c.yml 2>&1`

      assert_equal(1, $CHILD_STATUS.exitstatus)
      refute(backtrace?(output), "--update with a date dumped a backtrace:\n#{output}")
      assert_match(%r{Error: Invalid YAML in #{Regexp.escape(dir)}/c\.yml: .*unspecified class: Date}, output)
    end
  end

  it 'reports a -c config path that is a directory with --update without a backtrace' do
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, 'cfg'))

      output = `#{bin_path} --update -c #{dir}/cfg 2>&1`

      assert_equal(1, $CHILD_STATUS.exitstatus)
      refute(backtrace?(output), "--update with a directory config dumped a backtrace:\n#{output}")
      assert_equal(
        "Error: Invalid config in #{dir}/cfg: expected a file, found a directory",
        output.strip
      )
    end
  end

  it 'reports an inherit_gem path with a null byte without a backtrace' do
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, 'c.yml'), "inherit_gem:\n  yard: \"a\\0b\"\n")

      output = `#{bin_path} -c #{dir}/c.yml #{dir} 2>&1`

      assert_equal(1, $CHILD_STATUS.exitstatus)
      refute(backtrace?(output), "null byte inherit_gem path dumped a backtrace:\n#{output}")
      assert_equal(
        "Configuration Error:\nInvalid inherit_gem value for 'yard': path contains null byte",
        output.strip
      )
    end
  end
end
