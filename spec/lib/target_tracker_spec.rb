# frozen_string_literal: true

# Tests TargetTracker: the creatures the character can fight, from
# GemStone's target dropdown, the creatures' <crtrStatus> and the room's
# creatures. The unit tests drive the tracker directly; the replay drives
# a real GemStone hunt (spec/fixtures/targets/gs_kill.xml, from a 2026-12
# log, the character's name replaced) through the server loop.

require_relative '../spec_helper'
require_relative '../support/screen_replay'
require_relative '../../lib/target_tracker'

RSpec.describe TargetTracker do
  let(:event_bus) { EventBus.new }
  let(:pending_render) { instance_double(PendingRender, request_update: nil) }
  let!(:tracker) { described_class.new(event_bus: event_bus, pending_render: pending_render) }
  let(:sent) { [] }

  before { event_bus.on(:targets_update) { |data| sent << data[:targets] } }

  def room(*creatures)
    event_bus.emit(:room_creatures, partial: false, creatures: creatures.map do |exist, name, noun|
      { text: "a #{name}", name: name, exist: exist, noun: noun }
    end)
  end

  def status(exist, *flags, health: nil)
    event_bus.emit(:creature_status, exist: exist, flags: flags, health: health, maxhealth: health && 300)
  end

  def names = sent.last.map { |target| target[:name] }

  it 'lists the dropdown creatures the room names, the first one the current target' do
    room(['1', 'hive thrall', 'thrall'], ['2', 'kiramon myrmidon', 'myrmidon'])
    tracker.dropdown(content_value: '#1,#2')
    tracker.settle

    expect(sent.last).to eq [
      { id: '1', name: 'hive thrall', noun: 'thrall', flags: [], health: nil, maxhealth: nil, current: true },
      { id: '2', name: 'kiramon myrmidon', noun: 'myrmidon', flags: [], health: nil, maxhealth: nil, current: false }
    ]
  end

  it 'has no current target when the first entry is no creature' do
    room(['1', 'hive thrall', 'thrall'])
    tracker.dropdown(content_value: 'target help,#1')
    tracker.settle

    expect(sent.last.map { |t| [t[:id], t[:current]] }).to eq [['1', false]]
  end

  it 'sends an empty list when the dropdown has no creature' do
    room(['1', 'hive thrall', 'thrall'])
    tracker.dropdown(content_value: '#1')
    tracker.settle
    tracker.dropdown(content_value: 'target help')
    tracker.settle

    expect(sent).to eq [sent.first, []]
  end

  it 'names a creature as the room does, its state and health from its crtrStatus' do
    status('1', :hostile, :stunned, health: 120)
    room(['1', 'disfigured hive thrall', 'thrall'])
    tracker.dropdown(content_value: '#1')
    tracker.settle

    expect(sent.last).to contain_exactly(include(name: 'disfigured hive thrall', noun: 'thrall',
                                                 flags: %i[hostile stunned], health: 120, maxhealth: 300))
  end

  # The game sends the dropdown only when its list changes, so it still
  # names creatures the character left behind (as in a real GemStone log,
  # a target kept through a dozen moves)
  it 'leaves out the dropdown creatures the room no longer names, even the current one' do
    room(%w[1 thrall thrall], %w[2 myrmidon myrmidon])
    tracker.dropdown(content_value: '#1,#2')
    tracker.settle
    room(%w[3 rat rat])
    tracker.settle

    expect(sent.last).to eq []
    room(%w[1 thrall thrall])
    tracker.settle
    expect(sent.last).to contain_exactly(include(id: '1', current: true))
  end

  it 'lists the dead creatures of the room after the live targets' do
    room(%w[1 thrall thrall], %w[2 myrmidon myrmidon], %w[3 stalker stalker])
    status('1', :hostile, :dead)
    status('3', :hostile, :dead)
    tracker.dropdown(content_value: '#2')
    tracker.settle

    expect(names).to eq %w[myrmidon thrall stalker]
    expect(sent.last.last[:flags]).to eq %i[hostile dead]
  end

  it 'sends nothing when nothing changed' do
    room(['1', 'hive thrall', 'thrall'])
    tracker.dropdown(content_value: '#1')
    tracker.settle
    tracker.dropdown(content_value: '#1')
    tracker.settle

    expect(sent.length).to eq 1
    expect(pending_render).to have_received(:request_update).once
  end

  it 'asks for no screen update when no window shows targets' do
    bus = EventBus.new
    quiet = described_class.new(event_bus: bus, pending_render: pending_render, render_wanted: -> { false })
    bus.emit(:room_creatures, partial: false, creatures: [{ text: 'a rat', name: 'rat', exist: '1', noun: 'rat' }])
    quiet.dropdown(content_value: '#1')
    quiet.settle

    expect(pending_render).not_to have_received(:request_update)
  end

  it 'leaves out appendages and animated objects, but not the creatures named so' do
    room(%w[1 tentacle tentacle], ['2', 'ancient kraken tentacle', 'tentacle'], %w[3 arms arms],
         ['4', 'animated sword', 'sword'], ['5', 'animated slush', 'slush'], %w[6 claw claw])
    tracker.dropdown(content_value: '#1,#2,#3,#4,#5,#6')
    tracker.settle

    expect(names).to eq ['ancient kraken tentacle', 'animated slush']
  end

  it "forgets the states of creatures no longer in the room or the dropdown" do
    status('1', :hostile, :dead)
    room(%w[1 thrall thrall])
    room
    room(%w[1 thrall thrall])
    tracker.settle

    expect(sent).to be_empty
  end

  describe 'on a real GemStone hunt' do
    include ScreenReplay

    let(:state) { SharedState.new.tap { |s| s.skip_server_time_offset = true } }

    before { stub_screen }
    after { restore_screen }

    def replay
      load_layout(room_window: false)
      updates = []
      @event_bus.on(:targets_update) { |data| updates << data[:targets] }
      receive_from_server(*fixture('targets', 'gs_kill'))
      updates
    end

    it 'lists the targets with the current one first, named and in the state the room gives them' do
      first = replay.first

      expect(first.map { |t| t[:name] }).to eq ['sleek black kiramon stalker'] * 4 + ['corpulent kresh ravager']
      expect(first.first).to include(id: '4536691', current: true, health: 37, maxhealth: 325,
                                     flags: %i[hostile panicked stunned prone ascended])
      expect(first.drop(1).map { |t| t[:current] }).to all(be false)
    end

    # spec/fixtures/room_pipeline/gs_move.xml, a real move, after the hunt:
    # the dropdown isn't sent again, but its creatures were left behind
    it "lists none of the last room's creatures after a move" do
      updates = replay
      receive_from_server(*fixture('room_pipeline', 'gs_move'))

      expect(updates.last).to eq []
    end

    it 'follows a newcomer, the health of every target and the deaths' do
      updates = replay

      expect(updates[1].map { |t| t[:id] }).to include('4631526')
      last = updates.last
      dead = last.select { |t| t[:flags].include?(:dead) }.map { |t| t[:name] }
      expect(dead).to eq ['sleek black kiramon stalker', 'corpulent kresh ravager']
      expect(last.last(2).map { |t| t[:name] }).to eq dead
      expect(updates.map { |list| list.find { |t| t[:id] == '4631526' }&.dig(:health) }.compact.uniq.length).to be > 1
    end
  end
end
