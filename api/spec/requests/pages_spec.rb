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
end
