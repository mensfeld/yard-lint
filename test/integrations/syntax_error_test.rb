# frozen_string_literal: true

require 'tmpdir'
require 'fileutils'
require 'open3'
require 'json'

# BUG-082: a Ruby file YARD cannot parse used to be silently skipped - it
# registered no objects, produced no offense, and the run could exit 0 over code
# that does not even parse. Warnings/SyntaxError surfaces the parser error as an
# offense (severity error by default) so the run exits non-zero.
describe 'Warnings/SyntaxError' do
  attr_reader :test_dir

  before do
    @test_dir = Dir.mktmpdir
  end

  after do
    FileUtils.rm_rf(@test_dir) if @test_dir && File.exist?(@test_dir)
  end

  def write_file(name, content)
    path = File.join(@test_dir, name)
    File.write(path, content)
    path
  rescue Errno::EILSEQ
    # APFS accepts only valid UTF-8 file names, so the macOS CI job cannot
    # create a file whose name holds a raw byte that is not valid UTF-8
    skip "the file system refuses the name #{name.inspect}"
  end

  def syntax_offenses(result)
    result.offenses.select { |o| o[:name].to_s == 'SyntaxError' }
  end

  it 'is enabled by default' do
    file = write_file('broken.rb', "# @param x [Integer] v\ndef foo(x\n  x + 1\nend\n")
    result = Yard::Lint.run(path: file, config: test_config, progress: false)
    refute_empty(syntax_offenses(result), 'a syntax error should be flagged with the default config')
  end

  it 'flags a file with a syntax error and reports its location' do
    file = write_file('broken.rb', "# @param x [Integer] v\ndef foo(x\n  x + 1\nend\n")
    config = test_config { |c| c.set_validator_config('Warnings/SyntaxError', 'Enabled', true) }
    result = Yard::Lint.run(path: file, config: config, progress: false)

    offenses = syntax_offenses(result)
    assert_equal(1, offenses.count)
    assert_equal('error', offenses.first[:severity])
    # Compare basenames: macOS normalizes the tmpdir path case (/T/ -> /t/),
    # so the reported location is not byte-identical to the input path.
    assert_equal('broken.rb', File.basename(offenses.first[:location].to_s))
    assert_includes(offenses.first[:message], 'could not be parsed')
  end

  it 'produces an error-severity offense (non-zero exit under default FailOnSeverity)' do
    file = write_file('broken.rb', "def foo(x\nend\n")
    config = test_config { |c| c.set_validator_config('Warnings/SyntaxError', 'Enabled', true) }
    result = Yard::Lint.run(path: file, config: config, progress: false)

    assert_operator(result.statistics[:error], :>=, 1, 'syntax error should count as an error-severity offense')
    refute_equal(0, result.exit_code, 'run must not exit 0 when a file has a syntax error')
  end

  it 'does not flag a file that parses cleanly' do
    file = write_file('ok.rb', "# A method.\n# @param x [Integer] v\n# @return [Integer] doubled\ndef foo(x)\n  x * 2\nend\n")
    config = test_config { |c| c.set_validator_config('Warnings/SyntaxError', 'Enabled', true) }
    result = Yard::Lint.run(path: file, config: config, progress: false)

    assert_empty(syntax_offenses(result))
  end

  it 'reports exactly one offense per broken file (not the sibling error/stack-trace lines)' do
    file = write_file('broken.rb', "def foo(x\n  x + 1\nend\n")
    config = test_config { |c| c.set_validator_config('Warnings/SyntaxError', 'Enabled', true) }
    result = Yard::Lint.run(path: file, config: config, progress: false)

    assert_equal(1, syntax_offenses(result).count)
  end

  it 'can be disabled' do
    file = write_file('broken.rb', "def foo(x\nend\n")
    config = test_config { |c| c.set_validator_config('Warnings/SyntaxError', 'Enabled', false) }
    result = Yard::Lint.run(path: file, config: config, progress: false)

    assert_empty(syntax_offenses(result))
  end

  it 'flags a file whose bytes are invalid in its encoding' do
    file = write_file('lat.rb', "# Does caf\xE9 things\nclass Lat; end\n")
    result = Yard::Lint.run(path: file, config: test_config, progress: false)

    offenses = syntax_offenses(result)
    assert_equal(1, offenses.count)
    assert_equal('error', offenses.first[:severity])
    assert_equal(1, offenses.first[:location_line])
    # Compare basenames: macOS normalizes the tmpdir path case (/T/ -> /t/),
    # so the reported location is not byte-identical to the input path.
    assert_equal('lat.rb', File.basename(offenses.first[:location].to_s))
    assert_includes(offenses.first[:message], 'invalid byte sequence')
    assert_equal(1, result.exit_code)
  end

  it 'flags a file whose magic comment names an unknown encoding' do
    file = write_file('bogus.rb', "# encoding: bogus\nclass Bogus; end\n")
    result = Yard::Lint.run(path: file, config: test_config, progress: false)

    offenses = syntax_offenses(result)
    assert_equal(1, offenses.count)
    assert_includes(offenses.first[:message], 'unknown encoding name')
  end

  it 'flags a file whose magic comment names an encoding its bytes do not match' do
    file = write_file('utf16.rb', "# encoding: utf-16le\nclass Utf16; end\n")
    result = Yard::Lint.run(path: file, config: test_config, progress: false)

    offenses = syntax_offenses(result)
    assert_equal(1, offenses.count)
    assert_includes(offenses.first[:message], 'invalid source encoding')
  end

  it 'does not flag a file whose magic comment declares the bytes encoding' do
    file = write_file('latin1.rb', "# encoding: ISO-8859-1\n# caf\xE9 comment\nclass Latin1; end\n")
    result = Yard::Lint.run(path: file, config: test_config, progress: false)

    assert_empty(syntax_offenses(result))
  end

  it 'reports the unreadable file and counts only the readable file in coverage' do
    write_file('lat.rb', "# Does caf\xE9 things\nclass Lat; end\n")
    write_file('ok.rb', "# A documented class.\nclass Ok\n  # Returns one.\n  # @return [Integer] one\n  def one\n    1\n  end\nend\n")
    config = test_config { |c| c.min_coverage = 100 }
    result = Yard::Lint.run(path: test_dir, config: config, progress: false)

    assert_equal(1, syntax_offenses(result).count)
    coverage = result.documentation_coverage
    assert_operator(coverage[:total], :>=, 1)
    assert_equal(coverage[:total], coverage[:documented])
    assert_in_delta(100.0, coverage[:coverage])
    assert_equal(1, result.exit_code)
  end

  it 'reports one offense per file when an unreadable file and a broken file are together' do
    write_file('lat.rb', "# Does caf\xE9 things\nclass Lat; end\n")
    write_file('broken.rb', "class Broken\n  def broken_method(x\n    x + 1\n  end\nend\n")
    result = Yard::Lint.run(path: test_dir, config: test_config, progress: false)

    offenses = syntax_offenses(result)
    assert_equal(2, offenses.count)
    lat = offenses.find { |o| File.basename(o[:location].to_s) == 'lat.rb' }
    broken = offenses.find { |o| File.basename(o[:location].to_s) == 'broken.rb' }
    assert_equal(1, lat[:location_line])
    assert_operator(broken[:location_line], :>, 1)
  end

  it 'reports exactly one offense per unreadable file when the second parse pass runs' do
    write_file('lat.rb', "# Does caf\xE9 things\nclass Lat; end\n")
    write_file('macro.rb', "# @!macro my_macro\n#   A macro description.\nclass Macro; end\n")
    result = Yard::Lint.run(path: test_dir, config: test_config, progress: false)

    assert_equal(1, syntax_offenses(result).count)
  end

  it 'reports a file whose name is not valid in the locale encoding when the second parse pass runs' do
    write_file("bad\xE9.rb", "# A doc.\nclass BadName\nend\n")
    write_file('macro.rb', "# @!macro my_macro\n#   A macro description.\nclass Macro; end\n")
    result = Yard::Lint.run(path: test_dir, config: test_config, progress: false)

    offenses = syntax_offenses(result)
    assert_equal(1, offenses.count)
    assert_equal("bad\uFFFD.rb", File.basename(offenses.first[:location].to_s))
    assert_equal(1, offenses.first[:location_line])
  end

  it 'flags in-memory source that YARD cannot read at the virtual path' do
    source = "# Does caf\xE9 things\nclass Lat; end\n"
    virtual = '/some/virtual/lat.rb'
    result = Yard::Lint.run(path: virtual, source: source, config: test_config, progress: false)

    offenses = syntax_offenses(result)
    assert_equal(1, offenses.count)
    assert_equal(virtual, offenses.first[:location])
    assert_equal(1, offenses.first[:location_line])
  end

  it 'reports the full path when the file name contains an apostrophe' do
    file = write_file("it's.rb", "# Does caf\xE9 things\nclass Lat; end\n")
    result = Yard::Lint.run(path: file, config: test_config, progress: false)

    offenses = syntax_offenses(result)
    assert_equal(1, offenses.count)
    assert_equal("it's.rb", File.basename(offenses.first[:location].to_s))
    assert_includes(offenses.first[:message], 'invalid byte sequence')
  end

  it 'reports zero coverage and fails a minimum when the only file cannot be read' do
    write_file('lat.rb', "# Does caf\xE9 things\nclass Lat; end\n")
    config = test_config { |c| c.min_coverage = 100 }
    result = Yard::Lint.run(path: test_dir, config: config, progress: false)

    assert_equal({ total: 0, documented: 0, coverage: 0.0 }, result.documentation_coverage)
    assert_equal(1, result.exit_code)
  end

  it 'reports zero coverage and fails a minimum when the only file has a syntax error' do
    write_file('broken.rb', "class Broken\n  def broken_method(x\n    x + 1\n  end\nend\n")
    config = test_config { |c| c.min_coverage = 100 }
    result = Yard::Lint.run(path: test_dir, config: config, progress: false)

    assert_equal({ total: 0, documented: 0, coverage: 0.0 }, result.documentation_coverage)
    assert_equal(1, result.exit_code)
  end

  it 'does not flag an unreadable file when the validator is disabled' do
    file = write_file('lat.rb', "# Does caf\xE9 things\nclass Lat; end\n")
    config = test_config { |c| c.set_validator_config('Warnings/SyntaxError', 'Enabled', false) }
    result = Yard::Lint.run(path: file, config: config, progress: false)

    assert_empty(syntax_offenses(result))
  end

  it 'reports a file whose name is not valid in the locale encoding' do
    # a raw \xE9 byte is not valid UTF-8 in any locale
    write_file("bad\xE9.rb", "# A doc.\nclass BadName\nend\n")
    result = Yard::Lint.run(path: test_dir, config: test_config, progress: false)

    offenses = syntax_offenses(result)
    assert_equal(1, offenses.count)
    assert_equal("bad\uFFFD.rb", File.basename(offenses.first[:location].to_s))
    assert_equal(1, offenses.first[:location_line])
    assert_equal(1, result.exit_code)
  end

  it 'reports one offense per file whose name is not valid in the locale encoding' do
    write_file("bad\xE9-one.rb", "# A doc.\nclass BadOne\nend\n")
    write_file("bad\xE9-two.rb", "# A doc.\nclass BadTwo\nend\n")
    result = Yard::Lint.run(path: test_dir, config: test_config, progress: false)

    offenses = syntax_offenses(result)
    assert_equal(2, offenses.count)
    assert_equal(
      ["bad\uFFFD-one.rb", "bad\uFFFD-two.rb"],
      offenses.map { |o| File.basename(o[:location].to_s) }.sort
    )
  end

  it 'honours Exclude for a file whose name is not valid in the locale encoding' do
    write_file("bad\xE9.rb", "# A doc.\nclass BadName\nend\n")
    config = test_config { |c| c.set_validator_config('Warnings/SyntaxError', 'Exclude', ['**/bad*']) }
    result = Yard::Lint.run(path: test_dir, config: config, progress: false)

    assert_empty(syntax_offenses(result))
  end

  describe 'CLI output formats' do
    def run_yard_lint(*args, env: {})
      bin_path = File.expand_path('../../bin/yard-lint', __dir__)
      stdout, stderr, status = Open3.capture3(env, bin_path, *args, chdir: @test_dir)
      { stdout: stdout, stderr: stderr, exit_code: status.exitstatus }
    end

    it 'text format prints the offense at line 1' do
      write_file('lat.rb', "# Does caf\xE9 things\nclass Lat; end\n")
      result = run_yard_lint('lat.rb')

      assert_equal(1, result[:exit_code])
      assert_includes(result[:stdout], 'lat.rb:1')
    end

    it 'quickfix format prints the offense at line 1' do
      write_file('lat.rb', "# Does caf\xE9 things\nclass Lat; end\n")
      result = run_yard_lint('--format', 'quickfix', 'lat.rb')

      assert_equal(1, result[:exit_code])
      assert_includes(result[:stdout], 'lat.rb:1: E: Warnings/SyntaxError:')
    end

    it 'json format reports the offense at line 1' do
      write_file('lat.rb', "# Does caf\xE9 things\nclass Lat; end\n")
      result = run_yard_lint('--format', 'json', 'lat.rb')

      assert_equal(1, result[:exit_code])
      offenses = JSON.parse(result[:stdout]).fetch('offenses')
      assert_equal(1, offenses.count)
      assert_equal(1, offenses.first['location_line'])
    end

    it 'sarif format reports the offense at line 1' do
      write_file('lat.rb', "# Does caf\xE9 things\nclass Lat; end\n")
      result = run_yard_lint('--format', 'sarif', 'lat.rb')

      assert_equal(1, result[:exit_code])
      results = JSON.parse(result[:stdout]).fetch('runs').first.fetch('results')
      assert_equal(1, results.count)
      region = results.first.fetch('locations').first.fetch('physicalLocation').fetch('region')
      assert_equal(1, region.fetch('startLine'))
    end

    it 'json format stays valid when a file name is not valid UTF-8' do
      write_file("bad\xE9.rb", "# A doc.\nclass BadName\nend\n")
      result = run_yard_lint('--format', 'json', '.')

      assert_equal(1, result[:exit_code])
      offenses = JSON.parse(result[:stdout]).fetch('offenses')
      assert_equal(1, offenses.count)
      assert_equal('Warnings/SyntaxError', offenses.first['validator'])
    end

    it 'sarif format stays valid when a file name is not valid UTF-8' do
      write_file("bad\xE9.rb", "# A doc.\nclass BadName\nend\n")
      result = run_yard_lint('--format', 'sarif', '.')

      assert_equal(1, result[:exit_code])
      results = JSON.parse(result[:stdout]).fetch('runs').first.fetch('results')
      assert_equal(1, results.count)
    end

    it 'reports a file whose name is not valid in the locale encoding under the C locale' do
      # a UTF-8 file name is not valid in the C locale's US-ASCII encoding
      write_file('żółw.rb', "# A doc.\nclass Zolw\nend\n")
      result = run_yard_lint('.', env: { 'LC_ALL' => 'C' })

      assert_equal(1, result[:exit_code])
      assert_includes(result[:stdout], 'żółw.rb:1')
    end
  end
end
