# frozen_string_literal: true

require 'open3'
require 'tmpdir'

# Proves that every CLI error path prints its message on stderr and nothing on
# stdout, so a `json` or `sarif` run never gets error text mixed into its
# report. They used to print on stdout.
describe 'CLI error streams' do
  before do
    @dir = Dir.mktmpdir
    @bin_path = File.expand_path('../../bin/yard-lint', __dir__)
  end

  after do
    FileUtils.rm_rf(@dir)
  end

  def run_yard_lint(*args)
    stdout, stderr, status = Open3.capture3(@bin_path, *args, chdir: @dir)
    { stdout: stdout, stderr: stderr, exit_code: status.exitstatus }
  end

  def assert_error_on_stderr(result, prefix)
    assert_equal(1, result[:exit_code], "stdout: #{result[:stdout]}\nstderr: #{result[:stderr]}")
    assert_empty(result[:stdout])
    assert(result[:stderr].start_with?(prefix), "stderr did not start with #{prefix.inspect}:\n#{result[:stderr]}")
  end

  [
    ['--format', 'xml'],
    ['--min-coverage', '150'],
    ['--only', 'Nope'],
    ['--explain', 'Nope'],
    ['--staged', '--changed']
  ].each do |args|
    it "prints the option error of `#{args.join(' ')}` on stderr" do
      assert_error_on_stderr(run_yard_lint(*args), 'Error: ')
    end
  end

  it 'prints a missing config error on stderr' do
    assert_error_on_stderr(run_yard_lint('-c', 'missing.yml'), 'Configuration Error: ')
  end

  %w[json sarif].each do |format|
    it "prints a missing config error on stderr with -f #{format}" do
      assert_error_on_stderr(run_yard_lint('-c', 'missing.yml', '-f', format), 'Configuration Error: ')
    end
  end

  it 'prints a circular inherit_from error on stderr' do
    File.write(File.join(@dir, 'a.yml'), "inherit_from: b.yml\n")
    File.write(File.join(@dir, 'b.yml'), "inherit_from: a.yml\n")

    assert_error_on_stderr(run_yard_lint('-c', 'a.yml'), 'Configuration Error: ')
  end

  it 'prints an invalid config value error on stderr' do
    File.write(File.join(@dir, '.yard-lint.yml'), "Tags/Order: true\n")

    assert_error_on_stderr(run_yard_lint, 'Configuration Error:')
  end

  it 'prints the --init already-exists error on stderr' do
    File.write(File.join(@dir, '.yard-lint.yml'), "MinCoverage: 50\n")

    result = run_yard_lint('--init')

    assert_equal(1, result[:exit_code])
    assert_empty(result[:stdout])
    assert_equal(
      "Error: .yard-lint.yml already exists\nUse --init --force to overwrite\n",
      result[:stderr]
    )
  end

  it 'prints the --update missing config error on stderr' do
    assert_error_on_stderr(run_yard_lint('--update'), 'Error: ')
  end

  it 'prints the --auto-gen-config todo-exists error on stderr' do
    File.write(File.join(@dir, '.yard-lint-todo.yml'), "# existing\n")

    assert_error_on_stderr(run_yard_lint('--auto-gen-config'), 'Error: ')
  end

  it 'prints the --auto-gen-config missing path error on stderr' do
    assert_error_on_stderr(run_yard_lint('--auto-gen-config', 'nope/'), 'Error: ')
  end

  it 'prints the --check-todo missing todo error on stderr' do
    assert_error_on_stderr(run_yard_lint('--check-todo'), 'Error: ')
  end

  it 'prints the --check-todo broken todo YAML error on stderr' do
    File.write(File.join(@dir, '.yard-lint-todo.yml'), "Documentation/UndocumentedObjects:\n  Exclude: [unclosed\n")

    assert_error_on_stderr(run_yard_lint('--check-todo'), 'Configuration Error:')
  end

  it 'prints the --stdin missing path error on stderr' do
    assert_error_on_stderr(run_yard_lint('--stdin'), 'Error: ')
  end

  it 'prints the --stdin glob path error on stderr' do
    assert_error_on_stderr(run_yard_lint('--stdin', 'lib/*.rb'), 'Error: ')
  end

  it 'prints a missing path error on stderr' do
    assert_error_on_stderr(run_yard_lint('nope/'), 'Error: ')
  end

  %w[json sarif].each do |format|
    it "prints a missing path error on stderr with -f #{format}" do
      assert_error_on_stderr(run_yard_lint('-f', format, 'nope/'), 'Error: ')
    end
  end

  it 'prints a git error on stderr' do
    assert_error_on_stderr(run_yard_lint('--staged'), 'Git error: ')
  end
end
