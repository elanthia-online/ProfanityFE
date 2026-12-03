# frozen_string_literal: true

# The creatures the character can fight, as a target list shows them: the
# work targetlist.lic did from Lich's GameObj, done from the game's own
# feed.
#
# GemStone sends its target list as the combat dialog's dropdown, again
# each time the list changes:
#
#   <dialogData id='combat'><dropDownBox id='dDBTarget' value="hive thrall"
#     content_text="hive thrall,kiramon myrmidon" content_value="#3329869,#3330001" .../></dialogData>
#
# Each entry is a name and the creature's id; one without an id (+none+ /
# +target help+, first when nothing is targeted) is no creature. The
# current target is the first entry, when it is a creature (as Lich reads
# it). A dead creature leaves the list, but is still in the room, and is
# still shown, as targetlist.lic shows it.
#
# The tracker also keeps what the room tells of each creature: the flags
# of its last <crtrStatus> (+hostile+, +dead+, +stunned+, +sitting+...) and
# its health ({TagHandlers#handle_creature_status}), and the creatures of
# the last room objs component ({RoomAssembler#room_creatures}), which give
# a creature's noun and its whole name ("sleek black kiramon stalker",
# where the dropdown says "kiramon stalker"; the name Lich's GameObj
# gives it, which targetlist.lic showed). A creature the room doesn't name
# (one hidden) keeps the dropdown's name.
#
# The pieces of a change come on more than one line (GemStone sends a
# creature's state inside the room objs, the dropdown after it), so the
# list is built once, at the prompt that ends them ({#settle}), and sent
# only when it changed:
#
#   event_bus.emit(:targets_update, targets: [...])
#
# each target a Hash:
#
#   { id: '3329869', name: 'hive thrall', noun: 'thrall' or nil, flags: [:hostile],
#     health: 240 or nil, maxhealth: 240 or nil, current: true }
#
# The live targets come first, in the game's order, then the dead
# creatures of the room, in the room's order. As Lich's GameObj.targets,
# the list leaves out a creature's appendages (an arm, a tentacle...) and
# animated objects, which the game lists as targets of their own.
#
# This class knows nothing of curses or of the tag parser.
#
# @example
#   tracker = TargetTracker.new(event_bus: bus, pending_render: render)
#   tracker.dropdown(content_text: 'hive thrall', content_value: '#3329869')
#   tracker.settle # emits :targets_update
class TargetTracker
  # The id of the combat dialog's dropdown that holds the targets.
  DROPDOWN_ID = 'dDBTarget'

  # A dropdown entry's value that names a creature: +#+ and its id.
  CREATURE_VALUE = /\A#(?<id>-?\d+)\z/

  # The nouns of a creature's appendages, which the game lists as targets
  # of their own (lich-5 GameObj.targets).
  APPENDAGE_NOUN = /\A(?:arm|appendage|claw|limb|pincer|tentacle)s?\z|\A(?:palpus|palpi)\z/i

  # The named creatures with an appendage's noun that are whole creatures.
  WHOLE_APPENDAGE = /(?:amaranthine|ghostly|grizzled|ancient) kraken tentacle/i

  # Animated objects (an animated sword), which the game lists as targets
  # (lich-5 GameObj.targets).
  ANIMATED = /\Aanimated\b/i

  # The creature named as an animated object.
  ANIMATED_CREATURE = /\Aanimated slush/i

  # @param event_bus [EventBus] receives the +:targets_update+ events, and
  #   sends the +:creature_status+ and +:room_creatures+ ones the tracker
  #   follows
  # @param pending_render [PendingRender] asked for a screen update when the
  #   list changes, when +render_wanted+ says there is a window to show it in
  # @param unescape [#call] decodes the XML entities of the dropdown's names
  # @param render_wanted [#call] tells whether a change shows on screen, i.e.
  #   whether the layout has a targets window. Defaults to always true. The
  #   +:targets_update+ event is emitted either way.
  def initialize(event_bus:, pending_render:, unescape: nil, render_wanted: -> { true })
    @event_bus = event_bus
    @pending_render = pending_render
    @unescape = unescape || :itself.to_proc
    @render_wanted = render_wanted
    # The dropdown's creatures, [id, name] in its order
    @dropdown = []
    @current_id = nil
    # The last <crtrStatus> of each creature, by id
    @status = {}
    # The creatures of the last room objs component
    @room = []
    # The list last sent
    @sent = []
    event_bus.on(:creature_status) { |data| creature_status(**data) }
    event_bus.on(:room_creatures) { |data| room_creatures(**data) }
  end

  # The game sent the combat dialog's target dropdown.
  #
  # @param content_text [String, nil] the entries' names, comma-separated
  # @param content_value [String, nil] the entries' values, comma-separated,
  #   in the same order: +#id+ for a creature
  # @return [void]
  def dropdown(content_text:, content_value:)
    names = @unescape.call(content_text.to_s).split(',')
    entries = content_value.to_s.split(',').each_with_index.map do |value, index|
      [value.strip[CREATURE_VALUE, :id], names[index].to_s.strip]
    end
    @current_id = entries.first&.first
    @dropdown = entries.select(&:first)
  end

  # A creature's state (see TagHandlers#handle_creature_status).
  #
  # @param exist [String] the creature's id
  # @param flags [Array<Symbol>] the flags set
  # @param health [Integer, nil]
  # @param maxhealth [Integer, nil]
  # @return [void]
  def creature_status(exist:, flags:, health: nil, maxhealth: nil)
    @status[exist] = { flags: flags, health: health, maxhealth: maxhealth }
  end

  # The creatures of a room objs component (see RoomAssembler#room_creatures).
  # The states of creatures no longer in the room or the dropdown are
  # dropped; the room's own come with the component (GemStone) or after
  # it (DragonRealms).
  #
  # @param creatures [Array<Hash>] +{ text:, name:, exist:, noun: }+
  # @param partial [Boolean] whether the game cut the list short
  # @return [void]
  def room_creatures(creatures:, partial: false)
    @room = creatures
    return if partial

    kept = creatures.filter_map { |creature| creature[:exist] } + @dropdown.map(&:first)
    @status = @status.slice(*kept)
  end

  # Build the list and send it when it changed. The tag parser calls this at
  # each prompt.
  #
  # @return [void]
  def settle
    list = targets
    return if list == @sent

    @sent = list
    @event_bus.emit(:targets_update, targets: list.map(&:dup))
    @pending_render.request_update if @render_wanted.call
  end

  private

  # The list: the live targets of the dropdown, then the room's dead
  # creatures, without appendages and animated objects.
  #
  # @return [Array<Hash>]
  def targets
    room = @room.select { |creature| creature[:exist] }.to_h { |creature| [creature[:exist], creature] }
    live = @dropdown.map { |id, name| target(id, room.dig(id, :name) || name, room.dig(id, :noun)) }
                    .reject { |t| t[:flags].include?(:dead) }
    shown = live.to_set { |t| t[:id] }
    dead = @room.filter_map do |creature|
      id = creature[:exist]
      next unless id && !shown.include?(id) && @status.dig(id, :flags)&.include?(:dead)

      shown << id
      target(id, creature[:name], creature[:noun])
    end
    (live + dead).reject { |t| appendage?(t) }
  end

  # @param id [String]
  # @param name [String]
  # @param noun [String, nil]
  # @return [Hash]
  def target(id, name, noun)
    status = @status.fetch(id, {})
    { id: id, name: name, noun: noun, flags: status.fetch(:flags, []), health: status[:health],
      maxhealth: status[:maxhealth], current: id == @current_id }
  end

  # Whether a target is a creature's appendage or an animated object. The
  # noun is the name's last word when the room gave none.
  #
  # @param target [Hash]
  # @return [Boolean]
  def appendage?(target)
    name = target[:name]
    noun = target[:noun] || name.split.last.to_s
    (APPENDAGE_NOUN.match?(noun) && !WHOLE_APPENDAGE.match?(name)) ||
      (ANIMATED.match?(name) && !ANIMATED_CREATURE.match?(name))
  end
end
