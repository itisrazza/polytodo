Rails.application.routes.draw do
  root "lists#index"

  get "health/live", to: "health#live"
  get "health/ready", to: "health#ready"

  get "sign-up", to: "registrations#new"
  post "sign-up", to: "registrations#create"
  get "sign-in", to: "sessions#new"
  post "sign-in", to: "sessions#create"
  delete "sign-out", to: "sessions#destroy"

  concern(:restorable) { post :restore, on: :member }

  resources :lists, only: %i[create show edit update destroy], concerns: :restorable do
    resources :todos, only: :create
    resources :members, only: %i[index update destroy], param: :user_id
    resources :invitations, only: %i[create destroy]
    resources :activity, only: :index, controller: "activity"
    resource :events, only: :show
  end
  resources :todos, only: %i[edit update destroy], concerns: :restorable
  get "invitations/:token", to: "invitations#show", as: :invitation
  post "invitations/:token", to: "invitations#accept"
  resource :trash, only: :show, controller: "trash"
  resource :settings, only: %i[show update]
  resources :api_tokens, only: %i[create destroy], path: "settings/tokens"
  resources :app_passwords, only: %i[create destroy], path: "settings/app-passwords"

  # A form with errors is shown at the address it was sent to, so refreshing asks for these.
  get "lists", to: redirect("/")
  get "todos/:id", to: redirect("/todos/%{id}/edit")
  get "settings/tokens", to: redirect("/settings")
  get "settings/app-passwords", to: redirect("/settings")

  match ".well-known/caldav", to: redirect("/dav/"), via: :all
  scope "dav", controller: "dav", format: false do
    { "" => { kind: "root" }, "principals/:user_id" => { kind: "principal" }, "calendars/:user_id" => { kind: "home" },
      "calendars/:user_id/:list_id" => {}, "calendars/:user_id/:list_id/:name" => {} }.each do |path, defaults|
      constraints(name: %r{[^/]+}) do
        %i[options propfind report get put delete].each do |method|
          match path, action: method, via: method, defaults: defaults unless method == :put && path.exclude?(":name")
        end
        match path, action: :not_allowed, via: :all
      end
    end
    match "*path", action: :missing, via: :all
  end

  namespace :api do
    namespace :v1 do
      resources :users, only: :create
      get "recommendations/today", to: "recommendations#today"
      resource :me, only: %i[show update], controller: "users"
      resources :app_passwords, only: %i[index create destroy], path: "me/app-passwords"
      resources :sessions, only: :create
      delete "sessions/current", to: "sessions#destroy"

      resources :lists, only: %i[index show create update destroy], concerns: :restorable do
        resources :todos, only: %i[index create]
        resources :members, only: %i[index update destroy], param: :user_id
        resources :invitations, only: %i[index create destroy]
        resources :activity, only: :index, controller: "activity"
        resource :events, only: :show
      end
      resources :todos, only: %i[show update destroy], concerns: :restorable
      post "invitations/:token/accept", to: "invitations#accept"
      resource :trash, only: :show, controller: "trash"
    end

    match "*path", to: "v1/base#route_not_found", via: :all
  end
end
