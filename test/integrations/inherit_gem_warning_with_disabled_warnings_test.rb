# frozen_string_literal: true

require 'open3'
require 'tmpdir'

# Proves that the inherit_gem inheritance warnings (missing gem, and a file
# missing from an installed gem) reach stderr even when Ruby warnings are
# disabled (RUBYOPT=-W0, so $VERBOSE is nil): Kernel#warn prints nothing in that
# mode, so a skipped inheritance would fail silently.
describe 'inherit_gem warning with disabled warnings' do
  before do
    @dir = Dir.mktmpdir
    File.write(File.join(@dir, 'gem_config.yml'), <<~YAML)
      inherit_gem:
        non_existent_gem: config.yml
    YAML
    File.write(File.join(@dir, 'gem_file_config.yml'), <<~YAML)
      inherit_gem:
        yard: no_such_config.yml
    YAML
    File.write(File.join(@dir, 'baz.rb'), <<~RUBY)
      # frozen_string_literal: true

      # Documented class
      class Baz
        # Documented method
        # @return [Integer] one
        def qux
          1
        end
      end
    RUBY
  end

  after do
    FileUtils.rm_rf(@dir)
  end

  # -W0 goes last so it wins over any -w the parent bundle passes down.
  def run_yard_lint(*args)
    bin_path = File.expand_path('../../bin/yard-lint', __dir__)
    env = { 'RUBYOPT' => [ENV['RUBYOPT'], '-W0'].compact.join(' ') }
    stdout, stderr, status = Open3.capture3(env, bin_path, *args, chdir: @dir)
    { stdout: stdout, stderr: stderr, exit_code: status.exitstatus }
  end

  it 'prints the missing gem warning on stderr' do
    result = run_yard_lint('--config', 'gem_config.yml', 'baz.rb')

    assert_equal(0, result[:exit_code])
    assert_equal(
      "Warning: Gem 'non_existent_gem' not found for configuration inheritance\n",
      result[:stderr]
    )
  end

  it 'prints the missing-file-in-gem warning on stderr' do
    result = run_yard_lint('--config', 'gem_file_config.yml', 'baz.rb')

    assert_equal(0, result[:exit_code])
    assert_equal(
      "Warning: 'no_such_config.yml' not found in gem 'yard' for configuration inheritance\n",
      result[:stderr]
    )
  end
end
