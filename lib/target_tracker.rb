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
# The game sends the dropdown only when its list changes, so it still
# names creatures that left the room, or that the character left behind,
# until then (a target kept through a dozen room changes, in a real
# GemStone log). An entry is a target only while the room's last list of
# creatures names it, as Lich's GameObj.targets lists only creatures the
# room names; and the current target only then.
#
# The tracker also keeps what the room tells of each creature: the flags
# of its last <crtrStatus> (+hostile+, +dead+, +stunned+, +sitting+...) and
# its health ({TagHandlers#handle_creature_status}), and the creatures of
# the last room objs component ({RoomAssembler#room_creatures}), which give
# a creature's noun and its whole name ("sleek black kiramon stalker",
# where the dropdown says "kiramon stalker"; the name Lich's GameObj
# gives it, which targetlist.lic showed).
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
#     health: 240 or nil, maxhealth: 240 or nil, current: true,
#     command: 'target #3329869' or nil, engaged: true, false or nil }
#
# +command+ is what a click on the target sends (+target #id+), and
# +engaged+ whether a DragonRealms creature is engaged with the character
# (nil in GemStone, which doesn't say, even for the room's hostiles before
# its first dropdown).
#
# The live targets come first, in the game's order, then the dead
# creatures of the room, in the room's order. As Lich's GameObj.targets,
# the list leaves out a creature's appendages (an arm, a tentacle...) and
# animated objects, which the game lists as targets of their own.
#
# == Without a dropdown (DragonRealms)
#
# DragonRealms sends no target list. Until a dropdown comes (in GemStone,
# at the first change of its list), the targets are the room's hostile
# creatures: each bold creature of the room objs whose <crtrStatus> says
# +hostile+ (DragonRealms sends one for each creature, a town guard or a
# shopkeeper too, on the line after the room objs). A creature that isn't
# +disengaged+ is engaged with the character. There is no current target,
# and a click sends nothing (DragonRealms has no TARGET command).
#
# Without Lich as the Saga client, DragonRealms' room objs have no links,
# so a creature has no id: the states are given to the creatures in the
# order both come, when there are as many of each; otherwise every bold
# creature is listed, as nothing tells the hostile ones.
#
# This class knows nothing of curses or of the tag parser.
#
# @example
#   tracker = TargetTracker.new(event_bus: bus, pending_render: render)
#   tracker.room_creatures(creatures: [{ text: 'a hive thrall', name: 'hive thrall', exist: '3329869', noun: 'thrall' }])
#   tracker.dropdown(content_value: '#3329869')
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

  # The article that starts a creature's name without a link ("a jeol
  # moradu"), which a link leaves out.
  ARTICLE = /\A(?:an?|the|some)\s+/i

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
  # @param render_wanted [#call] tells whether a change shows on screen, i.e.
  #   whether the layout has a targets window. Defaults to always true. The
  #   +:targets_update+ event is emitted either way.
  def initialize(event_bus:, pending_render:, render_wanted: -> { true })
    @event_bus = event_bus
    @pending_render = pending_render
    @render_wanted = render_wanted
    # The ids of the dropdown's creatures, in its order, and whether one
    # came this session (GemStone): without, the room's hostile creatures
    # are the targets (DragonRealms)
    @dropdown = []
    @dropdown_seen = false
    @current_id = nil
    # The last <crtrStatus> of each creature, by id
    @status = {}
    # The creatures of the last room objs component, and the ids of the
    # states that came since it, each once, in the order they came (for
    # creatures without ids)
    @room = []
    @status_order = []
    # The list last sent
    @sent = []
    event_bus.on(:creature_status) { |data| creature_status(**data) }
    event_bus.on(:room_creatures) { |data| room_creatures(**data) }
  end

  # The game sent the combat dialog's target dropdown.
  #
  # The entries' names (+content_text+) aren't read: a target is named as
  # the room names it.
  #
  # @param content_value [String, nil] the entries' values, comma-separated:
  #   +#id+ for a creature
  # @return [void]
  def dropdown(content_value:)
    ids = content_value.to_s.split(',').map { |value| value.strip[CREATURE_VALUE, :id] }
    @current_id = ids.first
    @dropdown = ids.compact
    @dropdown_seen = true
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
    @status_order << exist unless @status_order.include?(exist)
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
    @status_order = []
    return if partial

    kept = creatures.filter_map { |creature| creature[:exist] } + @dropdown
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

  # The list, without appendages and animated objects.
  #
  # @return [Array<Hash>]
  def targets
    (@dropdown_seen ? dropdown_targets : room_targets).reject { |t| appendage?(t) }
  end

  # The live targets of the dropdown, then the room's dead creatures.
  #
  # @return [Array<Hash>]
  def dropdown_targets
    room = @room.select { |creature| creature[:exist] }.to_h { |creature| [creature[:exist], creature] }
    live = @dropdown.filter_map { |id| target(id, room[id][:name], room[id][:noun]) if room.key?(id) }
                    .reject { |t| t[:flags].include?(:dead) }
    shown = live.to_set { |t| t[:id] }
    dead = @room.filter_map do |creature|
      id = creature[:exist]
      next unless id && !shown.include?(id) && @status.dig(id, :flags)&.include?(:dead)

      shown << id
      target(id, creature[:name], creature[:noun])
    end
    live + dead
  end

  # The room's hostile creatures, the live ones first, each in the room's
  # order, with no current target and no command.
  #
  # @return [Array<Hash>]
  def room_targets
    list = room_ids.filter_map do |creature, id|
      flags = id && @status.dig(id, :flags)
      next if flags ? !flags.include?(:hostile) : creature[:exist]

      name = creature[:exist] ? creature[:name] : creature[:name].sub(ARTICLE, '')
      target(id, name, creature[:noun]).merge(command: nil, current: false, engaged: engaged?(id))
    end
    list.partition { |t| !t[:flags].include?(:dead) }.flatten
  end

  # Each room creature with the id of its state: its link's, or, for
  # creatures without links, the states given in the order they came,
  # when there are as many of each.
  #
  # @return [Array<Array(Hash, String)>] +[creature, id or nil]+
  def room_ids
    linked = @room.filter_map { |creature| creature[:exist] }
    bare = @room.reject { |creature| creature[:exist] }
    order = @status_order - linked
    by_order = {}.compare_by_identity
    bare.zip(order).each { |creature, id| by_order[creature] = id } if bare.length == order.length
    @room.map { |creature| [creature, creature[:exist] || by_order[creature]] }
  end

  # Whether a hostile creature is engaged with the character. Only
  # DragonRealms says, by leaving +disengaged+ out; GemStone, which never
  # sends +disengaged+, sends a creature's health instead, so a state with
  # health tells nothing of it (the room's hostiles before GemStone's first
  # dropdown).
  #
  # @param id [String, nil] the creature's id
  # @return [Boolean, nil] whether it is engaged; nil when its state isn't
  #   known or doesn't say
  def engaged?(id)
    status = id && @status[id]
    return nil if status.nil? || status[:health]

    !status[:flags].include?(:disengaged) && !status[:flags].include?(:dead)
  end

  # @param id [String, nil] nil for a creature without an id
  # @param name [String]
  # @param noun [String, nil]
  # @return [Hash]
  def target(id, name, noun)
    status = @status.fetch(id, {})
    { id: id, name: name, noun: noun, flags: status.fetch(:flags, []), health: status[:health],
      maxhealth: status[:maxhealth], current: id == @current_id, command: "target ##{id}", engaged: nil }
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
