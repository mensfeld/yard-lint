# frozen_string_literal: true

require 'json'
require 'open3'

# Proves that the text format prints the MinCoverage error on stderr and keeps
# stdout clean, whether or not the run has offenses, prints `No offenses
# found` only when the run passes, and that the --stats / --quiet total equals
# the sum of its severity breakdown (`Severity: never` offenses are excluded
# from both).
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
    stdout, stderr, status = Open3.capture3(bin_path, *args, chdir: @dir)
    { stdout: stdout, stderr: stderr, exit_code: status.exitstatus }
  end

  def write_never_config
    File.write(File.join(@dir, '.yard-lint.yml'), <<~YAML)
      AllValidators:
        FailOnSeverity: error
      Documentation/UndocumentedObjects:
        Severity: never
    YAML
  end

  it 'prints the below-minimum error on stderr after the offense list' do
    result = run_yard_lint('--min-coverage', '90', 'baz.rb')

    assert_equal(1, result[:exit_code])
    assert_includes(result[:stdout], 'Found 2 offense(s)')
    refute_includes(result[:stdout], 'Error:')
    assert_equal("Error: Documentation coverage 66.67% is below minimum 90.0%\n", result[:stderr])
  end

  it 'prints the below-minimum error on stderr with --stats' do
    result = run_yard_lint('--stats', '--min-coverage', '90', 'baz.rb')

    assert_equal(1, result[:exit_code])
    assert_includes(result[:stdout], 'Found 2 offense(s)')
    refute_includes(result[:stdout], 'Error:')
    assert_equal("Error: Documentation coverage 66.67% is below minimum 90.0%\n", result[:stderr])
  end

  it 'prints the below-minimum error on stderr with --quiet' do
    result = run_yard_lint('--quiet', '--min-coverage', '90', 'baz.rb')

    assert_equal(1, result[:exit_code])
    assert_includes(result[:stdout], '2 offense(s) detected')
    refute_includes(result[:stdout], 'Error:')
    assert_equal("Error: Documentation coverage 66.67% is below minimum 90.0%\n", result[:stderr])
  end

  it 'prints the below-minimum error on stderr when there are no offenses' do
    result = run_yard_lint('--only', 'Tags/Order', '--min-coverage', '90', 'baz.rb')

    assert_equal(1, result[:exit_code])
    refute_includes(result[:stdout], 'No offenses found')
    assert_empty(result[:stdout])
    assert_equal("Error: Documentation coverage 66.67% is below minimum 90.0%\n", result[:stderr])
  end

  it 'prints the below-minimum error on stderr from MinCoverage in the config' do
    File.write(
      File.join(@dir, '.yard-lint.yml'),
      "AllValidators:\n  FailOnSeverity: error\n  MinCoverage: 90\n"
    )

    result = run_yard_lint('--only', 'Tags/Order', 'baz.rb')

    assert_equal(1, result[:exit_code])
    refute_includes(result[:stdout], 'No offenses found')
    assert_empty(result[:stdout])
    assert_equal("Error: Documentation coverage 66.67% is below minimum 90%\n", result[:stderr])
  end

  it 'prints No offenses found when coverage meets the minimum' do
    result = run_yard_lint('--only', 'Tags/Order', '--min-coverage', '60', 'baz.rb')

    assert_equal(0, result[:exit_code])
    assert_equal("No offenses found\n", result[:stdout])
    assert_empty(result[:stderr])
  end

  it 'prints nothing with --quiet when clean and passing' do
    result = run_yard_lint('--quiet', '--only', 'Tags/Order', '--min-coverage', '60', 'baz.rb')

    assert_equal(0, result[:exit_code])
    refute_includes(result[:stdout], 'No offenses found')
    assert_empty(result[:stderr])
  end

  it 'exits 0 without the error when coverage meets the minimum' do
    result = run_yard_lint('--min-coverage', '60', 'baz.rb')

    assert_equal(0, result[:exit_code])
    refute_includes(result[:stdout], 'Error:')
    assert_empty(result[:stderr])
  end

  it 'counts only the breakdown severities in the --stats total' do
    write_never_config

    result = run_yard_lint('--stats', 'baz.rb')

    assert_equal(0, result[:exit_code])
    assert_includes(
      result[:stdout],
      "1 offense(s) detected\n  Errors:      0\n  Warnings:    1\n  Conventions: 0\n"
    )
  end

  it 'counts only the breakdown severities in the --quiet total' do
    write_never_config

    result = run_yard_lint('--quiet', 'baz.rb')

    assert_equal(0, result[:exit_code])
    assert_includes(
      result[:stdout],
      "1 offense(s) detected\n  Errors:      0\n  Warnings:    1\n  Conventions: 0\n"
    )
  end

  it 'counts error, warning and convention offenses in the --stats total' do
    File.write(File.join(@dir, '.yard-lint.yml'), <<~YAML)
      AllValidators:
        FailOnSeverity: error
      Documentation/UndocumentedObjects:
        Severity: error
      Documentation/MissingReturn:
        Enabled: true
        Severity: never
    YAML
    File.write(File.join(@dir, 'mix.rb'), <<~RUBY)
      # frozen_string_literal: true

      # Documented class
      class Mix
        # Documented method
        def bare_arg(value)
          value
        end

        def undocumented; end

        # Does work.
        # @return [Integer] the sum
        # @param value [Integer] the input
        def misordered(value)
          value + 1
        end
      end
    RUBY

    result = run_yard_lint('--stats', 'mix.rb')

    assert_equal(1, result[:exit_code])
    assert_includes(
      result[:stdout],
      "3 offense(s) detected\n  Errors:      1\n  Warnings:    1\n  Conventions: 1\n"
    )
  end

  it 'reports a zero total when every offense has never severity' do
    File.write(File.join(@dir, '.yard-lint.yml'), <<~YAML)
      AllValidators:
        FailOnSeverity: error
      Documentation/UndocumentedObjects:
        Severity: never
      Documentation/UndocumentedMethodArguments:
        Severity: never
    YAML

    result = run_yard_lint('--stats', 'baz.rb')

    assert_equal(0, result[:exit_code])
    assert_includes(result[:stdout], '0 offense(s) detected')
  end

  it 'keeps never offenses in the json offense_count' do
    write_never_config

    result = run_yard_lint('-f', 'json', 'baz.rb')

    assert_equal(0, result[:exit_code])
    assert_equal(2, JSON.parse(result[:stdout])['offense_count'])
  end
end
