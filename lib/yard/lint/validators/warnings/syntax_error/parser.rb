# frozen_string_literal: true

module Yard
  module Lint
    module Validators
      module Warnings
        module SyntaxError
          # Parser for SyntaxError warnings.
          #
          # YARD reports a file it cannot use as a single warning line, in one
          # of two forms:
          #   `Syntax error in <file>:(LINE,COL): <description>`
          #   `Cannot parse <file>: <description>`
          # (sibling lines naming the exception and a stack trace are also
          # emitted, but the `general` pattern matches only the first so each
          # failure yields exactly one offense).
          class Parser < ::Yard::Lint::Parsers::OneLineBase
            # Set of regexps for detecting warnings reported by YARD stats.
            # Each form quotes the path with its own terminator - a backtick
            # before the line and column of the syntax form, an apostrophe in
            # the cannot-parse form - so `message` and `location` hold one
            # pattern per form, each paired with that form's terminator. One
            # pattern over both forms would cut a path at the first delimiter
            # of either kind. The syntax form's line and column marker is what
            # makes its path unambiguous; the cannot-parse message says nothing
            # past its apostrophe, so a path holding `':` there stays ambiguous
            # and is read up to the first one.
            self.regexps = {
              general: /^\[warn\]: (?:Syntax error in |Cannot parse )/,
              message: [
                /Syntax error in `.+?`:\(\d+,\d+\):\s*(.+)$/,
                /Cannot parse `.+?':\s*(.+)$/
              ].freeze,
              location: [
                /Syntax error in `(.+?)`:\(\d+,\d+\):/,
                /Cannot parse `(.+?)':/
              ].freeze,
              line: /:\((\d+),\d+\):/
            }.freeze

            # YARD gives no line number for a file it cannot read, and editors
            # need a 1-based line to jump to, so such offenses point at line 1.
            # @param yard_stats [String] raw yard stats results string
            # @return [Array<Hash>] array with all warnings informations from yard stats analysis
            def call(yard_stats)
              super.each { |offense| offense[:line] = 1 if offense[:line].zero? }
            end

            # Extracts one detail from a warning line. `message` and `location`
            # hold one pattern per message form: the first pattern that matches
            # the line supplies the captures, so OneLineBase still reads `.last`
            # of them.
            # @param string [String] the warning line to read one detail from
            # @param regexp_name [Symbol] the detail to extract: :general, :line,
            #   or one of the two details held per message form
            # @return [Array<String>] the captures of the pattern that matched the
            #   line, or an empty array when none of that detail's patterns did
            def match(string, regexp_name)
              patterns = self.class.regexps[regexp_name]
              return super unless patterns.is_a?(Array)

              pattern = patterns.find { |candidate| candidate.match?(string) }
              pattern ? string.match(pattern).captures : []
            end
          end
        end
      end
    end
  end
end
