# frozen_string_literal: true

# Proves that Tags/InvalidTypes and Tags/TypeSyntax accept the '|', '&' and
# '[...]' type syntax of YARD 0.9.46, and keep '|' (and '%') from the type text
# in their messages, although '|' also separates the fields in the validator
# output.
describe 'Pipe in type messages' do
  attr_reader :fixture_path, :config

  before do
    @fixture_path = File.expand_path('../fixtures/pipe_in_type.rb', __dir__)
    @config = test_config do |c|
      c.set_validator_config('Tags/InvalidTypes', 'Enabled', true)
      c.set_validator_config('Tags/TypeSyntax', 'Enabled', true)
    end
  end

  # @param name [String] offense name
  # @param method_name [String] method the offense is reported on
  # @return [String, nil] message of the matching offense
  def message_for(name, method_name)
    line = File.readlines(fixture_path).index { |l| l.include?("def #{method_name}") } + 1
    result = Yard::Lint.run(path: fixture_path, config: config, progress: false)
    result.offenses.find { |o| o[:name] == name && o[:line] == line }&.fetch(:message)
  end

  it 'InvalidTypes accepts a spaced union' do
    assert_nil(message_for('InvalidTagType', 'find'))
  end

  it 'InvalidTypes accepts a multi-line union' do
    assert_nil(message_for('InvalidTagType', 'join'))
  end

  it 'InvalidTypes accepts an unspaced union' do
    assert_nil(message_for('InvalidTagType', 'fetch'))
  end

  it 'InvalidTypes accepts an intersection' do
    assert_nil(message_for('InvalidTagType', 'compare'))
  end

  it 'InvalidTypes accepts a grouped union in an intersection' do
    assert_nil(message_for('InvalidTagType', 'group'))
  end

  it 'InvalidTypes reports the unknown member of a union' do
    assert_equal(
      'The `misspelled` has invalid type(s): @return: `strng` in `strng | nil`',
      message_for('InvalidTagType', 'misspelled')
    )
  end

  it 'InvalidTypes keeps a percent sign next to a pipe' do
    assert_equal(
      'The `rate` has invalid type(s): @return: `Rate%` in `Rate%|nil`',
      message_for('InvalidTagType', 'rate')
    )
  end

  it 'InvalidTypes keeps a colon in the param name' do
    assert_equal('The `kw` has invalid type(s): @param foo:: `strng`', message_for('InvalidTagType', 'kw'))
  end

  it 'InvalidTypes keeps a pipe in the param name' do
    assert_equal('The `pick` has invalid type(s): @param a|b: `strng`', message_for('InvalidTagType', 'pick'))
  end

  it 'TypeSyntax accepts unions, intersections and groups' do
    %w[find join fetch compare group].each do |method_name|
      assert_nil(message_for('InvalidTypeSyntax', method_name), method_name)
    end
  end

  it 'TypeSyntax reports a multi-line type without a pipe' do
    assert_includes(message_for('InvalidTypeSyntax', 'split'), "'Array<String,\nInteger]")
  end

  it 'TypeSyntax keeps a percent sign next to a pipe' do
    assert_includes(message_for('InvalidTypeSyntax', 'rate'), "'Rate%|nil'")
  end
end
