# frozen_string_literal: true

# The App Store listing and the app link to these pages, so their addresses can't change.
RSpec.describe "Website pages" do
  it "links to support and privacy from the home page" do
    get "/"
    expect(response.body).to include('href="support"', 'href="privacy"')
  end

  it "has a privacy policy that names the companies that receive data" do
    get "/privacy"
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Privacy policy", "GitHub", "YouTube API Services", "https://policies.google.com/privacy")
  end

  it "has a support page with a way to contact us" do
    get "/support"
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("https://github.com/bensheldon/aquatic-park/issues/new", "can’t tell you whether it’s safe to swim")
  end
end
