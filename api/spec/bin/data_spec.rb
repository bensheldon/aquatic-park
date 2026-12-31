# frozen_string_literal: true

# Runs a copy of bin/data in a clone of a throwaway repository, so the real `data` branch is never touched.
RSpec.describe "bin/data" do
  let(:tmp) { Pathname.new(Dir.mktmpdir).realpath }
  let(:origin) { tmp.join("origin.git") }
  let(:api) { tmp.join("clone/api") }
  let(:data) { api.join("data") }
  let(:env) do
    { "PATH" => "#{tmp.join("fake")}:#{ENV.fetch("PATH")}", "GIT_CONFIG_GLOBAL" => File::NULL,
      "GIT_AUTHOR_NAME" => "Test", "GIT_AUTHOR_EMAIL" => "test@example.com",
      "GIT_COMMITTER_NAME" => "Test", "GIT_COMMITTER_EMAIL" => "test@example.com" }
  end

  before do
    sh "git init --quiet --bare -b main #{origin}"
    sh "git -C #{origin} config uploadpack.allowFilter true"
    sh "git clone --quiet file://#{origin} #{tmp}/clone"
    commit(tmp.join("clone"), "main", "README.md")
    api.join("bin").mkpath
    FileUtils.cp(Rails.root.join("bin/data"), api.join("bin/data"))
    fake_sleep("")
  end

  after { FileUtils.rm_rf(tmp) }

  def sh(command)
    out, status = Open3.capture2e(env, command)
    raise "#{command}: #{out}" unless status.success?
    out
  end

  # Each wait between tries runs this instead, and is counted.
  def fake_sleep(script)
    tmp.join("fake").mkpath
    tmp.join("fake/sleep").write("#!/bin/sh\necho waited >> #{tmp}/waits\n#{script}\n")
    tmp.join("fake/sleep").chmod(0o755)
  end

  def waits = tmp.join("waits").exist? ? tmp.join("waits").readlines.size : 0

  def commit(repo, branch, file)
    repo.join(file).dirname.mkpath
    repo.join(file).write("stored\n")
    sh "git -C #{repo} add --all && git -C #{repo} commit --quiet -m Test && git -C #{repo} push --quiet origin HEAD:refs/heads/#{branch}"
  end

  def store_data(branch = "data")
    sh "git clone --quiet file://#{origin} #{tmp}/writer"
    commit(tmp.join("writer"), branch, "sources/noaa-tide-hilo/2026-12.jsonl")
  end

  def run(*args) = Open3.capture2e(env, api.join("bin/data").to_s, *args)

  it "checks out the stored data" do
    store_data
    out, status = run("--create")
    expect(status).to be_success, out
    expect(data.join("sources/noaa-tide-hilo/2026-12.jsonl").read).to eq "stored\n"
    expect(waits).to eq 0
  end

  it "stops, without starting a new branch, when GitHub can't be reached" do
    store_data
    origin.rename(tmp.join("away.git"))
    out, status = run("--create")
    expect(status).not_to be_success
    expect(out).to include("Couldn't reach origin")
    expect(data).not_to exist
    expect(waits).to eq 3
  end

  it "tries again after a brief failure" do
    store_data
    origin.rename(tmp.join("away.git"))
    fake_sleep("mv #{tmp}/away.git #{origin}")
    out, status = run("--create")
    expect(status).to be_success, out
    expect(data.join("sources/noaa-tide-hilo/2026-12.jsonl")).to exist
    expect(waits).to eq 1
  end

  it "starts a new branch when GitHub says there isn't one, even if another branch's name ends in /data" do
    store_data("someone/data")
    out, status = run("--create")
    expect(status).to be_success, out
    expect(sh("git -C #{data} symbolic-ref HEAD").strip).to eq "refs/heads/data"
    expect(data.children.map { _1.basename.to_s }).to eq [".git"]
    expect(waits).to eq 0
  end

  it "only makes an empty folder without --create" do
    _, status = run
    expect(status).to be_success
    expect(data.children).to be_empty
  end
end
