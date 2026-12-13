Rails.application.routes.draw do
  root "pages#index"

  namespace :api, path: "v1", module: "api/v1" do
    get "latest", to: "latest#show", format: true, constraints: { format: :json }
    get "bay", to: "bay#show", format: true, constraints: { format: :json }
  end
end
