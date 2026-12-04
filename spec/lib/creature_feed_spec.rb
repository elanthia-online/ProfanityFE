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

        creatures = events.find { |e| e[:type] == :room_creatures && e[:creatures].any? }[:creatures]
        expect(creatures.first).to eq({ text: 'a jeol moradu', name: 'jeol moradu', exist: '195652828', noun: 'moradu' })
        expect(events).to include({ type: :creature_status, exist: '195652888',
                                    flags: %i[hostile disengaged dead sleeping prone], health: nil, maxhealth: nil })
      end

      it 'names the DragonRealms creatures without ids otherwise, each once per span' do
        events = collect(:room_creatures)

        receive_from_server(*fixture('room_pipeline', 'dr_old_creatures'))

        creatures = events.find { |e| e[:creatures].any? }[:creatures]
        expect(creatures.length).to eq 6
        expect(creatures).to all(eq({ text: 'a jeol moradu', name: 'a jeol moradu', exist: nil, noun: nil }))
      end

      it 'names none for a new room, before its list comes' do
        events = collect(:room_creatures)

        receive_from_server(*fixture('room_pipeline', 'dr_rich_creatures'), *fixture('room_pipeline', 'dr_partial_components'))

        expect(events.last).to eq({ type: :room_creatures, creatures: [], partial: false })
      end

      # The component names 5 ice archons, cut short; the room's inline
      # objects line names all 16 bold creatures
      it 'names every creature of the inline line after a list cut short' do
        events = collect(:room_creatures)

        receive_from_server(*fixture('room_pipeline', 'dr_cut_short_objs'))

        lists = events.select { |e| e[:creatures].any? }
        expect(lists.map { |e| [e[:creatures].length, e[:partial]] }).to eq [[5, true], [16, false]]
      end

      # DragonRealms sends the states on the exits line, after the inline
      # line (as on a real move, spec/fixtures/targets/dr_moves.xml): the
      # whole list comes before them, so a target list pairs them with it
      it 'names them before the states on the exits line' do
        events = collect(:room_creatures, :creature_status)
        lines = fixture('room_pipeline', 'dr_cut_short_objs').map do |line|
          line == 'Obvious paths: none.' ? '<crtrStatus exist="1" hostile="1"/>Obvious paths: none.' : line
        end

        receive_from_server(*lines)

        whole = events.rindex { |e| e[:type] == :room_creatures && e[:creatures].length == 16 }
        expect(whole).to be < events.index { |e| e[:type] == :creature_status }
      end

      # A move whose room objs the game cut short (from
      # spec/fixtures/room_pipeline/dr_cut_short_objs.xml), its inline view
      # not come yet, then a real Locate of another room
      # (spec/fixtures/room_pipeline/dr_locate.xml), its objects on a line of
      # their own (as with room descriptions off) and a creature put in them
      it "names no creatures from another room's view" do
        events = collect(:room_creatures)
        arrival = fixture('room_pipeline', 'dr_cut_short_objs').take_while { |line| !line.start_with?('<resource') }
        receive_from_server("<nav rm='2114260'/>", *arrival, '<prompt time="1">&gt;</prompt>')
        before = events.length
        locate = fixture('room_pipeline', 'dr_locate').flat_map do |line|
          desc, objects = line.split(/(?=  You also see )/, 2)
          next [line] unless objects

          [desc, objects.sub('You also see ', 'You also see <pushBold/>a <a exist="9" noun="rat">rat</a><popBold/>, ')]
        end

        receive_from_server(*locate)

        expect(events.drop(before)).to be_empty
      end

      it "sends no states from another room's view" do
        events = collect(:creature_status)
        receive_from_server(*fixture('room_pipeline', 'dr_rich_creatures'))
        before = events.length
        locate = fixture('room_pipeline', 'dr_locate').map do |line|
          line.start_with?('Obvious paths:') ? %(<crtrStatus exist="9" hostile="1"/>#{line}) : line
        end

        receive_from_server(*locate, '<crtrStatus exist="10" hostile="1"/><prompt time="2">&gt;</prompt>')

        expect(events.drop(before).map { |e| e[:exist] }).to eq ['10']
      end

      # A LOOK with room descriptions on: the objects follow the description
      # on its line (spec/fixtures/room_pipeline: dr_desc_on_look,
      # dr_inline_only), and no room objs component comes
      it 'names the creatures of an objects line that follows the description' do
        { 'dr_desc_on_look' => 7, 'dr_inline_only' => 2 }.each do |name, count|
          events = collect(:room_creatures)
          lines = fixture('room_pipeline', name)
          room_id = lines.join[/roomName" \/>\[[^\]]*\] \((\d+)\)/, 1]

          receive_from_server(*(room_id ? ["<nav rm='#{room_id}'/>"] : []), *lines)

          expect(events.last[:creatures].length).to eq count
        end
      end

      # After a move that names no objects (spec/fixtures/room_pipeline/
      # dr_move_without_exits), someone's speech says "You also see", then
      # a LOOK in DR's shape with descriptions off
      it "doesn't take speech for the room's objects line" do
        events = collect(:room_creatures)
        room = '[Dark Woodlands, Rugged Trail] (2280068)'
        receive_from_server(*fixture('room_pipeline', 'dr_move_without_exits'))

        receive_from_server('Someone says, "Careful.  You also see them?"', '<prompt time="2">&gt;</prompt>',
                            %(<resource picture="0"/><style id="roomName" />#{room}),
                            '<style id=""/>  You also see <pushBold/>a jeol moradu<popBold/>.',
                            'Obvious paths: <d>north</d>, <d>down</d>.', '<prompt time="3">&gt;</prompt>')

        expect(events.last[:creatures].map { |c| c[:name] }).to eq ['a jeol moradu']
      end

      # A Lich script's command echo between the roomName and the
      # description line that holds the objects, as in a real DR log
      # ("[taskmaster]>give my outfit to ...")
      it "finds the objects after the description past a script's echo" do
        events = collect(:room_creatures)
        room = '[Andreshlew, Dock Walk] (2280068)'

        receive_from_server("<nav rm='2280068'/>", %(<resource picture="0"/><style id="roomName" />#{room}),
                            '[taskmaster]>give my outfit to clerk',
                            %(<style id=""/><preset id='roomDesc'>Crowds file off the docks.</preset>  You also see ) +
                              '<pushBold/>a dock rat<popBold/>.',
                            'Obvious paths: <d>north</d>.', '<prompt time="3">&gt;</prompt>')

        expect(events.last[:creatures].map { |c| c[:name] }).to eq ['a dock rat']
      end

      it "doesn't take a line after the room view's exits for its objects line" do
        events = collect(:room_creatures)
        room = '[Andreshlew, Dock Walk] (2280068)'

        receive_from_server("<nav rm='2280068'/>", %(<resource picture="0"/><style id="roomName" />#{room}),
                            'Obvious paths: <d>north</d>.',
                            'Someone says, "Look.  You also see <pushBold/>a ghost<popBold/>?"', '<prompt time="3">&gt;</prompt>')

        expect(events.map { |e| e[:creatures] }).to all(be_empty)
      end

      it 'names every creature after a list cut short, its objects following the description' do
        events = collect(:room_creatures)
        lines = fixture('room_pipeline', 'dr_cut_short_objs').map do |line|
          line.sub('<style id=""/>  You also see', %(<style id=""/><preset id='roomDesc'>Ice.</preset>  You also see))
        end

        receive_from_server(*lines)

        expect(events.reject { |e| e[:creatures].empty? }.map { |e| e[:creatures].length }).to eq [5, 16]
      end

      # Two rooms of one name, as with DR's room ids off: the subtitle
      # doesn't change, but the nav names another room. The move sends no
      # room objs component and, here, no objects line yet.
      it 'names none after a move to another room of the same name' do
        events = collect(:room_creatures)
        receive_from_server("<nav rm='4217405'/>", *fixture('room_pipeline', 'dr_rich_creatures'))
        subtitle = fixture('room_pipeline', 'dr_rich_creatures').grep(/streamWindow id='room'/).first

        receive_from_server("<nav rm='4217406'/>", subtitle, '<prompt time="2">&gt;</prompt>')

        expect(events.last).to eq({ type: :room_creatures, creatures: [], partial: false })
      end

      it 'keeps the creatures when the nav names the same room again' do
        events = collect(:room_creatures)
        receive_from_server("<nav rm='4217405'/>", *fixture('room_pipeline', 'dr_rich_creatures'))
        last = events.length

        receive_from_server("<nav rm='4217405'/>", '<prompt time="2">&gt;</prompt>')

        expect(events.length).to eq last
      end

      it 'names none for a new room by its subtitle, with no nav and no objects line' do
        events = collect(:room_creatures)
        receive_from_server(*fixture('room_pipeline', 'dr_rich_creatures'))
        move = fixture('room_pipeline', 'dr_partial_components').reject { |line| line.start_with?('<nav', '<style id=""/>  You also see') }

        receive_from_server(*move)

        expect(events.last).to eq({ type: :room_creatures, creatures: [], partial: false })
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
