# frozen_string_literal: true

require 'English'
require 'tmpdir'

# Proves that the CLI reports a clean error (not a raw Ruby backtrace) for an
# unknown command-line flag, for a missing -c config file, for a circular
# inherit_from and for a bad inherit_gem value, in the normal run, --check-todo
# and --auto-gen-config.
# Previously OptionParser::InvalidOption escaped the unrescued `.parse!`, and
# ConfigFileNotFoundError and CircularDependencyError escaped the config-load
# rescues - all dumping a backtrace.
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
end
