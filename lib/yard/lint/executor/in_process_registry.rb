# frozen_string_literal: true

module Yard
  module Lint
    # In-process execution components for YARD validation.
    # Provides registry management, query execution, and result collection
    # for running validators within the same Ruby process.
    module Executor
      # Manages shared YARD::Registry for in-process execution.
      # Ensures files are parsed once and shared across all validators.
      class InProcessRegistry
        # Statements YARD registers an alias for
        ALIAS_KEYWORDS = %w[alias alias_method].freeze

        # A keyword or method name in an alias statement
        ALIAS_TOKEN = /[^\s,():"']+/

        private_constant :ALIAS_KEYWORDS, :ALIAS_TOKEN

        # @return [Array<String>] warnings captured during parsing
        attr_reader :warnings

        def initialize
          @parsed = false
          @warnings = []
          @mutex = Mutex.new
        end

        # Parse Ruby source files and populate the YARD registry.
        # Captures any warnings emitted by YARD during parsing for later dispatch.
        # @param files [Array<String>] absolute or relative paths to Ruby source files
        # @param source [String, nil] in-memory source; when given, `files.first` is used
        #   as the virtual filename for registry/location reporting only
        # @return [void]
        def parse(files, source: nil)
          @mutex.synchronize do
            return if @parsed

            YARD::Registry.clear

            # Register custom tags declared in .yardopts so the parser does not
            # warn about them (matching how the real `yard` command behaves).
            register_yardopts_tags

            # Suppress YARD's default output by setting log level high
            # YARD uses its own logging levels, 4 is ERROR/FATAL level
            original_level = YARD::Logger.instance.level
            YARD::Logger.instance.level = 4 # Only show fatal errors

            begin
              if source
                virtual_path = files.first
                # First pass: register directive/macro definitions from the in-memory source.
                # We set parser.file manually so registered objects carry the virtual path.
                parse_source_string(source, virtual_path)
                # Clear checksums so the second pass is not skipped
                YARD::Registry.checksums.clear
                # Second pass: full parse with all directives available
                @warnings = capture_warnings { parse_source_string(source, virtual_path) }
              else
                unrecordable = unrecordable_names(files)
                parseable = files - unrecordable.keys

                # First pass: parse all files to process directive definitions
                @warnings = capture_warnings { YARD.parse(parseable) } + unrecordable_warnings(unrecordable)

                if second_pass_needed?
                  # The first pass parses a constant defined in a later file before
                  # applying `private_constant`. The second pass applies it first and
                  # then the constant definition makes it public again.
                  private_constants = YARD::Registry.all(:constant).select do |constant|
                    constant.visibility == :private
                  end

                  # Clear checksums to force reparsing without clearing the registry.
                  # This keeps the objects of the first pass available to the second,
                  # so macros and copied methods resolve regardless of parse order.
                  YARD::Registry.checksums.clear

                  # Second pass: reparse files now that all definitions are available
                  @warnings = capture_warnings { YARD.parse(parseable) } + unrecordable_warnings(unrecordable)

                  private_constants.each { |constant| constant.visibility = :private }
                end
              end

              @parsed = true
            ensure
              # Restore the log level even if parsing raises, so a single bad
              # file does not leave YARD's global logger silenced for the run.
              YARD::Logger.instance.level = original_level
            end
          end
        end

        # Check if registry has been parsed
        # @return [Boolean]
        def parsed?
          @parsed
        end

        # Get all objects from the registry
        # @return [Array<YARD::CodeObjects::Base>]
        def all_objects
          YARD::Registry.all
        end

        # Get objects filtered for a specific validator
        # @param visibility [Symbol] visibility filter, either :all or :public
        # @param file_excludes [Array<String>] glob patterns for files to exclude
        # @param file_selection [Array<String>, nil] specific files to include (nil = all files,
        #   empty = no files)
        # @return [Array<YARD::CodeObjects::Base>]
        def objects_for_validator(visibility:, file_excludes: [], file_selection: nil)
          objects = all_objects

          # Filter by visibility
          unless visibility == :all
            objects = objects.select do |obj|
              !obj.respond_to?(:visibility) || obj.visibility == :public
            end
          end

          # Filter by file selection (if provided)
          if file_selection
            expanded_selection = file_selection.to_set { |f| File.expand_path(f) }
            objects = objects.select do |obj|
              obj.file && expanded_selection.include?(File.expand_path(obj.file))
            end
          end

          # Filter by file excludes
          unless file_excludes.empty?
            objects = objects.reject do |obj|
              next false unless obj.file

              file_excludes.any? do |pattern|
                File.fnmatch(pattern, obj.file, Config::EXCLUDE_FLAGS)
              end
            end
          end

          objects
        end

        # Clear the registry and reset state
        # @return [void]
        def clear!
          @mutex.synchronize do
            YARD::Registry.clear
            @parsed = false
            @warnings = []
          end
        end

        private

        # Reads .yardopts (if present in the working directory) and registers
        # any custom tags it declares, so YARD does not emit "Unknown tag"
        # warnings for tags the project has defined - the same tags the real
        # `yard` command would honor.
        # @return [void]
        def register_yardopts_tags
          yardopts = File.join(Dir.pwd, '.yardopts')
          return unless File.exist?(yardopts)

          require 'shellwords'
          args = Shellwords.split(File.read(yardopts))
          index = 0
          while index < args.length
            # Tag-defining options: --tag, --type-tag, --type-name-tag,
            # --name-tag, --title-tag all make the tag name "known".
            if args[index] =~ /\A--(?:type-|type-name-|name-|title-)?tag\z/ && args[index + 1]
              name = args[index + 1].split(':', 2).first
              YARD::Tags::Library.define_tag(name, name.to_sym) if name && !name.empty?
              index += 2
            else
              index += 1
            end
          end
        rescue StandardError => e
          warn "[YARD::Lint] Failed to load .yardopts tags: #{e.message}" if ENV['DEBUG']
        end

        # Files whose names YARD cannot record, mapped to the error its
        # File.cleanpath raises for them. YARD forces each path to the locale
        # encoding and cleans it before recording the name; a name that is not
        # valid in that encoding raises there, and YARD then reports the file
        # as `(stdin)`, losing which file failed. Only such a name can raise,
        # so `valid_encoding?` screens the good files out first and the clean
        # runs for the rare bad one, which is also where the message comes from.
        # @param files [Array<String>] the file list given to {#parse}
        # @return [Hash{String => ArgumentError}] the unrecordable files, in parse order
        def unrecordable_names(files)
          files.each_with_object({}) do |file, unrecordable|
            path = file.dup.force_encoding(Encoding.default_external)
            next if path.valid_encoding?

            File.cleanpath(path)
          rescue ArgumentError => e
            unrecordable[file] = e
          end
        end

        # Warnings for the unrecordable files, in the shape of YARD's own
        # `Cannot parse` warning, so the SyntaxError validator reports each
        # file at its real path.
        # @param unrecordable [Hash{String => ArgumentError}] from {#unrecordable_names}
        # @return [Array<String>] warning messages without the `[warn]:` prefix
        def unrecordable_warnings(unrecordable)
          unrecordable.map do |file, error|
            "Cannot parse `#{locale_path(file)}': #{error.message}"
          end
        end

        # A path as valid UTF-8: re-tagged when its bytes allow it (the usual
        # file-name encoding even under a C locale), with invalid bytes
        # replaced when they do not. The warning pipeline matches warnings with
        # regexps, which raise on strings with invalid bytes, so the path must
        # be valid UTF-8 before it enters a warning.
        # @param file [String] the path from the file list
        # @return [String] the path as valid UTF-8
        def locale_path(file)
          file.dup.force_encoding(Encoding::UTF_8).scrub
        end

        # Tells whether the first pass left objects that depend on parse order.
        # A macro may be used before its definition; an alias or `module_function :name`
        # copies a method that may be defined later, and YARD gives a module function
        # copy of a `?` method an inferred `@return` that its instance twin gets only on
        # a reparse. Skipping the second pass in these cases would change the offenses.
        # @return [Boolean]
        def second_pass_needed?
          return true unless YARD::Registry.all(:macro).empty?

          YARD::Registry.all(:method).any? do |method|
            stale_alias?(method) || stale_module_function_copy?(method)
          end
        end

        # YARD drops the alias entry once the aliased method is defined, so an alias
        # registered before its method is known only by what the alias handler leaves:
        # the alias statement as source (a resolved alias copies the method's source)
        # and a bare `def <alias>` signature. YARD never resolves a module scope alias,
        # so a reparse would not change it.
        # @param method [YARD::CodeObjects::MethodObject]
        # @return [Boolean] true when the method is an alias of a method parsed later
        def stale_alias?(method)
          return false if method.module_function?
          return false unless method.signature == "def #{method.name}"

          source = method.source.to_s
          return false unless source.start_with?('alias')

          # `alias new old`, `alias_method :new, :old`
          keyword, _new_name, old_name = source.scan(ALIAS_TOKEN)
          return false unless ALIAS_KEYWORDS.include?(keyword) && old_name

          # Looked up by path: a children scan per alias is quadratic in the
          # number of methods of a namespace
          target = YARD::Registry.at(method.path.delete_suffix(method.name.to_s) + old_name)
          target.is_a?(YARD::CodeObjects::MethodObject)
        end

        # @param method [YARD::CodeObjects::MethodObject]
        # @return [Boolean] true when a module function copy differs from its instance method
        def stale_module_function_copy?(method)
          return false unless method.module_function?

          twin = YARD::Registry.at("#{method.namespace.path}#{YARD::CodeObjects::ISEP}#{method.name}")
          return false unless twin.is_a?(YARD::CodeObjects::MethodObject)

          twin.docstring.all != method.docstring.all ||
            twin.tags.map(&:tag_name) != method.tags.map(&:tag_name)
        end

        # Parse Ruby source from a string and register objects under a virtual path.
        # YARD::Parser::SourceParser#parse accepts a StringIO but keeps @file as '(stdin)'
        # unless we set it explicitly before parsing.
        # @param source [String] Ruby source code to parse
        # @param virtual_path [String] filename to assign to registered objects
        # @return [void]
        def parse_source_string(source, virtual_path)
          parser = YARD::Parser::SourceParser.new(:ruby)
          parser.file = virtual_path
          parser.parse(StringIO.new(source))
        end

        # Capture warnings during a block execution
        # @yield Block to execute while capturing warnings
        # @return [Array<String>] captured warnings
        def capture_warnings
          captured = []

          # Store original warn method
          original_warn = YARD::Logger.instance.method(:warn)

          # Override warn to capture warnings
          YARD::Logger.instance.define_singleton_method(:warn) do |*args|
            message = args.first.to_s
            captured << message
            original_warn.call(*args)
          end

          yield

          captured
        ensure
          sc = YARD::Logger.instance.singleton_class
          sc.remove_method(:warn) if sc.public_method_defined?(:warn, false)
        end
      end
    end
  end
end
