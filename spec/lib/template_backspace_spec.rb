# frozen_string_literal: true

# Tests that every bundled template deletes a character on Backspace,
# whichever code the terminal sends for it.
#
# With keypad mode on, curses turns Backspace into KEY_BACKSPACE (263) only
# when the byte the terminal sends matches terminfo's kbs. macOS's
# xterm-256color has kbs=^H, while Terminal.app, iTerm2 and many Linux
# terminals send DEL (127, ^?), so the key arrives as a raw 127, which the
# templates call ctrl+?. A template that binds only 263 and 8 leaves
# Backspace dead on those terminals.

require 'rexml/document'
require_relative '../../lib/key_codes'
require_relative '../../lib/settings_loader'

RSpec.describe 'bundled templates Backspace' do
  templates = Dir[File.expand_path('../../templates/*.xml', __dir__)].sort

  it 'includes the templates this spec is meant to cover' do
    expect(templates.map { |t| File.basename(t) }).to include('default.xml', 'mahtra.xml', 'original.xml')
  end

  templates.each do |template|
    describe File.basename(template) do
      let(:key_action) { Hash.new { |hash, name| hash[name] = proc {} } }
      let(:key_binding) do
        allow(ProfanityLog).to receive(:write)
        binding = {}
        SettingsLoader.load(template, binding, key_action, proc {})
        binding
      end

      it 'binds DEL (127, ctrl+?) to cursor_backspace' do
        expect(key_binding[KEY_NAME['ctrl+?']]).to equal(key_action['cursor_backspace'])
      end

      it 'binds KEY_BACKSPACE (263) to cursor_backspace' do
        expect(key_binding[KEY_NAME['backspace']]).to equal(key_action['cursor_backspace'])
      end
    end
  end
end
