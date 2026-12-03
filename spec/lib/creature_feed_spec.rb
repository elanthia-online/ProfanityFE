# frozen_string_literal: true

# The room's creatures and their states go out as events with or without a
# room window, for whoever lists creatures (a target list): a room objs
# component sends :room_creatures (each bold span, with its link's id and
# noun when it has one), and each <crtrStatus> sends :creature_status (the
# flags set and, in GemStone, the health). From real lines
# (spec/fixtures/room_pipeline: gs_sanctum_tower_move, dr_rich_creatures
# with Lich as the Saga client, dr_old_creatures without) and a GemStone
# room objs component in its real shape.

require_relative '../spec_helper'
require_relative '../support/screen_replay'

RSpec.describe 'Creature feed' do
  include ScreenReplay

  let(:state) { SharedState.new.tap { |s| s.skip_server_time_offset = true } }

  before { stub_screen }
  after { restore_screen }

  def collect(*types)
    events = []
    types.each { |type| @event_bus.on(type) { |data| events << { type: type, **data } } }
    events
  end

  [true, false].each do |room_window|
    context(room_window ? 'with a room window' : 'without a room window') do
      before { load_layout(room_window: room_window) }

      it 'names the GemStone creatures of a room objs compDef, with their states' do
        events = collect(:room_creatures, :creature_status)

        receive_from_server(*fixture('room_pipeline', 'gs_sanctum_tower_move'))

        expect(events).to include(
          { type: :creature_status, exist: '559065931', flags: [:hostile], health: 240, maxhealth: 240 },
          { type: :room_creatures, partial: false,
            creatures: [{ text: 'a pale scaled shaper', name: 'pale scaled shaper', exist: '559065931', noun: 'shaper' }] }
        )
      end

      it 'names the DragonRealms creatures with their ids when Lich is the Saga client' do
        events = collect(:room_creatures, :creature_status)

        receive_from_server(*fixture('room_pipeline', 'dr_rich_creatures'))

        creatures = events.find { |e| e[:type] == :room_creatures }[:creatures]
        expect(creatures.first).to eq({ text: 'a jeol moradu', name: 'jeol moradu', exist: '195652828', noun: 'moradu' })
        expect(events).to include({ type: :creature_status, exist: '195652888',
                                    flags: %i[hostile disengaged dead sleeping prone], health: nil, maxhealth: nil })
      end

      it 'names the DragonRealms creatures without ids otherwise, each once per span' do
        events = collect(:room_creatures)

        receive_from_server(*fixture('room_pipeline', 'dr_old_creatures'))

        creatures = events.first[:creatures]
        expect(creatures.length).to eq 6
        expect(creatures).to all(eq({ text: 'a jeol moradu', name: 'a jeol moradu', exist: nil, noun: nil }))
      end

      it 'names no creatures for an empty room objs component' do
        events = collect(:room_creatures)

        receive_from_server("<component id='room objs'></component>")

        expect(events).to eq [{ type: :room_creatures, creatures: [], partial: false }]
      end

      # A GemStone room objs component in its real shape (a 2026-12 log,
      # names from the game's creatures): the dead one is still a creature.
      it 'names a dead creature, whose state comes just before it' do
        events = collect(:room_creatures, :creature_status)

        receive_from_server(
          "<component id='room objs'>  You also see<crtrStatus exist=\"2889244\" health=\"0\" maxhealth=\"300\" " \
          'hostile="1" dead="1" prone="1"/><b> <pushBold/>a <a exist="2889244" noun="sentinel">lithe veiled ' \
          'sentinel</a><popBold/></b> that appears dead.</component>'
        )

        expect(events).to eq [
          { type: :creature_status, exist: '2889244', flags: %i[hostile dead prone], health: 0, maxhealth: 300 },
          { type: :room_creatures, partial: false,
            creatures: [{ text: 'a lithe veiled sentinel', name: 'lithe veiled sentinel', exist: '2889244', noun: 'sentinel' }] }
        ]
      end
    end
  end
end
