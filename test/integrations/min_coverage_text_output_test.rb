# frozen_string_literal: true

require 'open3'

# Proves that the text format prints the MinCoverage error after the offense
# list when the offenses alone would not fail the run.
describe 'Min coverage text output' do
  before do
    @dir = Dir.mktmpdir
    File.write(File.join(@dir, '.yard-lint.yml'), "AllValidators:\n  FailOnSeverity: error\n")
    File.write(File.join(@dir, 'baz.rb'), <<~RUBY)
      # frozen_string_literal: true

      # Documented class
      class Baz
        # Documented method
        def qux(value)
          value
        end

        def bare; end
      end
    RUBY
  end

  after do
    FileUtils.rm_rf(@dir)
  end

  def run_yard_lint(*args)
    bin_path = File.expand_path('../../bin/yard-lint', __dir__)
    stdout, _stderr, status = Open3.capture3(bin_path, *args, chdir: @dir)
    { output: stdout, exit_code: status.exitstatus }
  end

  it 'prints the below-minimum error after the offense list' do
    result = run_yard_lint('--min-coverage', '90', 'baz.rb')

    assert_equal(1, result[:exit_code])
    assert_includes(result[:output], 'Found 2 offense(s)')
    assert(
      result[:output].end_with?("Error: Documentation coverage 66.67% is below minimum 90.0%\n"),
      result[:output]
    )
  end

  it 'exits 0 without the error when coverage meets the minimum' do
    result = run_yard_lint('--min-coverage', '60', 'baz.rb')

    assert_equal(0, result[:exit_code])
    refute_includes(result[:output], 'Error:')
  end
end
