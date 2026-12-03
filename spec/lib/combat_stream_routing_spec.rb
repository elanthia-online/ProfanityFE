# frozen_string_literal: true

# Tests where text shows up after a combat stream block closes. While a combat
# block is open, a line carrying an unrecognized tag (such as DragonRealms'
# <crtrStatus/>) is kept in the combat window; once the block closes, such lines
# belong in main again. The lines below are driven through the real server loop
# into real windows built from layout XML, and the assertions are on what each
# window shows.

require_relative '../spec_helper'
require 'rexml/document'
require_relative '../../lib/game_text_processor'
require_relative '../../lib/shared_state'
require_relative '../../lib/window_manager'

RSpec.describe 'Combat stream routing' do
  let(:event_bus) { EventBus.new }
  let(:state) { SharedState.new.tap { |s| s.skip_server_time_offset = true } }
  let(:layout) do
    <<~XML
      <window class='text' top='0' left='0' height='3' width='60' value='main'/>
      <window class='text' top='3' left='0' height='3' width='60' value='combat'/>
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

  it 'shows a creature line in main after the combat block closes with <popStream id="combat" />' do
    receive_from_server('<pushStream id="combat"/>You swing at a rat.',
                        '<popStream id="combat" />',
                        '<crtrStatus exist="1" hostile="1"/>A rat arrives.')

    expect(shown_in('combat')).to eq ['You swing at a rat.']
    expect(shown_in('main')).to eq ['A rat arrives.']
  end

  it 'shows a creature line in main after the combat block closes with a bare <popStream/>' do
    receive_from_server('<pushStream id="combat"/>You swing at a rat.',
                        '<popStream/>',
                        '<crtrStatus exist="1" hostile="1"/>A rat arrives.')

    expect(shown_in('combat')).to eq ['You swing at a rat.']
    expect(shown_in('main')).to eq ['A rat arrives.']
  end

  it 'replaces the target list and clears it when there are no targets' do
    update = '<clearStream id="combat"/><pushStream id="combat"/>'
    receive_from_server('Story text.', "#{update}A rat, a goblin<popStream/>", "#{update}A goblin<popStream/>")

    expect(shown_in('combat')).to eq ['A goblin']
    expect(@wm.stream['combat'].buffer.map(&:first)).to eq ['A goblin']

    allow(Curses).to receive(:doupdate).and_call_original
    receive_from_server("#{update} <popStream/>")

    expect(shown_in('combat')).to be_empty
    expect(shown_in('main')).to eq ['Story text.']
    expect(Curses).to have_received(:doupdate)
  end

  context 'with a tabbed target list' do
    let(:layout) { "<window class='tabbed' top='0' left='0' height='4' width='60' tabs='main,combat'/>" }

    it 'replaces targets after resizing the window while combat is hidden' do
      window = @wm.stream['combat']
      receive_from_server('<pushStream id="combat"/>A rat<popStream/>')
      window.resize(4, 50)
      window.redraw_after_resize

      receive_from_server('<clearStream id="combat"/><pushStream id="combat"/>A goblin<popStream/>')
      window.switch_tab('combat')

      expect(window.rows.drop(1).reject(&:empty?)).to eq ['A goblin']
    end

    it 'keeps a remote URL in the main tab when targets refresh' do
      state.remote_url = true
      window = @wm.stream['combat']
      window.switch_tab('combat')

      receive_from_server('<LaunchURL src="/dr"/>',
                          '<clearStream id="combat"/><pushStream id="combat"/>A goblin<popStream/>')
      window.switch_tab('main')

      expect(window.rows).to include(' * LaunchURL: https://www.play.net/dr')
    end

    it 'clears the combat tab whether hidden or visible' do
      window = @wm.stream['combat']
      receive_from_server('Story text.', '<pushStream id="combat"/>A rat<popStream/>')
      expect(window.rows.first).to include('combat*')

      receive_from_server('<clearStream id="combat"/>')

      expect(shown_in('main')).to eq [' 1:main | 2:combat', 'Story text.']
      window.switch_tab('combat')
      expect(window.rows.drop(1)).to all(be_empty)

      receive_from_server('<pushStream id="combat"/>A goblin<popStream/>', '<clearStream id="combat"/>')
      expect(shown_in('combat')).to eq [' 1:main | 2:combat']
      window.switch_tab('main')
      expect(window.rows).to include('Story text.')
    end
  end

  context 'with a text window shared by combat and main' do
    let(:layout) { "<window class='text' top='0' left='0' height='3' width='60' value='main,combat'/>" }

    it 'keeps the shared scrollback when the combat stream is cleared' do
      receive_from_server('Story text.', '<pushStream id="combat"/>A rat<popStream/>', '<clearStream id="combat"/>')

      expect(shown_in('main')).to eq ['Story text.', 'A rat']
    end

    it 'keeps the shared scrollback after the layout reuses the pane for combat alone' do
      receive_from_server('Story text.', '<pushStream id="combat"/>A rat<popStream/>')
      shared = @wm.stream['combat']
      LAYOUT['separate'] = REXML::Document.new(<<~XML).root
        <layout>
          <window class='text' top='0' left='0' height='3' width='60' value='combat'/>
          <window class='text' top='3' left='0' height='3' width='60' value='main'/>
        </layout>
      XML
      @wm.load_layout('separate')
      expect(@wm.stream['combat']).to equal(shared)

      receive_from_server('<clearStream id="combat"/><pushStream id="combat"/>A goblin<popStream/>')

      expect(shown_in('combat')).to eq ['Story text.', 'A rat', 'A goblin']
    end
  end
end
