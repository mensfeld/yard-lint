# frozen_string_literal: true

describe 'Yard::Lint::ConfigLoader' do
  attr_reader :config_dir, :config_path

  before do
    @config_dir = File.expand_path('../../../fixtures', __dir__)
    @config_path = File.join(config_dir, 'test_config.yml')
    FileUtils.mkdir_p(config_dir)
  end

  after do
    FileUtils.rm_f(config_path)
  end

  # .load (class method)

  it 'load loads a configuration file' do
    config_path_local = File.join(config_dir, 'basic_config.yml')
    File.write(config_path_local, "AllValidators:\n  Exclude:\n    - 'vendor/**/*'")

    config = Yard::Lint::ConfigLoader.load(config_path_local)

    assert_kind_of(Hash, config)
    assert_equal(['vendor/**/*'], config['AllValidators']['Exclude'])

    File.delete(config_path_local)
  end

  # .validator_module

  it 'validator module returns the correct module for tags order' do
    assert_equal(Yard::Lint::Validators::Tags::Order, Yard::Lint::ConfigLoader.validator_module('Tags/Order'))
  end

  it 'validator module returns the correct module for tags invalidtypes' do
    assert_equal(Yard::Lint::Validators::Tags::InvalidTypes, Yard::Lint::ConfigLoader.validator_module('Tags/InvalidTypes'))
  end

  it 'validator module returns the correct module for tags apitags' do
    assert_equal(Yard::Lint::Validators::Tags::ApiTags, Yard::Lint::ConfigLoader.validator_module('Tags/ApiTags'))
  end

  it 'validator module returns the correct module for documentation undocumentedmethodarguments' do
    assert_equal(
      Yard::Lint::Validators::Documentation::UndocumentedMethodArguments,
      Yard::Lint::ConfigLoader.validator_module('Documentation/UndocumentedMethodArguments')
    )
  end

  it 'validator module returns the correct module for semantic abstractmethods' do
    assert_equal(
      Yard::Lint::Validators::Semantic::AbstractMethods,
      Yard::Lint::ConfigLoader.validator_module('Semantic/AbstractMethods')
    )
  end

  it 'validator module returns the correct module for warnings unknowntag' do
    assert_equal(
      Yard::Lint::Validators::Warnings::UnknownTag,
      Yard::Lint::ConfigLoader.validator_module('Warnings/UnknownTag')
    )
  end

  it 'validator module returns the correct module for documentation undocumentedobjects' do
    assert_equal(
      Yard::Lint::Validators::Documentation::UndocumentedObjects,
      Yard::Lint::ConfigLoader.validator_module('Documentation/UndocumentedObjects')
    )
  end

  it 'validator module returns nil for non existent validators' do
    assert_nil(Yard::Lint::ConfigLoader.validator_module('Tags/NonExistent'))
  end

  # #load (instance method)

  it 'load loads a simple configuration' do
    File.write(config_path, <<~YAML)
      AllValidators:
        Exclude:
          - 'test/**/*'
    YAML

    loader = Yard::Lint::ConfigLoader.new(config_path)
    config = loader.load

    assert_equal(['test/**/*'], config['AllValidators']['Exclude'])
  end

  it 'load handles empty configuration files' do
    File.write(config_path, '')

    loader = Yard::Lint::ConfigLoader.new(config_path)
    config = loader.load

    assert_equal({}, config)
  end

  it 'load merges inherited configurations with inherit from' do
    base_config_path = File.join(config_dir, 'base_config.yml')
    File.write(base_config_path, <<~YAML)
      AllValidators:
        Exclude:
          - 'base/**/*'
    YAML

    File.write(config_path, <<~YAML)
      inherit_from: base_config.yml
      AllValidators:
        FailOnSeverity: error
    YAML

    loader = Yard::Lint::ConfigLoader.new(config_path)
    config = loader.load

    assert_equal(['base/**/*'], config['AllValidators']['Exclude'])
    assert_equal('error', config['AllValidators']['FailOnSeverity'])

    FileUtils.rm_f(base_config_path)
  end

  it 'load handles multiple inherited files with inherit from' do
    base1_path = File.join(config_dir, 'base1.yml')
    base2_path = File.join(config_dir, 'base2.yml')

    File.write(base1_path, <<~YAML)
      Tags/Order:
        Enabled: false
    YAML

    File.write(base2_path, <<~YAML)
      Tags/InvalidTypes:
        Enabled: false
    YAML

    File.write(config_path, <<~YAML)
      inherit_from:
        - base1.yml
        - base2.yml
    YAML

    loader = Yard::Lint::ConfigLoader.new(config_path)
    config = loader.load

    assert_equal(false, config['Tags/Order']['Enabled'])
    assert_equal(false, config['Tags/InvalidTypes']['Enabled'])

    FileUtils.rm_f([base1_path, base2_path])
  end

  it 'load raises error on circular dependencies' do
    circular1_path = File.join(config_dir, 'circular1.yml')
    circular2_path = File.join(config_dir, 'circular2.yml')

    File.write(circular1_path, <<~YAML)
      inherit_from: circular2.yml
    YAML

    File.write(circular2_path, <<~YAML)
      inherit_from: circular1.yml
    YAML

    loader = Yard::Lint::ConfigLoader.new(circular1_path)

    assert_raises(Yard::Lint::Errors::CircularDependencyError) { loader.load }

    FileUtils.rm_f([circular1_path, circular2_path])
  end

  it 'load overrides inherited array values completely' do
    base_config_path = File.join(config_dir, 'base_config.yml')
    File.write(base_config_path, <<~YAML)
      AllValidators:
        Exclude:
          - 'vendor/**/*'
          - 'node_modules/**/*'
    YAML

    File.write(config_path, <<~YAML)
      inherit_from: base_config.yml
      AllValidators:
        Exclude:
          - 'test/**/*'
    YAML

    loader = Yard::Lint::ConfigLoader.new(config_path)
    config = loader.load

    # Arrays should be completely replaced, not merged
    assert_equal(['test/**/*'], config['AllValidators']['Exclude'])

    FileUtils.rm_f(base_config_path)
  end

  it 'load merges hash values deeply' do
    base_config_path = File.join(config_dir, 'base_config.yml')
    File.write(base_config_path, <<~YAML)
      Tags/Order:
        Enabled: true
        Severity: convention
    YAML

    File.write(config_path, <<~YAML)
      inherit_from: base_config.yml
      Tags/Order:
        Severity: warning
    YAML

    loader = Yard::Lint::ConfigLoader.new(config_path)
    config = loader.load

    assert_equal(true, config['Tags/Order']['Enabled'])
    assert_equal('warning', config['Tags/Order']['Severity'])

    FileUtils.rm_f(base_config_path)
  end

  it 'load skips non existent inherited files' do
    File.write(config_path, <<~YAML)
      inherit_from: non_existent.yml
      AllValidators:
        FailOnSeverity: error
    YAML

    loader = Yard::Lint::ConfigLoader.new(config_path)
    config = loader.load

    assert_equal('error', config['AllValidators']['FailOnSeverity'])
  end

  # gem inheritance

  it 'gem inheritance handles missing gems gracefully' do
    gem_config_path = File.join(config_dir, 'test_gem_config.yml')
    File.write(gem_config_path, <<~YAML)
      inherit_gem:
        non_existent_gem: config.yml
    YAML

    loader = Yard::Lint::ConfigLoader.new(gem_config_path)

    loader.load

    FileUtils.rm_f(gem_config_path)
  end

  it 'gem inheritance handles a file missing from an installed gem gracefully' do
    gem_config_path = File.join(config_dir, 'test_gem_config.yml')
    File.write(gem_config_path, <<~YAML)
      inherit_gem:
        yard: no_such_config.yml
      AllValidators:
        FailOnSeverity: error
    YAML

    loader = Yard::Lint::ConfigLoader.new(gem_config_path)
    config = loader.load

    assert_equal('error', config['AllValidators']['FailOnSeverity'])

    FileUtils.rm_f(gem_config_path)
  end

  # Acts as a gem directory so file cases need no installed gem.
  # `Gem::Specification.stubs` is RubyGems' own method, so mocha goes through `expects`.
  # @param gem_name [String] name used in the config
  # @param dir [String] directory to act as the gem directory
  def stub_gem(gem_name, dir)
    spec = Struct.new(:gem_dir).new(dir)
    Gem::Specification.expects(:find_by_name).with(gem_name).returns(spec)
  end

  # inherit_gem value validation

  [
    ['a String', "inherit_gem: shared.yml\n", 'String'],
    ['an Integer', "inherit_gem: 42\n", 'Integer'],
    ['an Array', "inherit_gem:\n  - shared.yml\n", 'Array'],
    ['a Boolean', "inherit_gem: false\n", 'FalseClass']
  ].each do |label, yaml, klass|
    it "gem inheritance rejects an inherit_gem that is #{label}" do
      path = File.join(config_dir, 'inherit_gem_type.yml')
      File.write(path, yaml)

      error = assert_raises(Yard::Lint::Errors::InvalidConfigError) { Yard::Lint::ConfigLoader.load(path) }

      assert_equal("Invalid inherit_gem: must be a Hash, got #{klass}", error.message)

      FileUtils.rm_f(path)
    end
  end

  it 'gem inheritance rejects a gem name that is not a String' do
    path = File.join(config_dir, 'gem_name_type.yml')
    File.write(path, "inherit_gem:\n  42: config.yml\n")

    error = assert_raises(Yard::Lint::Errors::InvalidConfigError) { Yard::Lint::ConfigLoader.load(path) }

    assert_equal('Invalid inherit_gem: gem name must be a String, got Integer', error.message)

    FileUtils.rm_f(path)
  end

  [
    ['nil', "inherit_gem:\n  yard:\n"],
    ['an empty String', "inherit_gem:\n  yard: ''\n"],
    ['whitespace', "inherit_gem:\n  yard: ' '\n"],
    ['an empty Array', "inherit_gem:\n  yard: []\n"],
    ['an Array with an empty String', "inherit_gem:\n  yard:\n    - ok.yml\n    - ''\n"]
  ].each do |label, yaml|
    it "gem inheritance rejects an empty inherit_gem file value (#{label})" do
      path = File.join(config_dir, 'gem_file_empty.yml')
      File.write(path, yaml)

      error = assert_raises(Yard::Lint::Errors::InvalidConfigError) { Yard::Lint::ConfigLoader.load(path) }

      assert_equal("Invalid inherit_gem value for 'yard': must not be empty", error.message)

      FileUtils.rm_f(path)
    end
  end

  [
    ['an Integer', "inherit_gem:\n  yard: 42\n", 'Integer'],
    ['a Hash', "inherit_gem:\n  yard:\n    a: b\n", 'Hash'],
    ['an Array with an Integer', "inherit_gem:\n  yard:\n    - ok.yml\n    - 42\n", 'Integer']
  ].each do |label, yaml, klass|
    it "gem inheritance rejects an inherit_gem file value that is #{label}" do
      path = File.join(config_dir, 'gem_file_type.yml')
      File.write(path, yaml)

      error = assert_raises(Yard::Lint::Errors::InvalidConfigError) { Yard::Lint::ConfigLoader.load(path) }

      assert_equal(
        "Invalid inherit_gem value for 'yard': must be a String or an Array of Strings, got #{klass}",
        error.message
      )

      FileUtils.rm_f(path)
    end
  end

  it 'gem inheritance rejects a file path that is a directory in the gem' do
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, 'sub'))
      stub_gem('fake_gem', dir)
      path = File.join(config_dir, 'gem_dir.yml')
      File.write(path, "inherit_gem:\n  fake_gem: sub\n")

      error = assert_raises(Yard::Lint::Errors::InvalidConfigError) { Yard::Lint::ConfigLoader.load(path) }

      assert_equal(
        "Invalid inherit_gem file 'sub' in gem 'fake_gem': expected a file, found a directory",
        error.message
      )

      FileUtils.rm_f(path)
    end
  end

  it 'gem inheritance rejects an Array whose second path is a directory' do
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, 'ok.yml'), "AllValidators:\n  FailOnSeverity: warning\n")
      FileUtils.mkdir_p(File.join(dir, 'sub'))
      stub_gem('fake_gem', dir)
      path = File.join(config_dir, 'gem_array_dir.yml')
      File.write(path, "inherit_gem:\n  fake_gem:\n    - ok.yml\n    - sub\n")

      error = assert_raises(Yard::Lint::Errors::InvalidConfigError) { Yard::Lint::ConfigLoader.load(path) }

      assert_equal(
        "Invalid inherit_gem file 'sub' in gem 'fake_gem': expected a file, found a directory",
        error.message
      )

      FileUtils.rm_f(path)
    end
  end

  it 'gem inheritance rejects a file path with a null byte' do
    Dir.mktmpdir do |dir|
      stub_gem('fake_gem', dir)
      path = File.join(config_dir, 'gem_file_null.yml')
      File.write(path, "inherit_gem:\n  fake_gem: \"a\\0b\"\n")

      error = assert_raises(Yard::Lint::Errors::InvalidConfigError) { Yard::Lint::ConfigLoader.load(path) }

      assert_equal("Invalid inherit_gem value for 'fake_gem': path contains null byte", error.message)

      FileUtils.rm_f(path)
    end
  end

  it 'gem inheritance rejects a gem name with a null byte' do
    path = File.join(config_dir, 'gem_name_null.yml')
    File.write(path, "inherit_gem:\n  \"a\\0b\": config.yml\n")

    error = assert_raises(Yard::Lint::Errors::InvalidConfigError) { Yard::Lint::ConfigLoader.load(path) }

    assert_equal('Invalid inherit_gem: gem name contains null byte', error.message)

    FileUtils.rm_f(path)
  end

  [
    ['an Array', "- a\n- b\n", 'Array'],
    ['a scalar', "42\n", 'Integer']
  ].each do |label, content, klass|
    it "gem inheritance rejects a gem config file whose YAML is #{label}" do
      Dir.mktmpdir do |dir|
        File.write(File.join(dir, 'bad.yml'), content)
        stub_gem('fake_gem', dir)
        path = File.join(config_dir, 'gem_bad_content.yml')
        File.write(path, "inherit_gem:\n  fake_gem: bad.yml\n")

        error = assert_raises(Yard::Lint::Errors::InvalidConfigError) { Yard::Lint::ConfigLoader.load(path) }

        assert_equal("Invalid config in #{File.join(dir, 'bad.yml')}: expected a Hash, got #{klass}", error.message)

        FileUtils.rm_f(path)
      end
    end
  end

  it 'gem inheritance rejects a gem config file with an unquoted date' do
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, 'dated.yml'), "AllValidators:\n  MinCoverage: 2024-01-01\n")
      stub_gem('fake_gem', dir)
      path = File.join(config_dir, 'gem_dated.yml')
      File.write(path, "inherit_gem:\n  fake_gem: dated.yml\n")

      error = assert_raises(Yard::Lint::Errors::InvalidConfigError) { Yard::Lint::ConfigLoader.load(path) }

      assert_includes(error.message, File.join(dir, 'dated.yml'))
      assert_includes(error.message, 'unspecified class: Date')

      FileUtils.rm_f(path)
    end
  end

  it 'gem inheritance treats an empty gem config file as an empty config' do
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, 'blank.yml'), '')
      stub_gem('fake_gem', dir)
      path = File.join(config_dir, 'gem_blank.yml')
      File.write(path, "inherit_gem:\n  fake_gem: blank.yml\n")

      config = Yard::Lint::ConfigLoader.load(path)

      assert_equal({}, config)

      FileUtils.rm_f(path)
    end
  end

  it 'gem inheritance loads a single valid file from a gem' do
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, 'base.yml'), "AllValidators:\n  FailOnSeverity: warning\n")
      stub_gem('fake_gem', dir)
      path = File.join(config_dir, 'gem_single.yml')
      File.write(path, "inherit_gem:\n  fake_gem: base.yml\n")

      config = Yard::Lint::ConfigLoader.load(path)

      assert_equal('warning', config['AllValidators']['FailOnSeverity'])

      FileUtils.rm_f(path)
    end
  end

  it 'gem inheritance loads an Array of files in order and the local config last' do
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, 'one.yml'), "AllValidators:\n  FailOnSeverity: convention\n  MinCoverage: 10\n  YardOptions: ['--no-output']\n")
      File.write(File.join(dir, 'two.yml'), "AllValidators:\n  FailOnSeverity: error\n  MinCoverage: 20\n")
      stub_gem('fake_gem', dir)
      path = File.join(config_dir, 'gem_array.yml')
      File.write(path, <<~YAML)
        inherit_gem:
          fake_gem:
            - one.yml
            - two.yml
        AllValidators:
          MinCoverage: 30
          Exclude:
            - 'spec/**/*'
      YAML

      config = Yard::Lint::ConfigLoader.load(path)

      assert_equal('error', config['AllValidators']['FailOnSeverity'])
      assert_equal(30, config['AllValidators']['MinCoverage'])
      assert_equal(['--no-output'], config['AllValidators']['YardOptions'])
      assert_equal(['spec/**/*'], config['AllValidators']['Exclude'])

      FileUtils.rm_f(path)
    end
  end

  it 'gem inheritance skips a missing file in an Array and loads the rest' do
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, 'one.yml'), "AllValidators:\n  FailOnSeverity: warning\n")
      stub_gem('fake_gem', dir)
      path = File.join(config_dir, 'gem_array_missing.yml')
      File.write(path, <<~YAML)
        inherit_gem:
          fake_gem:
            - no_such.yml
            - one.yml
      YAML

      config = Yard::Lint::ConfigLoader.load(path)

      assert_equal('warning', config['AllValidators']['FailOnSeverity'])

      FileUtils.rm_f(path)
    end
  end

  # inherit_from value validation

  [
    ['a Hash', "inherit_from:\n  a: b\n", 'Hash'],
    ['an Integer', "inherit_from: 42\n", 'Integer'],
    ['an Array with an Integer', "inherit_from:\n  - ok.yml\n  - 42\n", 'Integer'],
    ['a nested Array', "inherit_from:\n  - - nested.yml\n", 'Array']
  ].each do |label, yaml, klass|
    it "inherit_from rejects a value that is #{label}" do
      path = File.join(config_dir, 'inherit_from_type.yml')
      File.write(path, yaml)

      error = assert_raises(Yard::Lint::Errors::InvalidConfigError) { Yard::Lint::ConfigLoader.load(path) }

      assert_equal("Invalid inherit_from: must be a String or an Array of Strings, got #{klass}", error.message)

      FileUtils.rm_f(path)
    end
  end

  [
    ['nil', "inherit_from:\n"],
    ['false', "inherit_from: false\n"],
    ['an empty Array', "inherit_from: []\n"],
    ['an empty Hash', "inherit_from: {}\n"]
  ].each do |label, yaml|
    it "inherit_from accepts #{label} and inherits nothing" do
      path = File.join(config_dir, 'inherit_from_empty.yml')
      File.write(path, yaml)

      config = Yard::Lint::ConfigLoader.load(path)

      assert_equal({}, config)

      FileUtils.rm_f(path)
    end
  end

  it 'inherit_from rejects a path with a null byte' do
    path = File.join(config_dir, 'inherit_from_null.yml')
    File.write(path, "inherit_from: \"a\\0b\"\n")

    error = assert_raises(Yard::Lint::Errors::InvalidConfigError) { Yard::Lint::ConfigLoader.load(path) }

    assert_equal('Invalid inherit_from: path contains null byte', error.message)

    FileUtils.rm_f(path)
  end

  it 'inherit_from rejects a file that is a directory' do
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, 'sub'))
      path = File.join(dir, 'c.yml')
      File.write(path, "inherit_from: sub\n")

      error = assert_raises(Yard::Lint::Errors::InvalidConfigError) { Yard::Lint::ConfigLoader.load(path) }

      assert_equal("Invalid config in #{File.join(dir, 'sub')}: expected a file, found a directory", error.message)
    end
  end

  it 'inherit_from rejects an empty String, which names the config directory' do
    Dir.mktmpdir do |dir|
      path = File.join(dir, 'c.yml')
      File.write(path, "inherit_from: \"\"\n")

      error = assert_raises(Yard::Lint::Errors::InvalidConfigError) { Yard::Lint::ConfigLoader.load(path) }

      assert_equal("Invalid config in #{dir}: expected a file, found a directory", error.message)
    end
  end

  # non-Hash config files

  it 'load rejects a config file whose YAML is not a Hash' do
    path = File.join(config_dir, 'not_hash.yml')
    File.write(path, "- a\n")

    error = assert_raises(Yard::Lint::Errors::InvalidConfigError) { Yard::Lint::ConfigLoader.load(path) }

    assert_equal("Invalid config in #{path}: expected a Hash, got Array", error.message)

    FileUtils.rm_f(path)
  end

  it 'inherit_from rejects a file whose YAML is not a Hash' do
    base_path = File.join(config_dir, 'bad_base.yml')
    File.write(base_path, "42\n")
    path = File.join(config_dir, 'inherits_bad.yml')
    File.write(path, "inherit_from: bad_base.yml\n")

    error = assert_raises(Yard::Lint::Errors::InvalidConfigError) { Yard::Lint::ConfigLoader.load(path) }

    assert_equal("Invalid config in #{base_path}: expected a Hash, got Integer", error.message)

    FileUtils.rm_f([base_path, path])
  end

  # merge behavior

  it 'merge behavior does not include inherit from in merged config' do
    merge_config_path = File.join(config_dir, 'merge_test.yml')
    File.write(merge_config_path, <<~YAML)
      inherit_from: base.yml
      AllValidators:
        Exclude:
          - 'test/**/*'
    YAML

    loader = Yard::Lint::ConfigLoader.new(merge_config_path)
    config = loader.load

    assert_equal(false, config.key?('inherit_from'))

    FileUtils.rm_f(merge_config_path)
  end

  it 'merge behavior does not include inherit gem in merged config' do
    merge_config_path = File.join(config_dir, 'merge_test.yml')
    File.write(merge_config_path, <<~YAML)
      inherit_gem:
        some_gem: config.yml
      AllValidators:
        Exclude:
          - 'test/**/*'
    YAML

    loader = Yard::Lint::ConfigLoader.new(merge_config_path)
    config = loader.load

    assert_equal(false, config.key?('inherit_gem'))

    FileUtils.rm_f(merge_config_path)
  end

  it 'merge behavior merges scalar values by overriding' do
    base_config_path = File.join(config_dir, 'scalar_base.yml')
    merge_config_path = File.join(config_dir, 'merge_test.yml')

    File.write(base_config_path, <<~YAML)
      AllValidators:
        FailOnSeverity: warning
    YAML

    File.write(merge_config_path, <<~YAML)
      inherit_from: scalar_base.yml
      AllValidators:
        FailOnSeverity: error
    YAML

    loader = Yard::Lint::ConfigLoader.new(merge_config_path)
    config = loader.load

    assert_equal('error', config['AllValidators']['FailOnSeverity'])

    FileUtils.rm_f([base_config_path, merge_config_path])
  end
end
