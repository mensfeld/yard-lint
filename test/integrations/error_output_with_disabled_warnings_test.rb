# frozen_string_literal: true

require 'json'
require 'open3'
require 'tmpdir'

# Proves that CLI errors still reach stderr when Ruby warnings are disabled
# (RUBYOPT=-W0, so $VERBOSE is nil). They used Kernel#warn, which prints nothing
# in that mode: a failing run printed no error text at all.
describe 'CLI error output with disabled warnings' do
  before do
    @dir = Dir.mktmpdir
    File.write(File.join(@dir, 'baz.rb'), <<~RUBY)
      # frozen_string_literal: true

      # Documented class
      class Baz
        # Documented method
        # @return [Integer] one
        def qux
          1
        end

        def bare; end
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

  it 'prints the coverage error on stderr' do
    result = run_yard_lint('--format', 'json', '--min-coverage', '90', 'baz.rb')

    assert_equal(1, result[:exit_code])
    assert_equal("Error: Documentation coverage 66.67% is below minimum 90.0%\n", result[:stderr])
    JSON.parse(result[:stdout])
  end

  it 'prints the invalid option error on stderr' do
    result = run_yard_lint('--definitely-not-a-flag')

    assert_equal(1, result[:exit_code])
    assert_match(
      /\AError: invalid option.*--definitely-not-a-flag\nRun `yard-lint --help` for usage\.\n\z/,
      result[:stderr]
    )
  end
end
