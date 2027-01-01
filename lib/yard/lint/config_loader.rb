# frozen_string_literal: true

module Yard
  module Lint
    # Handles loading and merging of configuration files with inheritance support
    class ConfigLoader
      # Inheritance keys to skip when merging configs
      INHERITANCE_KEYS = %w[inherit_from inherit_gem].freeze

      class << self
        # Get the validator namespace module for a given validator name
        # @param validator_name [String] validator name (e.g., 'Tags/Order')
        # @return [Module, nil] validator namespace module or nil if doesn't exist
        def validator_module(validator_name)
          category, name = validator_name.split('/')
          module_path = "Validators::#{category}::#{name}"

          module_path.split('::').reduce(Yard::Lint) do |mod, const_name|
            return nil unless mod.const_defined?(const_name)

            mod.const_get(const_name)
          end
        end

        # Get the validator config for a given validator name
        # Dynamically resolves the config class based on the validator name
        # @param validator_name [String] validator name (e.g., 'Tags/Order')
        # @return [Class, nil] validator config class or nil if doesn't exist
        def validator_config(validator_name)
          namespace = validator_module(validator_name)
          return nil unless namespace

          # Return the Config class from within the validator namespace
          namespace.const_defined?(:Config) ? namespace.const_get(:Config) : nil
        end

        # Auto-discover validators from the codebase
        # Scans the validators directory and loads all validator modules that have
        # an .id method and .defaults method (indicating they're valid validators)
        # @return [Hash{String => Array<String>}] hash of category names to validator names
        def discover_validators
          categories = Hash.new { |h, k| h[k] = [] }

          validators_path = File.join(__dir__, 'validators')

          # Find all validator module files (e.g., validators/tags/order.rb)
          Dir.glob(File.join(validators_path, '*', '*.rb')).each do |file_path|
            # Require the validator module file to ensure it's loaded
            require file_path

            # Extract category and validator name from path
            # e.g., .../validators/tags/order.rb -> ['tags', 'order']
            relative_path = file_path.sub("#{validators_path}/", '')
            parts = relative_path.sub('.rb', '').split('/')
            category_dir = parts[0]
            validator_dir = parts[1]

            # Convert to proper casing:
            # 'tags' -> 'Tags', 'undocumented_objects' -> 'UndocumentedObjects'
            category = category_dir.split('_').map(&:capitalize).join
            validator = validator_dir.split('_').map(&:capitalize).join

            # Construct the validator name
            validator_name = "#{category}/#{validator}"

            # Verify it's a valid validator by checking if it has a Config class
            cfg = validator_config(validator_name)
            # Every validator must have a Config with id and defaults
            categories[category] << validator_name if cfg && cfg.id && cfg.defaults
          end

          # Sort for consistent ordering
          categories.transform_values(&:sort).sort.to_h
        end

        # Load configuration from file with inheritance support
        # @param path [String] path to configuration file
        # @return [Hash] merged configuration hash
        def load(path)
          new(path).load
        end

        # Load a YAML config file with alias/anchor support and clean errors.
        # Psych 4+ rejects aliases by default, breaking the common RuboCop-style
        # shared-section idiom; malformed YAML would otherwise escape as a raw
        # Psych::SyntaxError backtrace. Psych 4+ also refuses Date and Time
        # values, so an unquoted date in a config would escape as a raw
        # Psych::DisallowedClass backtrace.
        # @param path [String] path to the YAML file
        # @return [Hash] parsed YAML, or an empty hash for empty files
        # @raise [Errors::InvalidConfigError] when the path is a directory, the
        #   file contains invalid YAML or a disallowed value, or the parsed
        #   value is not a Hash
        def load_yaml_file(path)
          config = YAML.load_file(path, aliases: true) || {}
          unless config.is_a?(Hash)
            raise Errors::InvalidConfigError, "Invalid config in #{path}: expected a Hash, got #{config.class}"
          end

          config
        rescue Psych::SyntaxError, Psych::DisallowedClass => e
          raise Errors::InvalidConfigError, "Invalid YAML in #{path}: #{e.message}"
        rescue Errno::EISDIR
          raise Errors::InvalidConfigError, "Invalid config in #{path}: expected a file, found a directory"
        end
      end

      # All validator names (auto-discovered from codebase structure)
      ALL_VALIDATORS = discover_validators.values.flatten.freeze

      # Default configuration for each validator
      DEFAULT_VALIDATOR_CONFIG = {
        'Enabled' => true,
        'Severity' => nil, # Will use validator's default or department fallback
        'Exclude' => []
      }.freeze

      # @param path [String] path to configuration file
      def initialize(path)
        @path = path
        @loaded_files = []
      end

      # Load and merge configuration with inheritance
      # @return [Hash] final merged configuration
      def load
        load_file(@path)
      end

      private

      # Load a single configuration file and handle inheritance
      # @param path [String] path to configuration file
      # @return [Hash] configuration hash with inheritance resolved
      # @raise [Yard::Lint::Errors::CircularDependencyError] if circular dependency detected
      def load_file(path)
        # A cycle exists only when the file is an ancestor on the inheritance
        # path currently being loaded - @loaded_files acts as that stack.
        # A file reachable through several branches (diamond inheritance,
        # e.g. two configs sharing a common base) is legal.
        if @loaded_files.include?(path)
          raise Errors::CircularDependencyError, "Circular dependency detected: #{path}"
        end

        @loaded_files << path

        begin
          yaml = self.class.load_yaml_file(path)

          # Handle inheritance
          base_config = load_inherited_configs(yaml, File.dirname(path))

          # Merge current config over inherited config
          merge_configs(base_config, yaml)
        ensure
          @loaded_files.pop
        end
      end

      # Load all inherited configurations
      # @param yaml [Hash] current configuration hash
      # @param base_dir [String] directory containing the config file
      # @return [Hash] merged inherited configuration
      def load_inherited_configs(yaml, base_dir)
        config = {}

        # Load inherit_from (local files)
        if yaml['inherit_from']
          inherit_from_files(yaml['inherit_from']).each do |file|
            inherited_path = File.expand_path(file, base_dir)
            if File.exist?(inherited_path)
              inherited = load_file(inherited_path)
              config = merge_configs(config, inherited)
            else
              # Stay loud: silently skipping makes a renamed/deleted todo
              # baseline resurrect every baselined offense with no clue why
              $stderr.puts "Warning: inherit_from file '#{file}' not found " \
                           "(resolved to #{inherited_path}) - skipping"
            end
          end
        end

        # Load inherit_gem (gem-based configs)
        inherit_gem = yaml['inherit_gem']
        unless inherit_gem.nil?
          unless inherit_gem.is_a?(Hash)
            raise Errors::InvalidConfigError, "Invalid inherit_gem: must be a Hash, got #{inherit_gem.class}"
          end

          inherit_gem.each do |gem_name, gem_file|
            inherited = load_gem_config(gem_name, gem_file)
            config = merge_configs(config, inherited) if inherited
          end
        end

        config
      end

      # Normalize an inherit_from value to a list of paths
      # @param value [Object] configured value: a path or a list of paths
      # @return [Array<String>] config paths relative to the config file
      #   directory; an empty Hash gives an empty list, like an empty Array
      # @raise [Errors::InvalidConfigError] when the value is not a String, an
      #   Array of Strings or an empty Hash, or a path contains a null byte
      def inherit_from_files(value)
        return [] if value.is_a?(Hash) && value.empty?

        files = value.is_a?(Array) ? value : [value]

        files.each do |file|
          unless file.is_a?(String)
            raise Errors::InvalidConfigError,
              "Invalid inherit_from: must be a String or an Array of Strings, got #{file.class}"
          end

          raise Errors::InvalidConfigError, 'Invalid inherit_from: path contains null byte' if file.include?("\0")
        end

        files
      end

      # Load configuration from a gem
      # @param gem_name [String] name of the gem
      # @param gem_file [String, Array<String>] config file path, or list of paths,
      #   relative to the gem directory; later paths override earlier ones
      # @return [Hash, nil] configuration hash or nil if no file was found
      def load_gem_config(gem_name, gem_file)
        unless gem_name.is_a?(String)
          raise Errors::InvalidConfigError, "Invalid inherit_gem: gem name must be a String, got #{gem_name.class}"
        end

        raise Errors::InvalidConfigError, 'Invalid inherit_gem: gem name contains null byte' if gem_name.include?("\0")

        gem_spec = Gem::Specification.find_by_name(gem_name)
        config = nil

        gem_files(gem_name, gem_file).each do |file|
          config_path = File.join(gem_spec.gem_dir, file)

          if File.directory?(config_path)
            raise Errors::InvalidConfigError,
              "Invalid inherit_gem file '#{file}' in gem '#{gem_name}': expected a file, found a directory"
          end

          unless File.exist?(config_path)
            # Stay loud: Kernel#warn prints nothing under RUBYOPT=-W0, so a config
            # inheriting a file its gem does not ship would fail silently
            $stderr.puts "Warning: '#{file}' not found in gem '#{gem_name}' for configuration inheritance"
            next
          end

          inherited = load_file(config_path)
          config = config ? merge_configs(config, inherited) : inherited
        end

        config
      rescue Gem::MissingSpecError
        # Stay loud: Kernel#warn prints nothing under RUBYOPT=-W0, so a config
        # inheriting from a missing gem would fail silently
        $stderr.puts "Warning: Gem '#{gem_name}' not found for configuration inheritance"
        nil
      end

      # Normalize an inherit_gem file value to a list of paths
      # @param gem_name [String] name of the gem, for the error message
      # @param gem_file [Object] configured value: a path or a list of paths
      # @return [Array<String>] config paths relative to the gem directory
      # @raise [Errors::InvalidConfigError] when the value is not a non-empty
      #   String or a non-empty Array of non-empty Strings, or a path contains
      #   a null byte
      def gem_files(gem_name, gem_file)
        files = gem_file.is_a?(Array) ? gem_file : [gem_file]
        empty = "Invalid inherit_gem value for '#{gem_name}': must not be empty"

        raise Errors::InvalidConfigError, empty if files.empty?

        files.each do |file|
          raise Errors::InvalidConfigError, empty if file.nil? || (file.is_a?(String) && file.strip.empty?)

          unless file.is_a?(String)
            raise Errors::InvalidConfigError,
              "Invalid inherit_gem value for '#{gem_name}': must be a String or an Array of Strings, got #{file.class}"
          end

          if file.include?("\0")
            raise Errors::InvalidConfigError,
              "Invalid inherit_gem value for '#{gem_name}': path contains null byte"
          end
        end

        files
      end

      # Merge two configuration hashes
      # @param base [Hash] base configuration
      # @param override [Hash] overriding configuration
      # @return [Hash] merged configuration
      def merge_configs(base, override)
        result = base.dup

        override.each do |key, value|
          # Skip inheritance keys in merged result
          next if INHERITANCE_KEYS.include?(key)

          result[key] = if value.is_a?(Hash) && result[key].is_a?(Hash)
            merge_configs(result[key], value)
          elsif value.is_a?(Array) && result[key].is_a?(Array)
            # For arrays, override completely (RuboCop behavior)
            value
          else
            value
          end
        end

        result
      end
    end
  end
end
