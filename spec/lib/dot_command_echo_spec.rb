# frozen_string_literal: true

# Where a typed command's echo lands when the main stream's window is
# tabbed and another tab is shown (issue #329).
#
# A dot-command's reply is written with +add_string+ (Feedback.write), which
# a tabbed window files in its shown tab, so the dot-command is echoed there
# too: the command and its reply sit together where the user is looking.
# Everything sent to the server, a +.+ line that is not a dot-command
# included, is echoed in the "main" tab, where the game's reply goes.
#
# Driven through the real Application, WindowManager and CommandBuffer on
# the virtual screen.

require 'rexml/document'
require_relative '../../lib/shared_state'
require_relative '../../lib/kill_ring'
require_relative '../../lib/string_classification'
require_relative '../../lib/command_buffer'
require_relative '../../lib/window_manager'
require_relative '../../lib/mouse_scroll'
require_relative '../../lib/autocomplete'
require_relative '../../lib/selection_manager'
require_relative '../../lib/game_text_processor'
require_relative '../../lib/application'
require_relative '../../lib/key_codes'
require_relative '../../lib/settings_loader'

RSpec.describe 'The echo of a typed command' do
  let(:server) { StringIO.new }
  let(:app) do
    Application.new({ char: nil, no_status: true, links: false, room_window_only: false },
                    settings_file: File.join(SPEC_HOME, 'settings.xml'), host: '127.0.0.1', port: 8000)
  end
  let(:main) { app.window_mgr.stream['main'] }
  let(:cmd_window) { app.cmd_buffer.window }

  def load(windows_xml)
    LAYOUT['echo'] = REXML::Document.new(<<~XML).root
      <layout>
        #{windows_xml}
        <window class='indicator' top='13' left='0' height='1' width='1' value='prompt' label='&gt;'/>
        <window class='command' top='13' left='1' height='1' width='40'/>
      </layout>
    XML
    app.window_mgr.load_layout('echo')
    app.cmd_buffer.window = app.window_mgr.command_window
  end

  def type(text) = text.each_char { |ch| app.send(:handle_key, ch, nil) }

  def enter(cmd)
    type(cmd)
    app.key_action['send_command'].call
  end

  # The non-blank lines of a tab, oldest first, shown or not.
  def tab(name) = main.tabs[name].map(&:first).reject(&:empty?).reverse

  # The non-blank text rows on screen under the tab bar, top to bottom.
  def on_screen = main.rows.drop(1).map(&:rstrip).reject(&:empty?)

  # The next key read by the command window (as .key reads it); nil is no
  # key within the wait.
  def press_key(key)
    cmd_window.define_singleton_method(:timeout=) { |_ms| nil }
    cmd_window.define_singleton_method(:get_char) { key }
  end

  before do
    allow(ProfanitySettings).to receive(:load_mouse_settings).and_return(nil)
    allow(ProfanitySettings).to receive(:save_setting)
    stub_const('Curses::ALL_MOUSE_EVENTS', Curses::REPORT_MOUSE_POSITION - 1)
    allow(SelectionManager).to receive(:copy_to_clipboard)
    app.connection.attach(server)
  end

  context 'with a tabbed main window showing another tab' do
    before do
      load("<window class='tabbed' top='0' left='0' height='12' width='90' tabs='main,combat,assess'/>")
      # A session under way: game text and a prompt in main, combat shown.
      main.route_string('You see a goblin.', [], 'main')
      main.route_string('>', [], 'main')
      main.switch_tab('combat')
    end

    it 'shows a dot-command and its reply together in the shown tab' do
      enter('.links')

      expect(on_screen).to eq ['>.links', '* Links: ON (clickable links + drag-to-select; Shift+drag for native selection)']
      expect(tab('main')).to eq ['You see a goblin.', '>']
      expect(server.string).to be_empty
    end

    it 'still echoes a game command after it in main, and does not double the next prompt' do
      enter('.links')
      enter('look')
      main.route_string('[Town Square]', [], 'main')
      app.window_mgr.add_prompt(main, '>')

      expect(tab('main')).to eq ['You see a goblin.', '>', '>look', '[Town Square]', '>']
      expect(tab('combat')).to eq ['>.links', '* Links: ON (clickable links + drag-to-select; Shift+drag for native selection)']
      expect(server.string).to eq "look\n"
    end

    it 'leaves main ending in its prompt, so a repeat of that prompt is not shown' do
      enter('.links')
      app.window_mgr.add_prompt(main, '>')

      expect(tab('main')).to eq ['You see a goblin.', '>']
    end

    it 'shows .key, its waiting line and the key code in the shown tab' do
      shown_while_waiting = nil
      cmd_window.define_singleton_method(:timeout=) { |_ms| nil }
      screen = method(:on_screen)
      cmd_window.define_singleton_method(:get_char) do
        shown_while_waiting = screen.call
        'q'
      end

      enter('.key')

      expect(shown_while_waiting).to eq ['>.key', '*', '* Waiting for key press...']
      expect(on_screen).to eq ['>.key', '*', '* Waiting for key press...', '* Detected keycode: q', '*']
      expect(tab('main')).to eq ['You see a goblin.', '>']
    end

    it 'shows .key timing out in the shown tab' do
      press_key(nil)

      enter('.key')

      expect(on_screen).to eq ['>.key', '*', '* Waiting for key press...', '* No key pressed within 5 seconds', '*']
    end

    it 'matches a dot-command case-insensitively, as the dispatch does' do
      enter('.LINKS')

      expect(on_screen.first).to eq '>.LINKS'
    end

    it 'echoes a . line that is not a dot-command in main, as it goes to the server' do
      enter('.tabulate')

      expect(tab('main').last).to eq '>.tabulate'
      expect(on_screen).to be_empty
      expect(server.string).to eq ";tabulate\n"
    end

    it 'echoes a dot-command missing its required argument in main, as it goes to the server' do
      enter('.layout')

      expect(tab('main').last).to eq '>.layout'
      expect(on_screen).to be_empty
      expect(server.string).to eq ";layout\n"
    end

    it 'echoes a dot-command resent from the history in the shown tab' do
      enter('.links')
      app.send(:send_history_command, 1)

      expect(tab('combat')).to eq ['>.links', '* Links: ON (clickable links + drag-to-select; Shift+drag for native selection)',
                                   '>.links', '* Links: OFF (native terminal selection)']
      expect(tab('main')).to eq ['You see a goblin.', '>']
    end

    it 'echoes a game command resent from the history in main' do
      enter('look')
      app.send(:send_history_command, 1)

      expect(tab('main').last(2)).to eq ['>look', '>look']
      expect(on_screen).to be_empty
      expect(server.string).to eq "look\nlook\n"
    end

    it 'echoes .tab in the tab it switches away from' do
      enter('.tab main')

      expect(main.active_tab).to eq 'main'
      expect(tab('combat')).to eq ['>.tab main']
      expect(tab('main')).to eq ['You see a goblin.', '>']
    end
  end

  # The game's prompts through the real parser. When the game sends the
  # same prompt again, main is owed it (SharedState#need_prompt) and gets
  # it before the next line of game text. An echo in main stands in for
  # that prompt; an echo in another tab must not take it away.
  context 'with the game sending its prompts' do
    let(:processor) do
      bus = EventBus.new
      app.window_mgr.subscribe_to_events(bus)
      parser = GameTextProcessor.new(window_mgr: app.window_mgr, shared_state: app.shared_state, cmd_buffer: app.cmd_buffer,
                                     xml_escapes: app.instance_variable_get(:@xml_escapes), event_bus: bus)
      # The first prompt sends "look" to the game, as GameTextProcessor#run sets up
      parser.instance_variable_get(:@prompts).server = StringIO.new
      parser
    end

    # Lines from the game, through both steps of the parser.
    def game(*lines)
      lines.each do |raw|
        line = processor.prepare_line(raw)
        processor.process_line(line) if line
      end
    end

    def prompt = '<prompt time="1790000000">&gt;</prompt>'

    # A prompt, game text, then the same prompt again: main is owed it.
    def owe_main_a_prompt = game(prompt, 'You see a goblin.', prompt)

    context 'with a tabbed main window' do
      before { load("<window class='tabbed' top='0' left='0' height='12' width='90' tabs='main,combat,assess'/>") }

      it 'shows the owed prompt in main before the next game text when nothing is typed' do
        owe_main_a_prompt
        game('A goblin arrives.')

        expect(tab('main')).to eq ['>', 'You see a goblin.', '>', 'A goblin arrives.']
      end

      it 'keeps the owed prompt for main across a dot-command echoed in another tab' do
        owe_main_a_prompt
        main.switch_tab('combat')

        enter('.links')
        game('A goblin arrives.')

        expect(tab('main')).to eq ['>', 'You see a goblin.', '>', 'A goblin arrives.']
        expect(tab('combat').first).to eq '>.links'
      end

      it 'keeps one owed prompt across several dot-commands echoed in another tab' do
        owe_main_a_prompt
        main.switch_tab('combat')

        enter('.links')
        enter('.arrow')
        enter('.tab')
        game('A goblin arrives.')

        expect(tab('main')).to eq ['>', 'You see a goblin.', '>', 'A goblin arrives.']
      end

      it 'shows the owed prompt once .tab main has switched to main' do
        owe_main_a_prompt
        main.switch_tab('combat')

        enter('.tab main')
        game('A goblin arrives.')

        expect(main.active_tab).to eq 'main'
        expect(tab('main')).to eq ['>', 'You see a goblin.', '>', 'A goblin arrives.']
      end

      it 'lets a dot-command echoed in main stand in for the owed prompt' do
        owe_main_a_prompt

        enter('.links')
        game('A goblin arrives.')

        expect(tab('main')).to eq ['>', 'You see a goblin.', '>.links',
                                   '* Links: ON (clickable links + drag-to-select; Shift+drag for native selection)',
                                   'A goblin arrives.']
      end

      it 'lets a game command typed from another tab stand in for the owed prompt' do
        owe_main_a_prompt
        main.switch_tab('combat')

        enter('look')
        game('A goblin arrives.')

        expect(tab('main')).to eq ['>', 'You see a goblin.', '>look', 'A goblin arrives.']
      end

      # The history keys (send_last_command, send_second_last_command)
      # resend through Application#send_history_command.
      it 'lets a game command resent from the history stand in for the owed prompt' do
        enter('look')
        game('[Town Square]', prompt)
        owe_main_a_prompt

        app.send(:send_history_command, 1)
        game('[Town Square]')

        expect(tab('main').last(3)).to eq ['You see a goblin.', '>look', '[Town Square]']
      end

      it 'lets the second-last command resent from the history stand in for the owed prompt' do
        enter('look')
        enter('.links')
        game('[Town Square]', prompt)
        owe_main_a_prompt

        app.send(:send_history_command, 2)
        game('[Town Square]')

        expect(tab('main').last(3)).to eq ['You see a goblin.', '>look', '[Town Square]']
      end

      it 'keeps the owed prompt for main across a dot-command resent in another tab' do
        enter('.links')
        owe_main_a_prompt
        main.switch_tab('combat')

        app.send(:send_history_command, 1)
        game('A goblin arrives.')

        expect(tab('main').last(4)).to eq ['>', 'You see a goblin.', '>', 'A goblin arrives.']
      end

      it 'lets a dot-command resent with main shown stand in for the owed prompt' do
        enter('.links')
        owe_main_a_prompt

        app.send(:send_history_command, 1)
        game('A goblin arrives.')

        expect(tab('main').last(4)).to eq ['You see a goblin.', '>.links', '* Links: OFF (native terminal selection)',
                                           'A goblin arrives.']
      end

      it 'keeps the owed prompt when the history has nothing to resend' do
        owe_main_a_prompt

        app.send(:send_history_command, 1)
        game('A goblin arrives.')

        expect(tab('main')).to eq ['>', 'You see a goblin.', '>', 'A goblin arrives.']
      end
    end

    context 'with a plain text main window' do
      before { load("<window class='text' top='0' left='0' height='12' width='90' value='main'/>") }

      it 'lets a dot-command echo stand in for the owed prompt' do
        owe_main_a_prompt

        enter('.links')
        game('A goblin arrives.')

        expect(main.rows.map(&:rstrip).reject(&:empty?))
          .to eq ['>', 'You see a goblin.', '>.links',
                  '* Links: ON (clickable links + drag-to-select; Shift+drag for native selection)',
                  'A goblin arrives.']
      end
    end
  end

  context 'with main shown in its tabbed window' do
    before do
      load("<window class='tabbed' top='0' left='0' height='12' width='90' tabs='main,combat'/>")
    end

    it 'echoes a dot-command and a game command both in main' do
      enter('.links')
      enter('look')

      expect(tab('main')).to eq ['>.links', '* Links: ON (clickable links + drag-to-select; Shift+drag for native selection)', '>look']
      expect(tab('combat')).to be_empty
    end
  end

  context 'with a plain text main window' do
    before { load("<window class='text' top='0' left='0' height='12' width='90' value='main'/>") }

    it 'echoes a dot-command and a game command in it' do
      enter('.links')
      enter('look')

      expect(main.rows.map(&:rstrip).reject(&:empty?))
        .to eq ['>.links', '* Links: ON (clickable links + drag-to-select; Shift+drag for native selection)', '>look']
    end
  end

  context 'with main sent to a sink' do
    before do
      load(<<~XML)
        <window class='sink' value='main'/>
        <window class='text' top='0' left='0' height='12' width='90' value='thoughts'/>
      XML
    end

    it 'echoes a dot-command nowhere' do
      enter('.links')

      expect(app.window_mgr.stream['thoughts'].rows.map(&:strip).reject(&:empty?)).to be_empty
    end
  end

  context 'with no main window' do
    before { load("<window class='text' top='0' left='0' height='12' width='90' value='thoughts'/>") }

    it 'still runs the dot-command and sends the game command' do
      enter('.links')
      enter('look')

      expect(app.shared_state.blue_links).to be true
      expect(server.string).to eq "look\n"
    end
  end
end
