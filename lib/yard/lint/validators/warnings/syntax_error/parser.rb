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
            # OneLineBase reads ``.last`` of the captures, so each regexp keeps a
            # single capture group and the two-form alternation stays outside it.
            self.regexps = {
              general: /^\[warn\]: (?:Syntax error in |Cannot parse )/,
              message: /(?:`:\(\d+,\d+\)|'):\s*(.+)$/,
              location: /(?:Syntax error in |Cannot parse )`(.+?)(?:`|'):/,
              line: /:\((\d+),\d+\):/
            }.freeze

            # YARD gives no line number for a file it cannot read, and editors
            # need a 1-based line to jump to, so such offenses point at line 1.
            # @param yard_stats [String] raw yard stats results string
            # @return [Array<Hash>] array with all warnings informations from yard stats analysis
            def call(yard_stats)
              super.each { |offense| offense[:line] = 1 if offense[:line].zero? }
            end
          end
        end
      end
    end
  end
end
