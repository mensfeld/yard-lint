# frozen_string_literal: true

require 'json'
require 'open3'

# Proves that the json and sarif formats print the MinCoverage error on stderr,
# leaving stdout valid JSON.
describe 'Min coverage machine-readable output' do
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

  def run_yard_lint(*args)
    bin_path = File.expand_path('../../bin/yard-lint', __dir__)
    stdout, stderr, status = Open3.capture3(bin_path, *args, chdir: @dir)
    { stdout: stdout, stderr: stderr, exit_code: status.exitstatus }
  end

  %w[json sarif].each do |format|
    describe "#{format} format" do
      it 'prints the below-minimum error on stderr' do
        result = run_yard_lint('--format', format, '--min-coverage', '90', 'baz.rb')

        assert_equal(1, result[:exit_code])
        assert_equal("Error: Documentation coverage 66.67% is below minimum 90.0%\n", result[:stderr])
        JSON.parse(result[:stdout])
      end

      it 'prints nothing on stderr when coverage meets the minimum' do
        result = run_yard_lint('--format', format, '--min-coverage', '60', 'baz.rb')

        assert_equal('', result[:stderr])
        JSON.parse(result[:stdout])
      end
    end
  end
end
