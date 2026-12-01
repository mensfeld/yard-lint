# frozen_string_literal: true

# Types with '|' (union), '&' (intersection) and '[...]' (group), valid since YARD 0.9.46
class PipeInType
  # Finds a node
  # @return [String | nil] the node
  def find = nil

  # Fetches a value
  # @param key [Symbol|String] the key
  # @return [Object] the value
  def fetch(key) = key

  # Formats a rate
  # @return [Rate%|nil] the rate
  def rate = nil

  # Joins two parts
  # @param part [String |
  #   nil] the part
  # @return [void]
  def join(part) = part

  # Splits a list
  # @param list [Array<String,
  #   Integer] the list
  # @return [void]
  def split(list) = list

  # Builds a keyword
  # @param foo: [strng] the foo
  # @return [void]
  def kw(foo:) = foo

  # Picks a part
  # @param a|b [strng] the part
  # @return [void]
  def pick(part) = part

  # Finds a misspelled node
  # @return [strng | nil] the node
  def misspelled = nil

  # Compares a value
  # @param value [Comparable & Enumerable] the value
  # @return [void]
  def compare(value) = value

  # Groups a union
  # @param value [[String | Symbol] & Comparable] the value
  # @return [void]
  def group(value) = value
end
