# frozen_string_literal: true

# Every place that states ProfanityFE's version must agree. Release Please
# bumps them together (see release-please-config.json): lib/version.rb as
# the Ruby version file, the User Guide's version line by its
# x-release-please-version marker, and the manifest that records the last
# release. A version line added without the marker, or a release that
# missed a file, fails here.

require 'json'
require_relative '../spec_helper'
require_relative '../../lib/version'

RSpec.describe 'VERSION' do
  def root_file(name) = File.read(File.expand_path("../../#{name}", __dir__))

  it 'is a plain x.y.z version' do
    expect(VERSION).to match(/\A\d+\.\d+\.\d+\z/)
  end

  it "matches the User Guide's version line, which carries the release marker" do
    line = root_file('USER_GUIDE.md').lines.grep(/\A\*\*Version:\*\*/)

    expect(line).to eq ["**Version:** #{VERSION} <!-- x-release-please-version -->\n"]
  end

  it "matches the last release Release Please's manifest records" do
    expect(JSON.parse(root_file('.release-please-manifest.json'))).to eq('.' => VERSION)
  end
end
