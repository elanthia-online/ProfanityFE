# frozen_string_literal: true

# Tests <clearStream id="..."/> for the streams other than percWindow: the
# server clears a stream and sends its whole content again, so the window
# that shows that stream alone is cleared, and one that shows other streams
# too keeps its scrollback. The lines are driven through the real server
# loop into real windows built from layout XML, and the assertions are on
# what each window shows.
#
# Based on the combat stream clear Michael Rashkovsky wrote for
# targetlist.lic in ProfanityFE#319.

require_relative '../spec_helper'
require 'rexml/document'
require_relative '../../lib/game_text_processor'
require_relative '../../lib/shared_state'
require_relative '../../lib/window_manager'

RSpec.describe 'Stream clears' do
  let(:event_bus) { EventBus.new }
  let(:state) { SharedState.new.tap { |s| s.skip_server_time_offset = true } }
  let(:layout) do
    <<~XML
      <window class='text' top='0' left='0' height='3' width='60' value='main'/>
      <window class='text' top='3' left='0' height='3' width='60' value='moonWindow'/>
    XML
  end

  before do
    LAYOUT['test'] = REXML::Document.new("<layout>#{layout}</layout>").root
    @wm = WindowManager.new
    @wm.load_layout('test')
    @wm.subscribe_to_events(event_bus)
    @processor = GameTextProcessor.new(
      window_mgr: @wm, shared_state: state, cmd_buffer: Struct.new(:window).new(nil),
      xml_escapes: { '&lt;' => '<', '&gt;' => '>', '&quot;' => '"', '&apos;' => "'", '&amp;' => '&' },
      event_bus: event_bus
    )
  end

  # Feed raw server lines through GameTextProcessor#run, as the socket would.
  def receive_from_server(*lines)
    queue = lines.map { |line| "#{line}\r\n" }
    server = Object.new
    server.define_singleton_method(:gets) { queue.shift&.dup }
    allow(IO).to receive(:select).and_return(nil)
    @processor.run(server)
  end

  def shown_in(stream)
    @wm.stream[stream].rows.reject(&:empty?)
  end

  # moonwatch.lic's panel, a minute apart (a DragonRealms log, 2026-11-22):
  # each update clears the stream and sends the moons again.
  let(:moon_updates) do
    [
      '<clearStream id="moonWindow"/>',
      '<pushStream id="moonWindow"/>[k]+(10) [y]+(13) [x]+(28)<popStream/>',
      '<clearStream id="moonWindow"/>',
      '<pushStream id="moonWindow"/>[k]+(9) [y]+(12) [x]+(27)<popStream/>'
    ]
  end

  it 'shows only the newest update in a window of its own' do
    receive_from_server('Story text.', *moon_updates)

    expect(shown_in('moonWindow')).to eq ['[k]+(9) [y]+(12) [x]+(27)']
    expect(@wm.stream['moonWindow'].buffer.map(&:first)).to eq ['[k]+(9) [y]+(12) [x]+(27)']
    expect(shown_in('main')).to eq ['Story text.']
  end

  it 'clears the window when no update follows, and draws it' do
    receive_from_server(*moon_updates.first(2))
    allow(Curses).to receive(:doupdate).and_call_original

    receive_from_server('<clearStream id="moonWindow"/>')

    expect(shown_in('moonWindow')).to be_empty
    expect(Curses).to have_received(:doupdate)
  end

  it 'shows the text before the clear on its line first, so the clear takes it' do
    receive_from_server('<pushStream id="moonWindow"/>[k]+(10)<clearStream id="moonWindow"/>[k]+(9)<popStream/>')

    expect(shown_in('moonWindow')).to eq ['[k]+(9)']
  end

  it 'never clears main, nor a stream without a window' do
    receive_from_server('Story text.', '<clearStream id="main"/>', '<clearStream id="bounty"/>')

    expect(shown_in('main')).to eq ['Story text.']
  end

  it 'leaves the room streams to the room window' do
    events = []
    event_bus.on(:clear_stream) { |data| events << data }

    receive_from_server("<clearStream id='room'/>", "<clearStream id='room objs'/>")

    expect(events).to be_empty
  end

  it 'still clears the spell window its own way for percWindow' do
    events = []
    event_bus.on(:clear_stream) { |_data| events << :clear_stream }
    event_bus.on(:clear_spells) { |_data| events << :clear_spells }

    receive_from_server('<clearStream id="percWindow"/>')

    expect(events).to eq [:clear_spells]
  end

  # GemStone's list of known spells: a clear, then one <stream> element per
  # line (a GemStone Test login, 2026-12-03).
  let(:spell_list) do
    [
      '<streamWindow id="Spells" title="Spells" ifClosed="" resident="true" scroll="manual"/>',
      '<clearStream id="Spells"/>',
      '<stream id="Spells"><a exist="-11069569" coord="2524,1870" noun="">Major Elemental</a></stream>',
      '<stream id="Spells"><a exist="-11069569" coord="2524,1884" noun="">Wizard Base</a></stream>',
      '<stream id="Spells"> </stream>',
      '<stream id="Spells">Major Elemental:</stream>',
      '<stream id="Spells">  <a exist="-11069569" coord="2524,1865" noun="501">Sleep</a></stream>',
      '<stream id="Spells">Wizard Base:</stream>',
      '<stream id="Spells">  <a exist="-11069569" coord="2524,1865" noun="901">Minor Shock</a></stream>'
    ]
  end

  context "with a window for GemStone's Spells list" do
    let(:layout) do
      <<~XML
        <window class='text' top='0' left='0' height='3' width='60' value='main'/>
        <window class='text' top='3' left='0' height='8' width='60' value='Spells'/>
      XML
    end

    it 'shows the list sent as <stream> elements, once however often it comes, and nothing in main' do
      receive_from_server('Story text.', *spell_list, *spell_list, 'More story.')

      expect(shown_in('Spells')).to eq ['Major Elemental', 'Wizard Base', 'Major Elemental:', '  Sleep',
                                        'Wizard Base:', '  Minor Shock']
      expect(shown_in('main')).to eq ['Story text.', 'More story.']
    end
  end

  it "keeps GemStone's Spells list out of main without a window for it" do
    receive_from_server('Story text.', *spell_list, 'More story.')

    expect(shown_in('main')).to eq ['Story text.', 'More story.']
  end

  context 'with the stream in a tab' do
    let(:layout) { "<window class='tabbed' top='0' left='0' height='4' width='60' tabs='main,moonWindow'/>" }

    it 'clears the tab whether hidden or shown, and its unread mark' do
      window = @wm.stream['moonWindow']
      receive_from_server('Story text.', moon_updates[1])
      expect(window.rows.first).to include('moonWindow*')

      receive_from_server('<clearStream id="moonWindow"/>')

      expect(shown_in('main')).to eq [' 1:main | 2:moonWindow', 'Story text.']
      window.switch_tab('moonWindow')
      expect(window.rows.drop(1)).to all(be_empty)

      receive_from_server(moon_updates[3], '<clearStream id="moonWindow"/>')
      expect(shown_in('moonWindow')).to eq [' 1:main | 2:moonWindow']
      window.switch_tab('main')
      expect(window.rows).to include('Story text.')
    end

    # After a resize a hidden tab puts off its re-wrap (LineBuffer#defer_width
    # drops its rows until it is shown): the clear must not trip on that.
    it 'replaces the update after a resize while the tab is hidden' do
      window = @wm.stream['moonWindow']
      receive_from_server(moon_updates[1])
      window.resize(4, 50)
      window.redraw_after_resize

      receive_from_server(*moon_updates.last(2))
      window.switch_tab('moonWindow')

      expect(window.rows.drop(1).reject(&:empty?)).to eq ['[k]+(9) [y]+(12) [x]+(27)']
    end
  end

  context 'with a text window shared by the stream and main' do
    let(:layout) { "<window class='text' top='0' left='0' height='3' width='60' value='main,moonWindow'/>" }

    it 'keeps the shared scrollback' do
      receive_from_server('Story text.', *moon_updates)

      expect(shown_in('main')).to eq ['Story text.', '[k]+(10) [y]+(13) [x]+(28)', '[k]+(9) [y]+(12) [x]+(27)']
    end

    it 'keeps the shared scrollback after a layout keeps the window for the stream alone' do
      receive_from_server('Story text.', moon_updates[1])
      shared = @wm.stream['moonWindow']
      LAYOUT['separate'] = REXML::Document.new(<<~XML).root
        <layout>
          <window class='text' top='0' left='0' height='3' width='60' value='moonWindow'/>
          <window class='text' top='3' left='0' height='3' width='60' value='main'/>
        </layout>
      XML
      @wm.load_layout('separate')
      expect(@wm.stream['moonWindow']).to equal(shared)

      receive_from_server(*moon_updates.last(2))

      expect(shown_in('moonWindow')).to eq ['Story text.', '[k]+(10) [y]+(13) [x]+(28)', '[k]+(9) [y]+(12) [x]+(27)']
    end
  end

  context 'with the stream in a sink' do
    let(:layout) do
      <<~XML
        <window class='text' top='0' left='0' height='3' width='60' value='main'/>
        <window class='sink' value='moonWindow'/>
      XML
    end

    it 'does nothing' do
      receive_from_server('Story text.', *moon_updates)

      expect(shown_in('main')).to eq ['Story text.']
    end
  end
end
