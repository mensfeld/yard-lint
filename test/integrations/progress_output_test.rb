# frozen_string_literal: true

require 'json'
require 'open3'
require 'pty'
require 'tmpdir'

# Proves that the json and sarif formats never print the progress indicator on
# stdout - on a terminal or with an explicit --progress - so their stdout stays
# parseable, while text keeps it on a terminal and quickfix keeps it with an
# explicit --progress.
describe 'Progress output' do
  before do
    @dir = Dir.mktmpdir
    @bin_path = File.expand_path('../../bin/yard-lint', __dir__)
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

  def run_yard_lint(*args)
    stdout, stderr, status = Open3.capture3(@bin_path, *args, chdir: @dir)
    { stdout: stdout, stderr: stderr, exit_code: status.exitstatus }
  end

  # PTY.spawn forks, so the child inherits the block's Dir.pwd. On Linux the
  # read end raises Errno::EIO when the child exits; read before waiting so a
  # full pty buffer cannot block.
  def run_on_tty(*args)
    output = +''
    status = nil
    Dir.chdir(@dir) do
      PTY.spawn(@bin_path, *args) do |out, _input, pid|
        begin
          out.each_line { |line| output << line }
        rescue Errno::EIO
          nil
        end
        status = Process.waitpid2(pid).last
      end
    end
    { stdout: output, exit_code: status.exitstatus }
  end

  %w[json sarif].each do |format|
    it "keeps #{format} stdout parseable with an explicit --progress" do
      result = run_yard_lint('--format', format, '--progress', 'baz.rb')

      assert_equal(0, result[:exit_code], result[:stderr])
      JSON.parse(result[:stdout])
    end

    it "keeps #{format} stdout parseable on a terminal" do
      result = run_on_tty('--format', format, 'baz.rb')

      assert_equal(0, result[:exit_code], result[:stdout])
      JSON.parse(result[:stdout])
    end
  end

  it 'prints text progress on a terminal' do
    result = run_on_tty('baz.rb')

    assert_equal(0, result[:exit_code], result[:stdout])
    assert_includes(result[:stdout], 'Inspecting with')
  end

  it 'prints quickfix progress with an explicit --progress' do
    result = run_yard_lint('--format', 'quickfix', '--progress', 'baz.rb')

    assert_equal(0, result[:exit_code], result[:stderr])
    assert_includes(result[:stdout], 'Inspecting with')
  end

  it 'does not print quickfix progress on a terminal without a flag' do
    result = run_on_tty('--format', 'quickfix', 'baz.rb')

    assert_equal(0, result[:exit_code], result[:stdout])
    refute_includes(result[:stdout], 'Inspecting with')
  end
end
