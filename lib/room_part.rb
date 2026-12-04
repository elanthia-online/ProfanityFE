# frozen_string_literal: true

RoomPart = Data.define(:text, :links, :creatures)

# One part of a room as the room window shows it (its description,
# objects, players or exits): the text, the links in it and the creatures
# it names.
#
# A part is built from a chunk of parsed game text and the room marks the
# tag parser recorded for it (see SpanTracker::ROOM_MARKS), whichever way
# the room arrived: a room component's text, an inline room line, or a
# line Lich adds. The marks are where the game's links and bold text are,
# so a creature is the text of a bold span, whatever color bold is drawn
# in, and nested links are paired as they nest.
#
# @example
#   marks = [{ start: 13, mark: :bold, end: 18 }, { start: 23, mark: :link, cmd: 'look box', end: 28 }]
#   part = RoomPart.from_chunk('You also see a rat and a box.', marks)
#   part.creatures #=> ["a rat"]
#   part.links     #=> [{ start: 23, end: 28, cmd: "look box" }]
#
# @!attribute [r] text
#   @return [String] the part's text, surrounding whitespace removed
# @!attribute [r] links
#   @return [Array<Hash>] `{start:, end:, cmd:}` for each link with a
#     command, and +exist+, the game's id of what it links to, and
#     +noun+, its noun, when the link names them; positions in {#text}, in
#     the order the links closed
# @!attribute [r] creatures
#   @return [Array<String>] the text of each bold span, stripped: each
#     once, in the order the spans closed, empty ones left out
class RoomPart
  # Build a part from the text after +from+ in a chunk of parsed text.
  #
  # The part's text is that text with surrounding whitespace removed; the
  # marks that start at or after +from+ are moved to match it, and cut to
  # it where they cover some of the removed whitespace.
  #
  # @param text [String] the chunk: game text, tags removed and entities
  #   decoded
  # @param marks [Array<Hash>] the room marks for +text+
  # @param from [Integer] where the part starts in +text+ (a description
  #   that starts in the middle of the chunk)
  # @return [RoomPart]
  def self.from_chunk(text, marks, from: 0)
    tail = text[from..] || ''
    body = tail.strip
    shift = from + tail.length - tail.lstrip.length
    marks = marks.select { |mark| mark[:start] >= from }
                 .map { |mark| within(mark, shift, body.length) }
    links = marks.select { |mark| mark[:mark] == :link && mark[:cmd] }
                 .map { |mark| { start: mark[:start], end: mark[:end], cmd: mark[:cmd], exist: mark[:exist], noun: mark[:noun] }.compact }
    creatures = marks.select { |mark| mark[:mark] == :bold }
                     .map { |mark| body[mark[:start]...mark[:end]].strip }
                     .reject(&:empty?)
                     .uniq
    new(text: body, links: links, creatures: creatures)
  end

  # The creatures a chunk of room objects names: each bold span, with the
  # game's id and noun of the link inside it when it has one (GemStone
  # always; DragonRealms when Lich identifies as the Saga client). The
  # room window colors creatures by their names ({#creatures}); a target
  # list needs each one, even two of one name.
  #
  # @param text [String] the chunk: game text, tags removed and entities decoded
  # @param marks [Array<Hash>] the room marks for +text+
  # @return [Array<Hash>] +{ text:, name:, exist:, noun: }+ for each bold
  #   span, in the order the spans closed: +text+ is the span's text
  #   ("a jeol moradu"), +name+ the link's ("jeol moradu", or +text+ without
  #   a link), +exist+ and +noun+ nil without a link. Bold spans nested
  #   in one another (+<b><pushBold/>+) count once, as the outermost;
  #   empty ones are left out.
  # @example
  #   marks = [{ start: 13, mark: :bold, end: 18 }, { start: 15, mark: :link, exist: '7', noun: 'rat', cmd: 'look #7', end: 18 }]
  #   RoomPart.creature_refs('You also see a rat.', marks)
  #   #=> [{ text: "a rat", name: "rat", exist: "7", noun: "rat" }]
  def self.creature_refs(text, marks)
    links = marks.select { |mark| mark[:mark] == :link && mark[:exist] }
    bolds = marks.select { |mark| mark[:mark] == :bold }
    # GemStone wraps a creature in <b> and <pushBold/> both, a space apart
    outer = bolds.reject { |bold| bolds.any? { |other| encloses?(other, bold) } }
    outer.uniq { |mark| [mark[:start], mark[:end]] }.filter_map do |bold|
      span = text[bold[:start]...bold[:end]].to_s.strip
      next if span.empty?

      link = links.find { |l| l[:start] >= bold[:start] && l[:end] <= bold[:end] }
      name = link ? text[link[:start]...link[:end]].strip : span
      { text: span, name: name, exist: link&.dig(:exist), noun: link&.dig(:noun) }
    end
  end

  # Whether mark +outer+ covers mark +inner+ and more.
  #
  # @param outer [Hash] a room mark
  # @param inner [Hash] a room mark
  # @return [Boolean]
  def self.encloses?(outer, inner)
    outer[:start] <= inner[:start] && inner[:end] <= outer[:end] && outer[:end] - outer[:start] > inner[:end] - inner[:start]
  end
  private_class_method :encloses?

  # A mark moved back by +shift+ and cut to the part's text.
  #
  # @param mark [Hash] a room mark
  # @param shift [Integer] where the part's text starts in the chunk
  # @param length [Integer] the length of the part's text
  # @return [Hash] the moved mark
  def self.within(mark, shift, length)
    mark.merge(start: (mark[:start] - shift).clamp(0, length), end: (mark[:end] - shift).clamp(0, length))
  end
  private_class_method :within
end
