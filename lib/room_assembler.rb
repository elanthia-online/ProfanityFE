# frozen_string_literal: true

require_relative 'streams'
require_relative 'room_title'
require_relative 'room_part'
require_relative 'games'

# Assembles the room window's data (title, description, objects, players,
# exits) from the two ways the game sends it, and updates the room players
# indicator.
#
# - The component path: text inside a room component stream (+room objs+,
#   +room exits+, ...), with the links and creatures the tag parser's room
#   marks show (see RoomPart), is emitted as it arrives.
# - The inline path: roomName/roomDesc styled text (captured between
#   {#start_capture} and {#end_capture}, which the tag parser calls) and
#   "You also see" / "Also here:" / "Obvious exits:" lines on main, with
#   the links and creatures their room marks show, are staged, and
#   committed as one batch when the exits arrive. DragonRealms' <room>
#   block (the whole room on one line, when Lich identifies as the Saga
#   client) takes this path too: the tag parser hands off each of its
#   parts as a line of its own, and captures its name and description as
#   it does the roomName style and the roomDesc preset (see
#   TagHandlers#handle_room_part_open).
#
# Component data owns the room it described. A burst runs from a room
# subtitle ({#subtitle}) or a prompt ({#prompt_seen}) to the next prompt,
# whose burst ends when its line does ({#end_line}); the inline commit
# doesn't send again a field a component (or the subtitle, for the title)
# delivered in the burst, and fills the rest, except that a view without a
# roomDesc clears the description (see #commit_view).
#
# UI updates are emitted on the event bus. Every room part this class sends
# to the room window also asks for the window to be rendered at the next
# flush (see {PendingRender#request_room_render}), so a burst of room parts
# is drawn once; for the subtitle the tag parser asks (a room streamWindow)
# or doesn't (a room stream's opening tag, which shows with the next
# render; see TagHandlers#handle_stream_open). The inline commit's clearing
# of Lich's lines asks only when some are shown, so a commit that sends
# nothing new doesn't draw the window again. The window manager is only
# asked whether the layout has a RoomWindow (see #room_window?).
#
# An inline view of another room (DR's Locate shows one on main, as a LOOK
# would) is not the player's room: it is handed back as remote text (see
# #process_room_data), and changes neither the room window nor the
# terminal title.
class RoomAssembler
  # The part a room field shows when nothing was staged for it: no text.
  EMPTY_PART = RoomPart.new(text: '', links: [], creatures: []).freeze

  # The inline line that ends a view: "Obvious paths:" or "Obvious exits:".
  EXITS_LINE = /^Obvious (?:paths|exits):/

  # The room's objects line, as it starts a line.
  OBJECTS_LINE = /\A\s*You also see\b/

  # The room's objects line in a room view, which may follow the
  # description on its line.
  OBJECTS_IN_VIEW = /(?:\A|\s)You also see\b/

  # A title suffix that is the game's room id (DR's showroomid, GemStone's
  # ShowRoomID; GemStone's death room's is negative): +" (230008)"+.
  ROOM_ID_SUFFIX = /\A \((?<id>-?\d+)\)\z/

  # A player's name in "Also here:" text without links: a capitalized word
  # that ends the player's entry. What follows a name is the end of the
  # list, the next entry (+", "+ or +" and "+), a status in parentheses or
  # a post string (+" who "+, +" whose "+, or the bare verb of
  # +"Stelling is surrounded by swirling flames"+). Titles come before the
  # name and post strings after it, and both are free text with their own
  # commas and +" and "+ ("who is coated in grime and surrounded by a
  # swirling cloud of filth", "whose form is ablaze"), so the list can't be
  # split on its separators first. A capitalized word in a post string
  # just before a separator would read as a name; none of the 854,341
  # distinct DragonRealms players lists since 2026-11-12 has one.
  PLAYER_NAME = /(?<![\w'-])[A-Z][A-Za-z'-]*(?=\.?\s*\z|,| and | who | whose | \(| (?:is|has|appears|glows) )/

  # A player's link in a players list: there, a link with a negative game
  # id is a player, in both games. Elsewhere scenery and exits can have
  # negative ids too (DragonRealms' rich stream, GemStone).
  PLAYER_EXIST = /\A-\d/

  # What styled text is being captured for the room: +:title+ (roomName),
  # +:desc+ (roomDesc) or nil. See {#start_capture}: the next text
  # {#process_room_data} sees is captured and ends the capture.
  #
  # @return [Symbol, nil]
  attr_reader :capture_mode

  # Whether the inline lines being read are a view of another room (DR's
  # Locate), from its roomName to its exits line (see #remote_title?). The
  # roomName comes first, so a description in the view comes after this
  # turned true.
  #
  # @return [Boolean]
  def remote_view?
    @remote_view
  end

  # @param window_mgr [WindowManager] asked whether the layout has a RoomWindow
  # @param event_bus [EventBus] receives the room and indicator events
  # @param pending_render [PendingRender] asked for flushes and room renders
  # @param shared_state [SharedState] its +room_title+ is set from roomName
  #   text and room title component text; its +blue_links+ says whether the
  #   room players indicator shows link colors
  # @param game_rules [Games::Rules] asked whether a room objs component was
  #   cut short (see Games::Rules#room_list_cut_short?); both games' when
  #   the game isn't known
  def initialize(window_mgr:, event_bus:, pending_render:, shared_state:, game_rules: Games::BOTH_GAMES)
    @wm = window_mgr
    @event_bus = event_bus
    @pending_render = pending_render
    @state = shared_state
    @game_rules = game_rules

    @capture_mode = nil
    # Where the description being captured starts in the text handed off
    # (see #start_capture)
    @capture_at = 0
    # The inline view being read, committed when its exits arrive (see
    # #commit_view): field => the title row's text (+:title+) or a
    # RoomPart (+:desc+, +:objects+, +:players+, +:exits+). Only the inline
    # lines write it; the first description and players line stay, the
    # last of the other lines wins.
    @view = {}
    # The fields the components (and the subtitle, for the title) delivered
    # in this burst, which the inline commit doesn't send again (see
    # #commit_view): field => the title row's text or the part
    @delivered = {}
    # After a prompt on the line being parsed: the fields delivered since
    # that prompt, which are all the next burst keeps when the line ends
    # (see #prompt_seen); nil otherwise
    @next_burst = nil
    # Whether Lich's lines (Room Exits, Room Number, StringProcs) are in the
    # room window, for the inline commit, which clears them
    @lich_lines_shown = false
    # Whether the room window shows a room objs list the game cut short,
    # which the inline commit leaves shown when its view has no "You also
    # see" line; until a whole list, the room exits component or the commit
    @cut_objects_shown = false
    # The title row's text last sent to the room window (see #emit), for
    # the inline commit's title rule (see #commit_title) and for
    # #subtitle's new-room test; nil before any
    @title_row = nil
    # The text of the last room subtitle (see #subtitle); nil before any
    @subtitle_row = nil
    # The room name of the last room subtitle, for #remote_title?; nil
    # before any, and after one with an empty name
    @subtitle_name = nil
    # The name of the first view read before any nav tag or subtitle, the
    # player's room until the first move (see #look_room); nil before
    @look_room_name = nil
    # The name of the last roomName taken as the player's room, for
    # #look_room; nil before any
    @view_room_name = nil
    # The room id of the last <nav rm='NNN'/> (see #nav); nil before any,
    # and after a <nav/> without one
    @nav_room = nil
    # Whether the game has sent a nav tag (see #nav), and whether it has
    # in this burst, for #remote_title?
    @nav_seen = false
    @nav_in_burst = false
    # Whether the inline lines being read are a view of another room, from
    # its roomName to its exits line (see #remote_title?)
    @remote_view = false
    # The state each creature's last <crtrStatus> set, by the game's id of
    # the creature (see #creature_status); kept for the creatures the
    # objects shown link to
    @creature_states = {}
    # The ids the objects shown link to (see #emit)
    @shown_ids = []
    # Whether a whole room objs list came since the last new room (see
    # #room_creatures): until one does, the room's inline objects line
    # names the room's creatures
    @creatures_listed = false
    # Whether a room view's roomName was read and its objects line hasn't
    # come yet, before its exits line or a prompt (see #process_room_data)
    @room_view_open = false
  end

  # The game sent a creature's state (see TagHandlers#handle_creature_status):
  # the room window shows it when the objects it shows link to the
  # creature, and is drawn again when the state of such a creature
  # changes. Without a RoomWindow (a layout without one, loaded by
  # +.layout+) only the states already kept follow, so they are still
  # right when a layout with one is loaded again; no new one is kept, as
  # only an objects update to the room window prunes the states kept.
  #
  # @param exist [String] the game's id of the creature
  # @param state [Symbol, nil] +:dead+, +:sleeping+, +:prone+ or nil
  # @return [void]
  def creature_status(exist, state)
    return if @creature_states.key?(exist) && @creature_states[exist] == state
    return unless room_window? || @creature_states.key?(exist)

    @creature_states[exist] = state
    return unless room_window? && @shown_ids.include?(exist)

    @event_bus.emit(:room_creature_states, states: shown_states)
    @pending_render.request_room_render
    @pending_render.request_update
  end

  # The game named the room the player is in: <nav rm='NNN'/>. Both games
  # send it before the room subtitle and components of every room change
  # (DR with +rm+ left out for a room without an id, such as The Heavens);
  # a LOOK, or DR's Locate, sends none. Its id is the one the roomName
  # shows with the game's room ids on (see #remote_title?).
  #
  # A nav that names another room than the last one, or none (a room
  # without an id), is a new room for the creatures (see #new_room_creatures),
  # even when the subtitle doesn't change (two rooms of one name with DR's
  # room ids off). GemStone also sends a nav again for the room the player
  # is in, often with no room objs before the prompt, so that one changes
  # nothing.
  #
  # @param room_id [String, nil] the tag's +rm+ value; nil when it has none
  # @return [void]
  def nav(room_id)
    new_room_creatures if room_id.nil? || room_id != @nav_room
    @nav_room = room_id
    @nav_seen = true
    @nav_in_burst = true
  end

  # A prompt arrived: it ends the burst when its line ends (see
  # #end_line), so the fields the components delivered are no longer
  # owned from then on (see #commit_view). The prompt tag comes before the
  # line's last text is handed off, so the text on the prompt's line (an
  # exits line's among it) is still read in the burst the prompt ends.
  # What the components deliver after the prompt starts the next burst.
  # What the inline lines staged stays.
  #
  # @return [void]
  def prompt_seen
    @next_burst = {}
    @room_view_open = false
  end

  # A server line has been parsed and its text handed off: if a prompt was
  # on it, its burst ends, and only the fields delivered after the prompt
  # stay owned (see #prompt_seen). So does a view of another room that
  # never sent its exits line.
  #
  # @return [void]
  def end_line
    if @next_burst
      @remote_view = false
      @nav_in_burst = false
    end
    @delivered = @next_burst if @next_burst
    @next_burst = nil
  end

  # A room subtitle (a room streamWindow, or a room stream's opening tag,
  # with a subtitle) starts a burst, and delivers the title: show +text+ as
  # the room window's title row. The inline commit then sends the title row
  # again only when its roomName text differs (Lich's room ids).
  #
  # A subtitle that names a new room also clears the exits and objects, so
  # a burst that delivers neither (no room exits or objs component, no
  # inline view) doesn't show the last room's under the new title; the
  # burst's components and inline view fill them as usual. The room is new
  # when +text+ differs both from the last subtitle and from the title row
  # shown: a subtitle re-sent for the room shown clears nothing, when the
  # row shows Lich's form of the roomName (its room id in the name) or a
  # LOOK's roomName before any subtitle too (in either game: GemStone's
  # subtitle and roomName give one text for a room, its room id included;
  # see RoomTitle). An empty name is no title
  # (see TagHandlers#handle_stream_window), so it names no new room.
  # Adjacent rooms of the same name look alike without room ids (DR's
  # showroomid off), and so does a return to the last subtitle's room
  # after a move that sent no subtitle.
  #
  # @param text [String] the title row's text (see {RoomWindow#update_title});
  #   empty for an empty name, which hides the row
  # @return [void]
  def subtitle(text)
    new_room = !text.empty? && text != @subtitle_row && text != @title_row
    @subtitle_row = text
    @subtitle_name = RoomTitle.parse(text)&.name
    @remote_view = false
    @delivered = { title: text }
    @next_burst = { title: text } if @next_burst
    emit(:title, text, render: false)
    return unless new_room

    # Drawn with the title, asking for no render of their own
    emit(:objects, EMPTY_PART, render: false)
    emit(:exits, EMPTY_PART, render: false)
    new_room_creatures
  end

  # Start capturing styled text for the room: +:title+ when a roomName
  # style opens, +:desc+ when a roomDesc style or preset opens. The next
  # text {#process_room_data} sees is taken as the room title or
  # description if it is on main; on another stream it only ends the
  # capture.
  #
  # The title also names the room in the terminal title, so it is captured
  # without a room window; the description only with one. Yields before the
  # capture starts, and only if it starts, so the caller can first flush
  # the text before the tag (a roomDesc preset does; a style doesn't, so
  # the main window shows that text with the description, and it says where
  # the description starts instead).
  #
  # @param kind [Symbol] +:title+ or +:desc+
  # @param at [Integer] where the description starts in the text the tag
  #   parser will hand off (the length of the text before a roomDesc style
  #   on its line); the title always takes all of it
  # @yield before the capture starts
  # @return [void]
  def start_capture(kind, at: 0)
    return if kind == :desc && !room_window?

    yield if block_given?
    @capture_mode = kind
    @capture_at = at
  end

  # End a capture of one of +kinds+ (a style or preset closed): yields so
  # the caller can flush the captured text, which {#process_room_data}
  # takes, then disarms the capture even if there was no text (an empty
  # room name or description), or the next line would be taken as the room
  # text. Does nothing when no capture of those kinds is open.
  #
  # @param kinds [Array<Symbol>] the kinds of capture the closing tag ends
  # @yield before the capture ends, to flush its text
  # @return [void]
  def end_capture(*kinds)
    return unless kinds.include?(@capture_mode)

    yield if block_given?
    disarm_capture
  end

  # Process room-related text from inline game text and update RoomWindow
  # data if applicable.
  #
  # Handles title and description via capture mode, "You also see" objects,
  # "Also here:" players, "Obvious paths/exits:" exits, room number, and
  # StringProcs.  The lines are staged as the inline view, which the exits
  # line commits to the RoomWindow (see #commit_view).
  #
  # @param text [String] the current line of game text (XML-unescaped)
  # @param stream [String, nil] the stream the text is routed to
  # @param marks [Array<Hash>] the room marks for +text+ (see
  #   SpanTracker::ROOM_MARKS): its links and creatures
  # @param runs [Array<Hash>] the color runs for +text+ (its links' colors
  #   and presets), which an "Also here:" line passes on to the room
  #   players indicator as a room players component's colors are
  # @return [Boolean, Symbol] true if this line was consumed by the
  #   RoomWindow (caller should not route it to the main window).  Returns
  #   false when title/desc text is captured for the terminal title but
  #   the template has no RoomWindow - the text must still flow to the
  #   main text window for display. Returns +:remote+ for the text of a
  #   view of another room (see #remote_title?), with or without a
  #   RoomWindow: the caller shows it as the familiar stream's.
  def process_room_data(text, stream, marks, runs = [])
    return false if text.empty?

    # The inline lines are room data only on main: only room text on main
    # names the player's room. Component stream data (room objs, room
    # players, room exits) is handled by process_room_stream instead:
    # reading it here too would consume the text and prevent
    # process_room_stream from running, or, without a RoomWindow, update
    # the room players indicator a second time. Text on any other stream (a
    # familiar's view, a script's window) is that stream's own: a roomName
    # or roomDesc there ends the capture, but sets no terminal title, isn't
    # staged for the room window, and stays in its window.
    unless stream.nil? || stream == Streams::MAIN
      disarm_capture
      return false
    end

    return read_remote_text(text) if @remote_view || remote_title?(text)

    # The room's own objects line names its creatures when no whole room
    # objs list did (none came, or the game cut it short). In a room view
    # (after its roomName, before its exits line) it may follow the
    # description on its line (room descriptions on, without a room window
    # to split them off); anywhere else only a line that starts with it is
    # one, so speech that says "You also see" isn't
    objects_line = @room_view_open ? OBJECTS_IN_VIEW : OBJECTS_LINE
    if (objects_at = text.index(objects_line))
      @room_view_open = false
      room_creatures(text, marks.select { |mark| mark[:start] >= objects_at }, inline: true) unless @creatures_listed
    end
    @room_view_open = false if text.match?(EXITS_LINE)
    update_compass(RoomPart.from_chunk(text, marks)) if text.match?(EXITS_LINE)
    room_data_captured = take_captured_text(text, marks)
    look_room(text)

    # Without a RoomWindow, only update the room players indicator from
    # inline text patterns (objects, exits, etc. are not applicable).
    unless room_window?
      if text =~ /^Also here:\s*(.+)$/
        update_room_players_indicator(text, runs, links: marks)
      end
      return room_data_captured
    end

    # Detect "You also see" for objects (may have leading whitespace)
    if text =~ /^\s*You also see\b/
      @view[:objects] = RoomPart.from_chunk(text, marks)
      room_data_captured = true
    end

    # Detect "Also here:" for players; the view keeps the first one, with
    # its colors moved as RoomPart moves its links (copies: routing the
    # line to main adds highlights to its runs in place)
    if text =~ /^Also here:\s*(.+)$/
      unless @view.key?(:players)
        @view[:players] = RoomPart.from_chunk(text, marks)
        @view[:players_colors] = shift_regions(runs, text.length - text.lstrip.length).map(&:dup)
      end
      room_data_captured = true
    end

    # Detect "Obvious paths:" or "Obvious exits:" for exits (game-native)
    if text =~ EXITS_LINE
      @view[:exits] = RoomPart.from_chunk(text, marks)
      room_data_captured = true
      # The exits line ends an inline room: commit it (drawn at the next
      # flush)
      commit_view
    end

    # Detect Lich-injected supplemental lines (come after game exits)
    if text =~ /^Room Exits:/
      exits = RoomPart.from_chunk(text, marks)
      show_lich_line(:room_lich_exits, text: exits.text, links: exits.links)
      room_data_captured = true
    elsif text =~ /^Room Number:\s*\S/
      # Any id: "1234", "1234 - (u230008)", or Lich's uid alone, "(u230008)"
      # or "(**)" in a room without one
      show_lich_line(:room_number, text: text.strip)
      room_data_captured = true
    elsif text =~ /^StringProcs:/
      show_lich_line(:room_stringprocs, text: text.strip)
      room_data_captured = true
    end

    room_data_captured
  end

  # Process room-related data arriving via XML component streams.
  #
  # Shows the text of a room component stream (room title, room desc, room
  # objs, room players, room exits) in the RoomWindow at once, and records
  # its field as delivered in this burst (see #commit_view), except a room
  # objs list the game cut short (see Games::Rules#room_list_cut_short?),
  # which leaves the objects to the inline line (and stays shown if the
  # view has none, see #commit_view). An empty component delivers an empty
  # field: it clears it. The room exits component also drops the inline
  # view read so far, and a cut-short list with it.
  #
  # @param text [String] component text content
  # @param stream [String, nil] the current stream
  # @param marks [Array<Hash>] the room marks for +text+ (see
  #   SpanTracker::ROOM_MARKS): its links and creatures
  # @return [Symbol, nil] :consumed if text was fully handled (caller should
  #   return), :continue if caller should keep processing (room players
  #   also needs indicator handling), or nil if not a room stream
  def process_room_stream(text, stream, marks)
    return nil unless stream&.start_with?(Streams::ROOM)

    # The room title names the room in the terminal title, with or without
    # a RoomWindow (as roomName text does).
    if [Streams::ROOM, Streams::ROOM_TITLE].include?(stream)
      parsed = RoomTitle.parse(text)
      title = parsed.to_s
      @state.room_title = parsed.plain if parsed
    end

    # The compass follows the exits, with or without a RoomWindow
    update_compass(RoomPart.from_chunk(text, marks)) if stream == Streams::ROOM_EXITS
    # And the room's creatures go to whoever lists them (a target list)
    room_creatures(text, marks) if stream == Streams::ROOM_OBJS

    # Without a RoomWindow, only handle room players for the indicator
    unless room_window?
      return stream == Streams::ROOM_PLAYERS ? :continue : nil
    end

    part = RoomPart.from_chunk(text, marks)

    # Another room stream (DR's room extra) changes nothing in the room
    # window, so it asks for no room render.
    case stream
    when Streams::ROOM, Streams::ROOM_TITLE
      deliver(:title, title)
    when Streams::ROOM_DESC, Streams::ROOM_DESC_ALT
      deliver(:desc, part)
    when Streams::ROOM_OBJS
      if @game_rules.room_list_cut_short?(part.text)
        # A list the game cut short doesn't hold the whole room: it is shown,
        # but the room's inline line (with every object) fills in.
        @delivered.delete(:objects)
        @next_burst&.delete(:objects)
        emit(:objects, part)
        @cut_objects_shown = true
      else
        deliver(:objects, part)
        @cut_objects_shown = false
      end
    when Streams::ROOM_PLAYERS
      deliver(:players, part)
    when Streams::ROOM_EXITS
      deliver(:exits, part)
      @view.clear
      @cut_objects_shown = false
    end

    @pending_render.request_update
    # Don't skip for room players - let the indicator handler also process it
    stream == Streams::ROOM_PLAYERS ? :continue : :consumed
  end

  # Update the 'room players' indicator window with parsed player names.
  #
  # The names come from the players' links when the text has any (see
  # #player_names), else from the text. Merges the SAX color regions (the
  # players' <a> links, which GemStone and DragonRealms' rich stream send,
  # and any preset) with highlights applied to the full "Also here: ..."
  # text, then remaps the regions covering each name to the indicator
  # label, where a highlight or preset wins over a link's color as in main
  # (see #remap_name_colors). The links' colors count only while links are
  # on (+--links+ / +.links+): with them off, as in the main and room
  # windows, a linked name shows no link color. Only regions that fully
  # cover a name are included -- partial matches create visual noise on a
  # compact indicator display. Asks for a flush, since a player arriving or
  # leaving can be the only change in a burst.
  #
  # @param players_text [String, nil] raw "Also here:" text or nil
  # @param sax_colors [Array<Hash>] SAX-parsed color regions (link colors)
  # @param links [Array<Hash>] the links in +players_text+: room marks or
  #   RoomPart links, with +:start+, +:end+ and, for a game link, +:exist+
  #   and +:noun+ (other marks are skipped)
  # @return [void]
  def update_room_players_indicator(players_text, sax_colors = [], links: [])
    full_text = players_text&.strip
    lead = players_text ? players_text.length - players_text.lstrip.length : 0
    names = full_text ? player_names(full_text, shift_regions(links, lead)) : []
    if names.any?
      names_text = names.map { |name| name[:name] }.join(', ')
      full_colors = shift_regions(@state.blue_links ? sax_colors : sax_colors.reject { |c| c.key?(:cmd) }, lead)
      HighlightProcessor.apply_highlights(full_text, full_colors)
      label_colors = remap_name_colors(names, full_colors)
      @event_bus.emit(:indicator_update, id: 'room players', label: names_text, label_colors: label_colors, value: true)
    else
      @event_bus.emit(:indicator_update, id: 'room players', label: ' ', label_colors: nil, value: false)
    end
    @pending_render.request_update
  end

  private

  # Light the compass for a room's exits, for a game that sends no compass
  # directions of its own (see Games::Rules#compass_dirs): DragonRealms'
  # stream when Lich identifies as the Saga client sends none, only the
  # exits' links. With a game's own directions, the <compass> tag lights
  # the compass (see TagHandlers#handle_compass_tag); in DR's old stream
  # it comes after the exits and names the same directions. The empty
  # <compass></compass> DR ends its room exits component with comes before
  # the component's text, so the exits relight what it darkened.
  #
  # @param exits [RoomPart] the exits line or component
  # @return [void]
  def update_compass(exits)
    return unless (dirs = @game_rules.compass_dirs(exits.links.map { |link| exits.text[link[:start]...link[:end]] }))

    @event_bus.emit(:compass_update, dirs: dirs)
    @pending_render.request_update
  end

  # The room window event of each room field.
  FIELD_EVENTS = { title: :room_title, desc: :room_desc, objects: :room_objects, players: :room_players,
                   exits: :room_exits }.freeze
  private_constant :FIELD_EVENTS

  # Send a room field to the room window: the one place the room field
  # events are made, for both carriers.
  #
  # @param field [Symbol] +:title+, +:desc+, +:objects+, +:players+ or +:exits+
  # @param part [String, RoomPart] the title row's text for +:title+, else the part
  # @param render [Boolean] whether to ask for a room render at the next
  #   flush (#subtitle never does; for a room streamWindow the tag parser
  #   asks itself)
  # @return [void]
  def emit(field, part, render: true)
    @title_row = part if field == :title
    data = case field
           when :title then { text: part }
           when :objects then objects_data(part)
           else { text: part.text, links: part.links }
           end
    @event_bus.emit(FIELD_EVENTS.fetch(field), **data)
    @pending_render.request_room_render if render
  end

  # The room objects event's data for +part+. The creatures it links to
  # are the ones whose states are kept from then on.
  #
  # @param part [RoomPart] the objects
  # @return [Hash]
  def objects_data(part)
    @shown_ids = part.links.filter_map { |link| link[:exist] }.uniq
    @creature_states = @creature_states.slice(*@shown_ids)
    { text: part.text, links: part.links, creatures: part.creatures, states: shown_states }
  end

  # The kept states of the creatures the objects shown link to.
  #
  # @return [Hash{String => Symbol}] state by the creature's id, unset ones left out
  def shown_states
    @creature_states.slice(*@shown_ids).compact
  end

  # Show a field a room component delivered, and record it as delivered in
  # this burst (and in the next one, after a prompt on this line; see
  # #prompt_seen), so the inline commit doesn't send it again.
  #
  # @param field [Symbol] the field (see #emit)
  # @param part [String, RoomPart] the title row's text or the part
  # @return [void]
  def deliver(field, part)
    @delivered[field] = part
    @next_burst[field] = part if @next_burst
    emit(field, part)
  end

  # Show one of the lines Lich adds after a room in the room window, asking
  # for the window to be rendered at the next flush (the window only stores
  # the line, so the parts of a burst are drawn once), and note that the
  # window holds Lich lines for the inline commit to clear.
  #
  # @param event [Symbol] +:room_lich_exits+, +:room_number+ or +:room_stringprocs+
  # @param data [Hash] the event's data
  # @return [void]
  def show_lich_line(event, **data)
    @event_bus.emit(event, **data)
    @pending_render.request_room_render
    @lich_lines_shown = true
    @pending_render.request_update
  end

  # A new room (see #nav and #subtitle): the last room's creatures are
  # gone, with or without a room objs component to say so (DragonRealms'
  # brief moves send none), and the room's inline objects line names them
  # until a whole room objs list comes.
  #
  #   event_bus.emit(:room_creatures, creatures: [], partial: false)
  #
  # @return [void]
  def new_room_creatures
    @creatures_listed = false
    @event_bus.emit(:room_creatures, creatures: [], partial: false)
  end

  # Announce the creatures a room objs component names, with or without a
  # RoomWindow:
  #
  #   event_bus.emit(:room_creatures, creatures: [{ text:, name:, exist:, noun: }], partial: false)
  #
  # (see RoomPart.creature_refs). An empty component names none. +partial+
  # is true for a list the game cut short (see
  # Games::Rules#room_list_cut_short?), which doesn't hold the whole room.
  # Until a whole list comes, the room's own inline objects line ("You
  # also see", never a remote view's) is announced too, as a whole list:
  # DragonRealms' brief moves send no room objs component, and the line
  # after a list cut short names every object. A new room (see
  # #new_room_creatures) announces none until its list comes.
  #
  # @param text [String] the component's or the line's text
  # @param marks [Array<Hash>] the room marks for +text+
  # @param inline [Boolean] whether +text+ is the inline objects line
  # @return [void]
  def room_creatures(text, marks, inline: false)
    partial = !inline && @game_rules.room_list_cut_short?(text.strip) ? true : false
    @creatures_listed = !partial
    @event_bus.emit(:room_creatures, creatures: RoomPart.creature_refs(text, marks), partial: partial)
  end

  # Whether the layout has a RoomWindow.
  #
  # @return [Boolean]
  def room_window?
    !@wm.room[Streams::ROOM].nil?
  end

  # Whether +text+, the roomName a title capture takes, names a room other
  # than the player's. Only in a session with nav tags, where every room
  # change sends one, before its subtitle and roomName: a roomName in a
  # burst with neither is no room change, but a LOOK or a view of another
  # room, such as DR's Locate. Without nav tags a room change can't be
  # told from such a view, so no view is remote.
  #
  # With the game's room id in the roomName and a nav tag with an id seen,
  # the ids decide. Otherwise the names do: the roomName's name isn't the
  # last subtitle's (see #same_room_name?). That is the only test left
  # when Lich rewrites the roomName: its ;display uid drops the game's id
  # and adds the ids of the room the player is in, whatever room the line
  # names. Rooms of the same name look alike to it.
  #
  # Before the first nav tag and subtitle (a client started, or attached
  # to Lich, since the last move), the room the player is in is the one
  # the first roomName named: the view of the 'look' PromptTracker sends
  # at the first prompt (see #look_room). Before that view no view is
  # remote.
  #
  # @param text [String] non-empty game text on main
  # @return [Boolean]
  def remote_title?(text)
    return false unless @capture_mode == :title
    return false if @nav_in_burst || @delivered.key?(:title)
    return false unless (title = RoomTitle.parse(text))
    return !@look_room_name.nil? && !same_room_name?(title.name, @look_room_name) if before_first_move?
    return false unless @nav_seen

    id = title.suffix.match(ROOM_ID_SUFFIX)&.[](:id)
    return id != @nav_room if id && @nav_room

    !@subtitle_name.nil? && !same_room_name?(title.name, @subtitle_name)
  end

  # Whether a roomName's name names the room +room_name+ names: the same
  # name, or that name with what Lich's ;display roomid title adds inside
  # the brackets after it (+"Town Square - 1234 - (u230008)"+ for
  # +"Town Square"+).
  #
  # @param name [String] the roomName's name (see RoomTitle#name)
  # @param room_name [String] the room's name
  # @return [Boolean]
  def same_room_name?(name, room_name)
    name == room_name || name.start_with?("#{room_name} - ")
  end

  # Whether no nav tag and no room subtitle has come since this assembler
  # started: no move has named the player's room yet.
  #
  # @return [Boolean]
  def before_first_move?
    !@nav_seen && @subtitle_name.nil?
  end

  # Before the first move (see #before_first_move?), take the first view
  # of the player's room, at its exits line, as the player's room, for
  # #remote_title?: the view of the 'look' sent at the first prompt. The
  # view's last roomName names it, as in the room window.
  #
  # @param text [String] non-empty game text on main
  # @return [void]
  def look_room(text)
    return unless before_first_move? && @view_room_name && text.match?(EXITS_LINE)

    @look_room_name ||= @view_room_name
  end

  # Read a line of a view of another room (see #remote_title?): it ends
  # any capture, takes nothing for the room window, and its exits line
  # ends the view.
  #
  # @param text [String] non-empty game text on main
  # @return [Symbol] +:remote+
  def read_remote_text(text)
    disarm_capture
    @remote_view = !text.match?(EXITS_LINE)
    :remote
  end

  # Take text as the room title or description if a capture is open (see
  # {#start_capture}), and end the capture.
  #
  # Called only for text on main (see #process_room_data). The roomName
  # text always updates the terminal title, since it includes the room
  # number in DR (e.g., "[Room] (230008)"). Without a RoomWindow the text
  # is not consumed: it must still flow to the main text window.
  #
  # @param text [String] non-empty game text
  # @param marks [Array<Hash>] the room marks for +text+
  # @return [Boolean] whether the text was captured for the RoomWindow
  def take_captured_text(text, marks)
    captured = false
    case @capture_mode
    when :title
      @room_view_open = true
      room_title = RoomTitle.parse(text)
      @state.room_title = room_title.plain if room_title
      @view_room_name = room_title.name if room_title
      if room_window?
        @view[:title] = room_title.to_s
        captured = true
      end
    when :desc
      if room_window?
        # The view keeps the first description it read (a later roomDesc
        # before the exits line doesn't replace it)
        @view[:desc] ||= captured_desc(text, marks)
        captured = true
      end
    end
    disarm_capture
    captured
  end

  # End a capture (see {#start_capture}) without taking any text.
  #
  # @return [void]
  def disarm_capture
    @capture_mode = nil
    @capture_at = 0
  end

  # The description a roomDesc capture takes from +text+: the text from
  # where the capture started (see #start_capture), with its links. When
  # nothing follows that (a roomDesc style with no text after it), the
  # whole of +text+, without links, as the description has always been
  # then; text of only spaces is an empty description.
  #
  # @param text [String] non-empty game text
  # @param marks [Array<Hash>] the room marks for +text+
  # @return [RoomPart]
  def captured_desc(text, marks)
    return RoomPart.new(text: text.strip, links: [], creatures: []) if text.length <= @capture_at

    RoomPart.from_chunk(text, marks, from: @capture_at)
  end

  # The players named in "Also here: ..." room text, in list order, each
  # with where its name is in the text.
  #
  # When the text has player links (GemStone's, and DragonRealms' when
  # Lich passes its links on, see ServerConnection::FRONTEND_CAPABILITIES),
  # each link is a player: its name is the link's noun (its text when it
  # has none). Otherwise the names are read from the text (see
  # {PLAYER_NAME}). A player left unlinked in a linked list would be
  # missed; no real list has one.
  #
  # @param text [String] the "Also here: ..." text, surrounding whitespace
  #   removed
  # @param links [Array<Hash>] the links in +text+, positions in +text+
  # @return [Array<Hash>] +{name:, start:, end:}+ for each player, +start+
  #   and +end+ the span of its name in +text+ (see #linked_player)
  # @api private
  def player_names(text, links)
    players = links.select { |link| (link[:mark].nil? || link[:mark] == :link) && PLAYER_EXIST.match?(link[:exist].to_s) }
    if players.any?
      return players.sort_by { |link| link[:start] }.map { |link| linked_player(text, link) }
    end

    from = text.match(/\AAlso here:\s*/)&.end(0) || 0
    text.to_enum(:scan, PLAYER_NAME).filter_map do
      match = Regexp.last_match
      { name: match[0], start: match.begin(0), end: match.end(0) } if match.begin(0) >= from
    end
  end

  # A linked player: the link's noun (its text when it has none), spanning
  # the noun's word in the link's text ("Aldric" in a link reading "Aldric
  # the Bold"), so a highlight on the name covers it, or the whole link
  # when the text doesn't show the noun as a word.
  #
  # @param text [String] the "Also here: ..." text
  # @param link [Hash] a player's link, +:start+ and +:end+ in +text+
  # @return [Hash] +{name:, start:, end:}+
  def linked_player(text, link)
    body = text[link[:start]...link[:end]]
    noun = link[:noun].to_s
    return { name: body, start: link[:start], end: link[:end] } if noun.empty?

    at = body.index(/(?<![A-Za-z'-])#{Regexp.escape(noun)}(?![A-Za-z'-])/)
    return { name: noun, start: link[:start], end: link[:end] } unless at

    { name: noun, start: link[:start] + at, end: link[:start] + at + noun.length }
  end

  # Regions (links or color runs) moved back by +shift+, for text that
  # lost +shift+ leading characters.
  #
  # @param regions [Array<Hash>] regions with +:start+ and +:end+
  # @param shift [Integer] how many characters the text lost at its start
  # @return [Array<Hash>] the moved regions (new hashes when moved)
  def shift_regions(regions, shift)
    return regions.dup if shift.zero?

    regions.map { |region| region.merge(start: region[:start] - shift, end: region[:end] - shift) }
  end

  # Commit the inline view to the RoomWindow, and start a new one.
  #
  # Called by the inline "Obvious paths/exits:" line, which ends an inline
  # room. The other fields are sent only when the view read a title,
  # description, objects or players line, so a lone exits line doesn't
  # clear them.
  #
  # Component data owns the room it described: a field a component (or the
  # subtitle, for the title) delivered in this burst is not sent again (a
  # prompt on the exits line ends the burst after this commit, see
  # #prompt_seen), and the view fills only the fields the burst didn't
  # deliver (a LOOK, brief mode, a room without components). Two fields
  # are exceptions. The title row takes the roomName's text when that
  # differs from the row shown (Lich's room ids, or an earlier view of the
  # burst), so the row and the terminal title name the room alike. A view
  # without a roomDesc clears the description, so the room window follows
  # DR's room description setting (see #commit_desc).
  #
  # A room objs list the game cut short owns nothing, so the view's "You
  # also see" line replaces it; without one the list stays shown, as a
  # staged list was, until this commit.
  #
  # @return [void]
  def commit_view
    view = @view
    @view = {}
    cut_objects_shown = @cut_objects_shown
    @cut_objects_shown = false
    return unless room_window?

    if view.key?(:title) || view.key?(:desc) || view.key?(:objects) || view.key?(:players)
      commit_title(view[:title])

      commit_desc(view[:desc])

      unless @delivered.key?(:objects) || (cut_objects_shown && !view.key?(:objects))
        emit(:objects, view[:objects] || EMPTY_PART)
      end

      unless @delivered.key?(:players)
        emit(:players, view[:players] || EMPTY_PART)
      end

      # Lich's lines go with the room they followed. Clearing them changes
      # the window only when some are shown, so only then is it drawn again.
      @event_bus.emit(:room_supplemental_clear)
      @pending_render.request_room_render if @lich_lines_shown
      @lich_lines_shown = false

      # Also update the room players indicator (fallback for games that
      # don't use streams); players a component delivered updated it already
      players = view[:players]
      unless @delivered.key?(:players)
        update_room_players_indicator(players&.text, view[:players_colors] || [], links: players&.links || [])
      end
    end

    # Update exits on every exits line, unless a component delivered them.
    emit(:exits, view[:exits] || EMPTY_PART) unless @delivered.key?(:exits)
    @pending_render.request_update
  end

  # Send the view's description at the inline commit. The description is
  # the one field the inline view always decides: the room window follows
  # DR's room description setting. A view without a roomDesc (DR leaves it
  # out while room descriptions are off: on a move in brief mode, on the
  # view it sends in place after FLAG DESCRIPTION OFF, on a LOOK) clears
  # the description, even one the room desc component delivered in this
  # burst, which DR sends with every room change whatever the setting.
  # A view with one shows it, unless the burst delivered the description
  # (component data owns the room). A cleared description is no longer
  # the component's, so a later view in the burst (two views with no
  # prompt between) shows its own.
  #
  # @param desc [RoomPart, nil] the view's description; nil without a
  #   roomDesc
  # @return [void]
  def commit_desc(desc)
    if desc.nil?
      emit(:desc, EMPTY_PART)
      @delivered.delete(:desc)
      @next_burst&.delete(:desc)
    elsif !@delivered.key?(:desc)
      emit(:desc, desc)
    end
  end

  # Send the view's title row at the inline commit: the roomName's text,
  # unless the row already shows it; with no roomName, an empty row
  # (hidden) unless this burst delivered a title.
  #
  # When the burst delivered a title, the roomName is compared with the
  # row, not with the delivered title: an earlier view in the burst (two
  # views with no prompt between) may have sent its own roomName, and the
  # roomName sets the terminal title, so the row must follow it.
  #
  # @param title [String, nil] the view's title row text; nil without a
  #   roomName
  # @return [void]
  def commit_title(title)
    if @delivered.key?(:title)
      emit(:title, title) if title && title != @title_row
    else
      emit(:title, title || '')
    end
  end

  # Map the color regions of the full players text to the indicator
  # label: one region per name, from the regions that cover the whole name.
  #
  # The label's copy of a region is the name's size, so the label can't
  # rank the copies by size as main does; they are resolved here instead,
  # from the regions' sizes in the full text, as
  # HighlightProcessor.render_colored_text ranks them: a link's region
  # (one with a :cmd) after every other, then the smallest first. So a
  # highlight or preset over a linked name shows its color, a highlight
  # of one name wins over one of the whole line, and the link color shows
  # only where nothing else colors the name. The region drops the :cmd:
  # the label is not clickable, and a :cmd would rank it after the
  # indicator's own color.
  #
  # @param names [Array<Hash>] the players, +{name:, start:, end:}+ (see
  #   #player_names), +start+ and +end+ where the name is in the full text
  # @param full_colors [Array<Hash>] link, preset and highlight regions for
  #   the full text
  # @return [Array<Hash>] color regions remapped to the names-only label
  def remap_name_colors(names, full_colors)
    return [] if full_colors.empty?

    label_colors = []
    label_pos = 0

    names.each_with_index do |name, i|
      # Only regions that fully cover the name -- partial matches create
      # visual noise on a compact indicator display.
      covering = full_colors.select { |c| c[:start] <= name[:start] && c[:end] >= name[:end] }
      label_colors << name_color(covering, label_pos, label_pos + name[:name].length) if covering.any?

      label_pos += name[:name].length
      label_pos += 2 if i < names.length - 1 # ", " separator
    end

    label_colors
  end

  # The one region a name in the indicator label is drawn with: the first
  # foreground and background among +covering+, ranked with the links
  # (regions with a :cmd) last and then the smallest first (equal ones in
  # their order), and underlined when any of them is.
  #
  # @param covering [Array<Hash>] the regions covering the whole name, in
  #   their order (not empty)
  # @param label_start [Integer] where the name starts in the label
  # @param label_end [Integer] where the name ends in the label
  # @return [Hash] the region, with :start, :end, :fg, :bg and :ul
  def name_color(covering, label_start, label_end)
    ranked = covering.each_with_index.sort_by { |c, i| [c[:cmd] ? 1 : 0, c[:end] - c[:start], i] }.map(&:first)
    { start: label_start, end: label_end,
      fg: ranked.map { |c| c[:fg] }.compact.first,
      bg: ranked.map { |c| c[:bg] }.compact.first,
      ul: ranked.any? { |c| c[:ul] == 'true' } ? 'true' : nil }
  end
end
