Rails.application.routes.draw do
  root "pages#index"
  # The App Store listing and the app link to these two, so don't move them.
  get "privacy", to: "pages#privacy"
  get "support", to: "pages#support"

  namespace :api, path: "v1", module: "api/v1" do
    get "latest", to: "latest#show", format: true, constraints: { format: :json }
    get "bay", to: "bay#show", format: true, constraints: { format: :json }
    get "days/:date", to: "days#show", format: true, constraints: { format: :json, date: /\d{4}-\d{2}-\d{2}/ }
  end
end
