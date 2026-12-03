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

  it 'lists the dropdown creatures, the first one the current target' do
    tracker.dropdown(content_text: 'hive thrall,kiramon myrmidon', content_value: '#1,#2')
    tracker.settle

    expect(sent.last).to eq [
      { id: '1', name: 'hive thrall', noun: nil, flags: [], health: nil, maxhealth: nil, current: true },
      { id: '2', name: 'kiramon myrmidon', noun: nil, flags: [], health: nil, maxhealth: nil, current: false }
    ]
  end

  it 'has no current target when the first entry is no creature' do
    tracker.dropdown(content_text: 'none,hive thrall', content_value: 'target help,#1')
    tracker.settle

    expect(sent.last.map { |t| [t[:id], t[:current]] }).to eq [['1', false]]
  end

  it 'sends an empty list when the dropdown has no creature' do
    tracker.dropdown(content_text: 'hive thrall', content_value: '#1')
    tracker.settle
    tracker.dropdown(content_text: 'none', content_value: 'target help')
    tracker.settle

    expect(sent).to eq [sent.first, []]
  end

  it 'names a creature as the room does, its state and health from its crtrStatus' do
    status('1', :hostile, :stunned, health: 120)
    room(['1', 'disfigured hive thrall', 'thrall'])
    tracker.dropdown(content_text: 'hive thrall,hidden thing', content_value: '#1,#9')
    tracker.settle

    expect(sent.last.first).to include(name: 'disfigured hive thrall', noun: 'thrall', flags: %i[hostile stunned],
                                       health: 120, maxhealth: 300)
    expect(names.last).to eq 'hidden thing'
  end

  it 'lists the dead creatures of the room after the live targets' do
    room(%w[1 thrall thrall], %w[2 myrmidon myrmidon], %w[3 stalker stalker])
    status('1', :hostile, :dead)
    status('3', :hostile, :dead)
    tracker.dropdown(content_text: 'myrmidon', content_value: '#2')
    tracker.settle

    expect(names).to eq %w[myrmidon thrall stalker]
    expect(sent.last.last[:flags]).to eq %i[hostile dead]
  end

  it 'sends nothing when nothing changed' do
    tracker.dropdown(content_text: 'hive thrall', content_value: '#1')
    tracker.settle
    tracker.dropdown(content_text: 'hive thrall', content_value: '#1')
    tracker.settle

    expect(sent.length).to eq 1
    expect(pending_render).to have_received(:request_update).once
  end

  it 'asks for no screen update when no window shows targets' do
    quiet = described_class.new(event_bus: EventBus.new, pending_render: pending_render, render_wanted: -> { false })
    quiet.dropdown(content_text: 'hive thrall', content_value: '#1')
    quiet.settle

    expect(pending_render).not_to have_received(:request_update)
  end

  it 'leaves out appendages and animated objects, but not the creatures named so' do
    room(%w[1 tentacle tentacle], ['2', 'ancient kraken tentacle', 'tentacle'], %w[3 arms arms])
    tracker.dropdown(content_text: 'tentacle,ancient kraken tentacle,arms,animated sword,animated slush,claw',
                     content_value: '#1,#2,#3,#4,#5,#6')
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

  it 'decodes entities in the names' do
    entities = described_class.new(event_bus: event_bus, pending_render: pending_render,
                                   unescape: ->(text) { text.gsub('&apos;', "'") })
    entities.dropdown(content_text: 'Grimswarm&apos;s wolf', content_value: '#1')
    entities.settle

    expect(names).to eq ["Grimswarm's wolf"]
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
