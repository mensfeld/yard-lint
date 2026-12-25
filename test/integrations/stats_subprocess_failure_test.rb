# frozen_string_literal: true

require 'json'
require 'open3'

# Proves that documentation coverage is reported as unknown (not 100%) when the
# YARD stats subprocess fails, and that a MinCoverage gate then fails safe
# instead of silently passing.
describe 'Stats subprocess failure' do
  it 'returns nil coverage instead of 100% when the yard subprocess fails' do
    config = test_config { |c| c.min_coverage = 80 }
    fixture = File.expand_path('../fixtures/never_severity.rb', __dir__)
    calculator = Yard::Lint::StatsCalculator.new(config, [fixture])

    # Simulate the yard stats subprocess failing.
    Open3.stubs(:capture3).returns(['', 'boom', stub(exitstatus: 1)])

    assert_nil(calculator.calculate, 'failed subprocess should yield unknown coverage, not 100%')
  end

  it 'fails the build when MinCoverage is required but coverage is unknown' do
    config = test_config { |c| c.min_coverage = 80 }
    result = Yard::Lint::Results::Aggregate.new([], config, ['some_file.rb'])
    result.stubs(:documentation_coverage).returns(nil)

    assert_equal(1, result.exit_code, 'a required-but-unknown coverage must not pass')
  end

  describe 'from the CLI' do
    before do
      @dir = Dir.mktmpdir
      @fake_bin = File.join(@dir, 'fake_bin')
      Dir.mkdir(@fake_bin)
      # Validators run in process; only the stats query shells out (`xargs yard`).
      # Fake xargs, not yard: bundler/setup puts the bundle's bin dir, which holds
      # the real yard, in front of PATH in the child process
      fake_xargs = File.join(@fake_bin, 'xargs')
      File.write(fake_xargs, "#!/bin/sh\ntouch \"$0.called\"\nexit 1\n")
      File.chmod(0o755, fake_xargs)
      File.write(File.join(@dir, 'foo.rb'), <<~RUBY)
        # frozen_string_literal: true

        # Documented class
        class Foo
          # Documented method
          # @return [Integer] one
          def bar
            1
          end
        end
      RUBY
    end

    after do
      FileUtils.rm_rf(@dir)
    end

    def run_yard_lint(*args)
      bin_path = File.expand_path('../../bin/yard-lint', __dir__)
      env = { 'PATH' => "#{@fake_bin}#{File::PATH_SEPARATOR}#{ENV.fetch('PATH')}" }
      stdout, stderr, status = Open3.capture3(env, bin_path, *args, chdir: @dir)
      { stdout: stdout, stderr: stderr, exit_code: status.exitstatus }
    end

    it 'fails the MinCoverage gate in text format when there are no offenses' do
      result = run_yard_lint('--min-coverage', '50', 'foo.rb')

      assert_equal(1, result[:exit_code])
      assert_empty(result[:stdout])
      assert_equal(
        "Error: Documentation coverage could not be calculated, minimum is 50.0%\n",
        result[:stderr]
      )
    end

    it 'reports the failed MinCoverage gate in text format when the offenses do not fail the run' do
      File.write(File.join(@dir, '.yard-lint.yml'), "AllValidators:\n  FailOnSeverity: error\n")
      File.write(File.join(@dir, 'baz.rb'), <<~RUBY)
        # frozen_string_literal: true

        # Documented class
        class Baz
          # Documented method
          def qux(value)
            value
          end
        end
      RUBY

      result = run_yard_lint('--min-coverage', '50', 'baz.rb')

      assert_equal(1, result[:exit_code])
      assert_includes(result[:stdout], 'Found 1 offense(s)')
      refute_includes(result[:stdout], 'Error:')
      assert_includes(result[:stderr], 'Error: Documentation coverage could not be calculated, minimum is 50.0%')
    end

    it 'reports the failed MinCoverage gate in quickfix format' do
      result = run_yard_lint('--format', 'quickfix', '--min-coverage', '50', 'foo.rb')

      assert_equal(1, result[:exit_code])
      assert_includes(result[:stderr], 'Error: Documentation coverage could not be calculated, minimum is 50.0%')
    end

    %w[json sarif].each do |format|
      it "reports the failed MinCoverage gate on stderr in #{format} format and keeps stdout valid JSON" do
        result = run_yard_lint('--format', format, '--min-coverage', '50', 'foo.rb')

        assert_equal(1, result[:exit_code])
        assert_equal(
          "Error: Documentation coverage could not be calculated, minimum is 50.0%\n",
          result[:stderr]
        )
        JSON.parse(result[:stdout])
      end

      it "does not run the stats subprocess in #{format} format without MinCoverage" do
        result = run_yard_lint('--format', format, 'foo.rb')

        assert_equal(0, result[:exit_code])
        refute_path_exists(File.join(@fake_bin, 'xargs.called'))
      end
    end
  end
end
