# frozen_string_literal: true

describe 'Yard::Lint::Validators::Warnings::SyntaxError::Parser' do
  attr_reader :parser

  before do
    @parser = Yard::Lint::Validators::Warnings::SyntaxError::Parser.new
  end

  it 'initialize inherits from onelinebase parser' do
    assert_kind_of(Yard::Lint::Parsers::OneLineBase, parser)
  end

  it 'parses a syntax error warning' do
    warning = '[warn]: Syntax error in `lib/broken.rb`:(2,9): unexpected token'
    result = parser.call(warning)

    assert_equal(1, result.count)
    assert_equal('unexpected token', result.first[:message])
    assert_equal('lib/broken.rb', result.first[:location])
    assert_equal(2, result.first[:line])
  end

  it 'parses a cannot-parse warning and reports line 1' do
    warning = '[warn]: Cannot parse `lib/lat.rb\': invalid byte sequence in UTF-8'
    result = parser.call(warning)

    assert_equal(1, result.count)
    assert_equal('invalid byte sequence in UTF-8', result.first[:message])
    assert_equal('lib/lat.rb', result.first[:location])
    assert_equal(1, result.first[:line])
  end

  it 'parses both warning forms in one input' do
    input = [
      '[warn]: Syntax error in `a.rb`:(3,1): unexpected token',
      "[warn]: Cannot parse `b.rb': unknown encoding name - bogus"
    ].join("\n")
    result = parser.call(input)

    assert_equal(2, result.count)
    assert_equal(['a.rb', 'b.rb'], result.map { |o| o[:location] })
    assert_equal([3, 1], result.map { |o| o[:line] })
  end

  it 'keeps a path containing an apostrophe' do
    warning = "[warn]: Cannot parse `it's.rb': invalid byte sequence in UTF-8"
    result = parser.call(warning)

    assert_equal(1, result.count)
    assert_equal("it's.rb", result.first[:location])
    assert_equal('invalid byte sequence in UTF-8', result.first[:message])
  end

  it 'cuts the location at the first delimiter when the message contains one' do
    warning = "[warn]: Cannot parse `a.rb': unexpected `x': value"
    result = parser.call(warning)

    assert_equal('a.rb', result.first[:location])
    assert_equal("unexpected `x': value", result.first[:message])
  end

  it 'keeps a syntax error path containing the other form delimiter' do
    warning = "[warn]: Syntax error in `a': b.rb`:(3,4): unexpected token"
    result = parser.call(warning)

    assert_equal(1, result.count)
    assert_equal("a': b.rb", result.first[:location])
    assert_equal('unexpected token', result.first[:message])
    assert_equal(3, result.first[:line])
  end

  it 'keeps a syntax error path containing a backtick when the message has one too' do
    # the line and column are what close the path: without them a path or a
    # message holding a backtick moves where the path appears to end
    warning = '[warn]: Syntax error in `a`b.rb`:(3,4): unexpected `x` token'
    result = parser.call(warning)

    assert_equal(1, result.count)
    assert_equal('a`b.rb', result.first[:location])
    assert_equal('unexpected `x` token', result.first[:message])
    assert_equal(3, result.first[:line])
  end

  it 'reports no location for a warning line in an unexpected format' do
    # an offense without a location is dropped by the runner, so a line that
    # matches the general pattern but neither message form cannot crash a run
    result = parser.call('[warn]: Syntax error in an unexpected format')

    assert_equal(1, result.count)
    assert_nil(result.first[:location])
    assert_nil(result.first[:message])
  end

  it 'ignores the sibling exception and stack trace lines' do
    input = [
      "[warn]: Cannot parse `lat.rb': invalid byte sequence in UTF-8",
      '[warn]: ArgumentError: invalid byte sequence in UTF-8',
      '[warn]: Stack trace:'
    ].join("\n")
    result = parser.call(input)

    assert_equal(1, result.count)
  end

  it 'handles empty input' do
    assert_empty(parser.call(''))
  end
end
