# frozen_string_literal: true

# The App Store listing and the app link to these pages, so their addresses can't change.
RSpec.describe "Website pages" do
  it "has a privacy policy that names the services that receive data" do
    get "/privacy"
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("GitHub", "YouTube", "Apple")
  end

  it "has a support page with a way to contact us" do
    get "/support"
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("https://github.com/bensheldon/aquatic-park/issues/new", "mailto:bensheldon@gmail.com", 'href="privacy"')
  end

  # The links are relative because the site is published under /aquatic-park/.
  { "/" => "Aquatic Park", "/support" => "Support", "/privacy" => "Privacy" }.each do |path, current|
    it "has a navbar on #{path} that links to all three pages and marks the current one" do
      get path
      links = Nokogiri::HTML(response.body).css("nav a")
      expect(links.map { [_1.text, _1["href"]] }).to eq([["Aquatic Park", "./"], ["Support", "support"], ["Privacy", "privacy"]])
      expect(links.select { _1["aria-current"] == "page" }.map(&:text)).to eq([current])
    end
  end
end
