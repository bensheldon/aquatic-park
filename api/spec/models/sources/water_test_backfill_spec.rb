# frozen_string_literal: true

require "rake"

RSpec.describe Sources::WaterTestBackfill do
  let(:dir) { Pathname.new(Dir.mktmpdir) }
  let(:now) { Time.utc(2026, 12, 28, 21) }

  before do
    allow(Sources).to receive(:path).and_return(dir)
    git("init", "--quiet")
  end

  after { FileUtils.rm_rf(dir) }

  def git(*args) = system("git", "-C", dir.to_s, "-c", "user.name=t", "-c", "user.email=t@example.com", "-c", "commit.gpgsign=false", *args, exception: true)

  # Commits what the hourly job stored before it kept report times.
  def commit(source, at, points)
    file = Sources.folder(source).join("2026-12.jsonl")
    FileUtils.mkdir_p(file.dirname)
    file.write(points.map { JSON.generate({ "series" => "samples" }.merge(_1)) + "\n" }.join)
    Sources.write(Sources.folder(source).join("status.json"), { "source" => source, "lastSuccess" => at })
    git("add", "--all")
    git("commit", "--quiet", "-m", at)
  end

  def point(day, value) = { "t" => day, "value" => value, "over" => false, "kind" => "measured" }
  def row(day, value, created) = { "sample_date" => "#{day}T00:00:00.000", "data" => value, ":created_at" => created }
  def run(rows, apply: true) = described_class.run(JSON.generate(rows), now, apply: apply)
  def stored(source) = Sources.read(source, from: Time.utc(2020))["samples"].index_by { _1["t"] }

  it "takes the first time a result was seen from the data branch's history, unless it was there from the start" do
    commit("bwtf-surfrider", "2026-12-20T20:56:00Z", [point("2026-12-10", 10.0)])
    commit("bwtf-surfrider", "2026-12-20T21:56:00Z", [point("2026-12-10", 10.0)])
    commit("bwtf-surfrider", "2026-12-20T22:56:00Z", [point("2026-12-10", 10.0), point("2026-12-19", 20.0)])
    run([])
    expect(stored("bwtf-surfrider").slice("2026-12-10", "2026-12-19")).to eq("2026-12-10" => point("2026-12-10", 10.0),
                                           "2026-12-19" => point("2026-12-19", 20.0).merge("firstSeenAt" => "2026-12-20T22:56:00Z",
                                                                                          "notSeenAt" => "2026-12-20T21:56:00Z"))
  end

  it "reads the hourly snapshots in raw/ too, with their times sampled" do
    { "2025Z" => ["2026-12-01", "12:20"], "2056Z" => ["2026-12-12", "09:15"] }.each do |hour, (day, time)|
      file = dir.join("raw/2026/12/13/#{hour}/bwtf-surfrider.json")
      FileUtils.mkdir_p(file.dirname)
      file.write(JSON.generate("sites" => [{ "key" => Sources::Fetch::BEACH, "date" => day, "time" => time, "value" => 10.0 }]))
    end
    commit("bwtf-surfrider", "2026-12-17T02:56:00Z", [point("2026-12-01", 10.0), point("2026-12-12", 10.0)])
    run([])
    expect(stored("bwtf-surfrider")["2026-12-01"]).to eq point("2026-12-01", 10.0).merge("sampledAt" => "2026-12-01T20:20:00Z")
    expect(stored("bwtf-surfrider")["2026-12-12"]).to include("sampledAt" => "2026-12-12T17:15:00Z", "firstSeenAt" => "2026-12-13T20:56:00Z",
                                                              "notSeenAt" => "2026-12-13T20:25:00Z")
  end

  it "trusts the source's own time over the history, unless the result had already been seen" do
    commit("datasf-entero", "2026-12-20T00:56:00Z", [point("2026-12-14", "<10")])
    commit("datasf-entero", "2026-12-23T07:56:00Z", [point("2026-12-14", "<10"), point("2026-12-20", "10"), point("2026-12-21", "52")])
    run([row("2026-12-21", "52", "2026-12-23T07:04:17.431Z"), row("2026-12-20", "10", "2026-12-25T07:00:00Z")])
    expect(stored("datasf-entero")["2026-12-21"]).to eq point("2026-12-21", "52").merge("addedAt" => "2026-12-23T07:04:17Z")
    expect(stored("datasf-entero")["2026-12-20"]).to include("firstSeenAt" => "2026-12-23T07:56:00Z")
  end

  it "takes Surfrider's own publication times from its page, and keeps when we first saw the result" do
    commit("bwtf-surfrider", "2026-12-27T21:55:59Z", [point("2026-12-24", 10.0)])
    commit("bwtf-surfrider", "2026-12-27T22:55:55Z", [point("2026-12-24", 10.0), point("2026-12-26", 384.0)])
    run([])
    expect(stored("bwtf-surfrider")["2026-12-26"]).to include("sampledAt" => "2026-12-26T20:30:00Z", "publishedAt" => "2026-12-27T22:55:43Z",
                                                              "firstSeenAt" => "2026-12-27T22:55:55Z", "notSeenAt" => "2026-12-27T21:55:59Z")
  end

  it "stores when a correction was seen" do
    commit("bwtf-surfrider", "2026-12-20T20:56:00Z", [point("2026-12-10", 10.0)])
    commit("bwtf-surfrider", "2026-12-20T21:56:00Z", [point("2026-12-10", 100.0)])
    run([])
    expect(stored("bwtf-surfrider")["2026-12-10"]).to eq point("2026-12-10", 100.0).merge("correctedAt" => "2026-12-20T21:56:00Z")
  end

  it "adds the city's older results, except on days with two values" do
    commit("datasf-entero", "2026-12-20T00:56:00Z", [point("2026-12-14", "<10")])
    result = run([row("2026-11-18", "336", "2026-11-20T07:04:00Z"), row("2024-02-20", "20", nil), row("2024-02-20", "355", nil)])
    expect(stored("datasf-entero").keys).to eq %w[2026-11-18 2026-12-14]
    expect(stored("datasf-entero")["2026-11-18"]).to include("value" => "336", "over" => true, "addedAt" => "2026-11-20T07:04:00Z")
    expect(result[:conflicting]).to eq ["2024-02-20"]
  end

  it "adds Surfrider's older results with their own times, without saying we saw them, and keeps the latest one" do
    commit("bwtf-surfrider", "2026-12-27T22:55:55Z", [point("2026-12-26", 384.0)])
    before = LatestPayload.build["quality"]["surfrider"]
    run([])
    expect(stored("bwtf-surfrider").size).to eq 29
    expect(stored("bwtf-surfrider")["2026-11-18"]).to eq("t" => "2026-11-18", "sampledAt" => "2026-11-19T00:00:00Z", "value" => 246.0, "over" => true,
                                                         "caution" => false, "stale" => true, "limit" => 104, "cautionAt" => 36, "kind" => "measured",
                                                         "publishedAt" => "2026-11-20T02:16:36Z")
    expect(LatestPayload.build["quality"]["surfrider"]).to eq before
  end

  it "changes nothing in a dry run, or when it runs again" do
    commit("datasf-entero", "2026-12-20T00:56:00Z", [point("2026-12-14", "<10")])
    rows = [row("2026-12-14", "<10", "2026-12-16T07:04:58Z"), row("2026-01-05", "31", "2026-01-07T07:03:49Z")]
    expect(run(rows, apply: false)[:changes].size).to eq 2 + described_class::SURFRIDER.size
    expect(stored("datasf-entero")).to eq("2026-12-14" => point("2026-12-14", "<10"))
    expect(run(rows)[:changes].size).to eq 2 + described_class::SURFRIDER.size
    expect(run(rows)[:changes]).to eq []
  end

  it "refuses a checkout without the whole history, where first-seen times would be wrong" do
    commit("datasf-entero", "2026-12-20T00:56:00Z", [point("2026-12-14", "<10")])
    dir.join(".git/shallow").write(IO.popen(["git", "-C", dir.to_s, "rev-parse", "HEAD"], &:read))
    expect { run([]) }.to raise_error(/whole history/)
  end

  it "prints each change, and says that a dry run wrote nothing" do
    Rails.application.load_tasks unless Rake::Task.task_defined?("data:backfill_water_tests")
    commit("datasf-entero", "2026-12-20T00:56:00Z", [point("2026-12-14", "<10")])
    stub_request(:get, /data\.sf\.gov/).to_return(body: JSON.generate([row("2026-12-14", "<10", "2026-12-16T07:04:58Z")]))
    expect { Rake::Task["data:backfill_water_tests"].execute }.to output(/2026-12-14.*2026-12-16T07:04:58Z.*Dry run/m).to_stdout
    expect(stored("datasf-entero")["2026-12-14"]).not_to have_key("addedAt")
  end
end
