# frozen_string_literal: true

require_relative '../presets'
require_relative '../styled_text'

# The creatures the character can fight (see TargetTracker), one per row:
# the work targetlist.lic did, with no script and no borrowed stream.
#
#   [stu] sleek black kiramon stalker 11%
#   chitinous kiramon myrmidon 97%
#   [dea] corpulent kresh ravager
#
# A row is the target's state, as the first three letters of its first
# flag in {STATE_ORDER} (in brackets, as targetlist.lic showed Lich's
# status), its name, and with +show-health+ the share of its health left,
# when the game gives it (GemStone). Live targets are drawn in the
# +monsterbold+ preset, a dead, sleeping or prone one in that state's
# preset (as the room window does), and the current target underlined,
# in the +current-preset+ colors when that preset is defined. With links
# on, a click on a target's name sends its command (GemStone's
# +target #id+; DragonRealms has none). With +show-engagement+, a
# DragonRealms creature engaged with the character is marked +[eng]+.
#
# With +layout='inline'+ the targets are one comma-separated list,
# wrapped to the window, as targetlist.lic sent them. In list mode, a
# list longer than the window ends in a row that counts the targets left
# out; inline, a list longer than the window is cut at its last row, which
# ends in an ellipsis.
#
# The tracker sends the whole list each time it changes ({#apply_targets},
# fed by +:targets_update+ events through {EventBridge}); the targets
# windows are in +WindowManager#targets+, by key.
class TargetsWindow < BaseWindow
  # Resized after the room window (see {BaseWindow.resize_order}).
  #
  # @return [Integer]
  def self.resize_order
    55
  end

  # The key of a targets window in +WindowManager#targets+ when its layout
  # element has no +value+.
  DEFAULT_KEY = 'targets'

  # The flags a row names, the first one set winning: a dead creature is
  # often also prone, a stunned one prone.
  STATE_ORDER = %i[dead stunned sleeping immobile webbed prone sitting kneeling panicked calmed flying].freeze

  # Ends a cut-short inline list.
  ELLIPSIS = [0x2026].pack('U').freeze

  # The flags whose presets color a target's name, as in the room window
  # (see RoomWindow#creature_state_presets), the first one set winning.
  PRESET_STATES = %i[dead sleeping prone].freeze

  # @return [Hash{Symbol => String}] the preset of each of {PRESET_STATES}
  attr_accessor :state_presets

  # @return [String] the preset of a live target's name
  attr_accessor :target_preset

  # @return [String, nil] the preset of the current target's name, drawn
  #   underlined either way
  attr_accessor :current_preset

  # @return [Symbol] +:list+ (a target per row) or +:inline+
  attr_reader :layout_mode

  # @return [Boolean] whether a row shows the target's health
  attr_accessor :show_health

  # @return [Boolean] whether a row marks a target engaged with the
  #   character (DragonRealms) as +[eng]+, when it is in no other state
  attr_accessor :show_engagement

  # @return [SharedState, nil] read for whether links are on
  attr_accessor :shared_state

  # @return [Array<Hash>] the targets shown, as {TargetTracker} sends them
  attr_reader :targets

  # @param args [Array] forwarded to {BaseWindow#initialize}
  def initialize(*args)
    @targets = []
    @rendered_lines = []
    @state_presets = { dead: Presets::CREATURE_DEAD, sleeping: Presets::CREATURE_SLEEPING, prone: Presets::CREATURE_PRONE }
    @target_preset = Presets::MONSTERBOLD
    @current_preset = nil
    @layout_mode = :list
    @show_health = false
    @show_engagement = false
    @shared_state = nil
    super
  end

  # @param mode [String, Symbol, nil] +list+ or +inline+; anything else is +list+
  # @return [void]
  def layout_mode=(mode)
    @layout_mode = mode.to_s == 'inline' ? :inline : :list
  end

  # Show a new list of targets.
  #
  # @param targets [Array<Hash>] as {TargetTracker} sends them
  # @param redraw_now [Boolean] whether to draw the window now
  # @return [void]
  def apply_targets(targets, redraw_now: true)
    @targets = targets
    redraw if redraw_now
  end

  # Draw the window from the targets it holds.
  #
  # @return [void]
  def redraw
    rows = @layout_mode == :inline ? inline_rows : list_rows
    erase
    rows.each_with_index do |row, y|
      setpos(y, 0)
      add_line(row[:text], row[:colors])
    end
    @rendered_lines = rows
    noutrefresh
  end

  # @return [void]
  def repaint
    redraw
  end

  # The +target #id+ command of the target drawn at a window position.
  #
  # @param rel_y [Integer] row relative to the window's top
  # @param rel_x [Integer] column relative to the window's left
  # @return [String, nil]
  def link_cmd_at(rel_y, rel_x)
    return nil if rel_y.negative?

    @rendered_lines[rel_y]&.fetch(:colors)&.each do |run|
      return run[:cmd] if run[:cmd] && rel_x >= run[:start] && rel_x < run[:end]
    end
    nil
  end

  # The state a row names: the first three letters of the first of
  # {STATE_ORDER} the target's flags set.
  #
  # @param flags [Array<Symbol>]
  # @return [String, nil] e.g. "stu"
  def self.state_label(flags)
    STATE_ORDER.find { |state| flags.include?(state) }&.to_s&.slice(0, 3)
  end

  private

  # One row per target; the last row counts the targets left out when they
  # don't all fit.
  #
  # @return [Array<Hash>] +{ text:, colors: }+ per row
  def list_rows
    height = [maxy, 0].max
    shown = @targets.length > height ? @targets.first([height - 1, 0].max) : @targets
    rows = shown.map do |target|
      text, colors = entry(target, 0)
      fit(text, colors)
    end
    rows << { text: "+#{@targets.length - shown.length} more", colors: [] } if shown.length < @targets.length && height.positive?
    rows
  end

  # The targets as one comma-separated list, wrapped to the window; the
  # last row says so when the list doesn't fit.
  #
  # @return [Array<Hash>] +{ text:, colors: }+ per row
  def inline_rows
    text = +''
    colors = []
    @targets.each_with_index do |target, index|
      text << ', ' unless index.zero?
      entry_text, entry_colors = entry(target, text.length)
      text << entry_text
      colors.concat(entry_colors)
    end
    rows = StyledText.new(text, colors).wrap([maxx, 1].max, indent: false).filter_map do |row|
      line = row.text.rstrip
      { text: line, colors: row.runs } unless line.empty?
    end
    return rows if rows.length <= maxy

    rows.first([maxy, 0].max).tap { |kept| kept[-1] = { text: "#{kept[-1][:text][0, [maxx - 1, 0].max]}#{ELLIPSIS}", colors: kept[-1][:colors] } if kept.any? }
  end

  # A target's text and colors, its name starting +offset+ columns in.
  #
  # @param target [Hash]
  # @param offset [Integer] where the entry starts in the row
  # @return [Array(String, Array<Hash>)]
  def entry(target, offset)
    state = self.class.state_label(target[:flags]) || ('eng' if @show_engagement && target[:engaged])
    prefix = state ? "[#{state}] " : ''
    start = offset + prefix.length
    name = target[:name].to_s
    colors = name_colors(target, start, start + name.length)
    [prefix + name + health_suffix(target), colors]
  end

  # @param target [Hash]
  # @return [String] " 11%", or "" when not shown or not known
  def health_suffix(target)
    return '' unless @show_health && target[:health] && target[:maxhealth]&.positive?

    " #{(target[:health].clamp(0, target[:maxhealth]) * 100 / target[:maxhealth])}%"
  end

  # The colors of a target's name: its state's preset, or the target
  # preset; underlined, and in the current preset, for the current target;
  # with the +target+ command when links are on.
  #
  # @param target [Hash]
  # @param start [Integer]
  # @param finish [Integer]
  # @return [Array<Hash>]
  def name_colors(target, start, finish)
    return [] if finish <= start

    state = PRESET_STATES.find { |flag| target[:flags].include?(flag) && Presets.colors(@state_presets[flag]) }
    colors = Presets.colors(state ? @state_presets[state] : @target_preset) || { fg: nil, bg: nil }
    if target[:current]
      colors = Presets.colors(@current_preset) || colors if @current_preset
      colors = colors.merge(ul: 'true')
    end
    run = { start: start, end: finish, **colors }
    run[:cmd] = target[:command] if links_enabled && target[:command]
    [run]
  end

  # @return [Boolean] whether links are on (see SharedState#blue_links)
  def links_enabled
    @shared_state&.blue_links || false
  end

  # Cut a row to the window's width.
  #
  # @param text [String]
  # @param colors [Array<Hash>]
  # @return [Hash] +{ text:, colors: }+
  def fit(text, colors)
    width = [maxx, 0].max
    return { text: text, colors: colors } if text.length <= width

    cut = colors.filter_map { |run| run.merge(end: [run[:end], width].min) if run[:start] < width }
    { text: text[0, width], colors: cut }
  end
