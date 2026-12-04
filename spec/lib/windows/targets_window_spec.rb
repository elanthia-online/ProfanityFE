# frozen_string_literal: true

# Tests the targets window (class='targets'): the creatures the character
# can fight, as TargetTracker sends them, drawn from a real layout. Most
# tests send :targets_update as the tracker does; the replay drives a real
# GemStone hunt (spec/fixtures/targets/gs_kill.xml) through the server loop.

require_relative '../../spec_helper'
require_relative '../../support/screen_replay'

RSpec.describe TargetsWindow do
  include ScreenReplay

  let(:state) { SharedState.new.tap { |s| s.skip_server_time_offset = true } }
  let(:attrs) { '' }

  before do
    stub_screen
    @saved = %w[creatureDead creatureSleeping creatureProne targetCurrent].to_h { |id| [id, PRESET[id]] }
    PRESET['creatureDead'] = ['444444', nil]
    PRESET.delete('creatureSleeping')
    PRESET.delete('creatureProne')
    PRESET.delete('targetCurrent')
    load_layout(room_window: false,
                extra: "<window class='targets' top='20' left='0' height='4' width='40' #{attrs}/>")
  end

  after do
    restore_screen
    @saved.each { |id, colors| colors ? PRESET[id] = colors : PRESET.delete(id) }
  end

  def window = @window_manager.targets['targets']

  def screen = window_rows(window) { |w, y, x| w.link_cmd_at(y, x) }

  def target(id, name, *flags, current: false, health: nil, maxhealth: nil, command: "target ##{id}", engaged: nil)
    { id: id, name: name, noun: nil, flags: flags, health: health, maxhealth: maxhealth, current: current,
      command: command, engaged: engaged }
  end

  def send_targets(*targets) = @event_bus.emit(:targets_update, targets: targets)

  def underlined?(y, x) = window.attrs_at(y, x).anybits?(Curses::A_UNDERLINE)

  it 'shows a target per row, live ones in monsterbold, dead ones in the dead preset, with their state' do
    send_targets(target('1', 'kiramon stalker', :hostile, :stunned, :prone, current: true),
                 target('2', 'kiramon myrmidon', :hostile),
                 target('3', 'kresh ravager', :hostile, :dead, :prone))

    expect(screen).to eq ['[stu] {kiramon stalker:red}', '{kiramon myrmidon:red}', '[dea] {kresh ravager:grey}']
  end

  it 'underlines the current target only' do
    send_targets(target('1', 'stalker', current: true), target('2', 'myrmidon'))

    expect(underlined?(0, 0)).to be true
    expect(underlined?(1, 0)).to be false
  end

  it 'counts the targets that do not fit' do
    send_targets(*(1..6).map { |i| target(i.to_s, "rat #{i}") })

    expect(window.rows.map(&:rstrip)).to eq ['rat 1', 'rat 2', 'rat 3', '+3 more']
  end

  it 'shows nothing for no targets' do
    send_targets(target('1', 'rat'))
    send_targets

    expect(window.rows.map(&:strip)).to all(be_empty)
  end

  it 'sends target #id for a click on a name when links are on' do
    state.blue_links = true
    send_targets(target('4536691', 'kiramon stalker', :stunned))

    expect(screen).to eq ['[stu] [kiramon stalker:red](target #4536691)']
  end

  it 'sends nothing for a click on a target without a command' do
    state.blue_links = true
    send_targets(target('1', 'jeol moradu', command: nil))

    expect(screen).to eq ['{jeol moradu:red}']
  end

  it 'starts a window built later with the list last sent' do
    send_targets(target('1', 'rat'))
    LAYOUT['later'] = REXML::Document.new(<<~XML).root
      <layout>
        <window class='text' top='0' left='0' height='20' width='80' value='main'/>
        <window class='targets' top='20' left='0' height='4' width='40' value='other'/>
      </layout>
    XML
    @window_manager.load_layout('later')

    expect(@window_manager.targets['other'].rows.first.rstrip).to eq 'rat'
  end

  it 'cuts a row to the window width' do
    send_targets(target('1', 'a very long creature name that goes on and on'))

    expect(window.rows.first.rstrip).to eq 'a very long creature name that goes on a'
  end

  context "with show-health='y'" do
    let(:attrs) { "show-health='y'" }

    it 'shows the share of health left when the game gives it' do
      send_targets(target('1', 'stalker', health: 37, maxhealth: 325), target('2', 'rat'),
                   target('3', 'ravager', :dead, health: -35, maxhealth: 750))

      expect(window.rows.map(&:rstrip).first(3)).to eq ['stalker 11%', 'rat', '[dea] ravager 0%']
    end
  end

  context "with show-engagement='y'" do
    let(:attrs) { "show-engagement='y'" }

    it 'marks the engaged targets in no other state' do
      send_targets(target('1', 'moradu', :hostile, engaged: true), target('2', 'rat', :hostile, engaged: false),
                   target('3', 'wolf', :hostile, :stunned, engaged: true))

      expect(window.rows.map(&:rstrip).first(3)).to eq ['[eng] moradu', 'rat', '[stu] wolf']
    end

    # The real GemStone hunt up to its first dropdown, when the targets are
    # the room's hostiles: GemStone doesn't say who is engaged
    it 'marks no GemStone creature engaged' do
      hunt = fixture('targets', 'gs_kill')
      receive_from_server(*hunt.take_while { |line| !line.include?('dDBTarget') })

      expect(window.rows.map(&:rstrip).reject(&:empty?)).to include('sleek black kiramon stalker')
      expect(window.rows.join).not_to include('[eng]')
    end
  end

  context "with layout='inline'" do
    let(:attrs) { "layout='inline'" }

    it 'shows the targets as one list, wrapped' do
      send_targets(target('1', 'sleek black kiramon stalker', :stunned), target('2', 'chitinous kiramon myrmidon'),
                   target('3', 'kresh ravager', :dead))

      expect(screen).to eq ['[stu] {sleek black kiramon stalker:red},', '{chitinous kiramon myrmidon:red}, [dea] {kresh:grey}',
                            '{ravager:grey}']
    end
  end

  context 'with presets for the current target and the creatures' do
    let(:attrs) { "current-preset='targetCurrent' creatures-preset='bold'" }

    before do
      PRESET['targetCurrent'] = ['00ffff', nil]
      PRESET['bold'] = ['ff00ff', nil]
    end

    after { PRESET.delete('bold') }

    it 'draws the current target in its preset and the others in the creatures preset' do
      send_targets(target('1', 'stalker', current: true), target('2', 'rat'))

      expect(screen).to eq ['{stalker:cyan}', '{rat:magenta}']
    end
  end

  it 'shows a real GemStone hunt as the game goes' do
    receive_from_server(*fixture('targets', 'gs_kill'))

    expect(screen).to eq ['{chitinous kiramon myrmidon:red}', '[stu] {sleek black kiramon stalker:red}',
                          '[stu] {sleek black kiramon stalker:red}', '+3 more']
    expect(window.targets.last(2).map { |t| t[:name] }).to eq ['sleek black kiramon stalker', 'corpulent kresh ravager']
  end

  describe '.state_label' do
    it 'names the first state set, three letters long' do
      expect(described_class.state_label(%i[hostile prone stunned])).to eq 'stu'
      expect(described_class.state_label(%i[hostile ascended])).to be_nil
    end
  end
end
