# frozen_string_literal: true

module Yard
  module Lint
    module Validators
      module Tags
        # InvalidTypes validator
        #
        # Detects invalid or malformed type annotations in YARD tags. This validator
        # checks that type specifications follow YARD's type syntax rules and that
        # type names are valid. This validator is enabled by default.
        #
        # @example Bad - Unknown type names
        #   # @param name [Strng | Integr] the name (misspelled types)
        #   # @return [Array<Strng>] misspelled nested type
        #   def process(name)
        #   end
        #
        # @example Good - Valid type names
        #   # @param name [String | Integer] the name (union, also written as String, Integer)
        #   # @return [Array<String>] valid nested type
        #   def process(name)
        #   end
        #
        # ## Configuration
        #
        # To disable this validator:
        #
        #     Tags/InvalidTypes:
        #       Enabled: false
        module InvalidTypes
        end
      end
    end
  end
end