end

# Builds a targets window from a layout element:
#
#   <window class='targets' top='0' left='0' height='6' width='40' value='targets'
#           layout='list' show-health='y' current-preset='targetCurrent'/>
#
# - +value+: the key of the window in +WindowManager#targets+ (default
#   "targets"); a window of the previous layout with the same key is kept,
#   with its targets.
# - +layout+: +list+ (a target per row, the default) or +inline+ (one
#   comma-separated list, wrapped).
# - +show-health+: +y+ to show the share of each target's health left
#   (GemStone sends it).
# - +show-engagement+: +y+ to mark a target engaged with the character as
#   +[eng]+ when it is in no other state (DragonRealms says which are).
# - +creatures-preset+, +dead-preset+, +sleeping-preset+, +prone-preset+:
#   the presets of a live target's name and of a target in each state, as
#   the room window's (defaults: monsterbold, creatureDead, creatureSleeping,
#   creatureProne).
# - +current-preset+: the colors of the current target's name, which is
#   underlined either way (default: the target's own colors).
BaseWindow.register_type('targets') do |height, width, top, left, element, wm|
  key = element.attributes['value'] || TargetsWindow::DEFAULT_KEY
  window = wm.claim_window(:targets, key, TargetsWindow)
  fresh = window.nil?
  window ||= TargetsWindow.new(height, width, top, left)
  window.scrollok(false)
  preset = ->(name) { element.attributes[name] && Streams.from_settings(element.attributes[name]) }
  window.target_preset = preset.call('creatures-preset') || Presets::MONSTERBOLD
  window.state_presets = {
    dead: preset.call('dead-preset') || Presets::CREATURE_DEAD,
    sleeping: preset.call('sleeping-preset') || Presets::CREATURE_SLEEPING,
    prone: preset.call('prone-preset') || Presets::CREATURE_PRONE
  }
  window.current_preset = preset.call('current-preset')
  window.layout_mode = element.attributes['layout']
  window.show_health = BaseWindow.parse_flag_attr(element, 'show-health')
  window.show_engagement = BaseWindow.parse_flag_attr(element, 'show-engagement')
  window.shared_state = wm.shared_state
  # A window built from scratch starts with the list last sent (see
  # WindowManager#last_targets); a kept one has its own.
  window.apply_targets(wm.last_targets, redraw_now: false) if fresh
  wm.targets[key] = window
  window.redraw
  window
end
