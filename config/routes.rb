# frozen_string_literal: true

Rails.application.routes.draw do
  resources 'pipeline_work_in_progress', only: :show

  get '/health' => 'rails/health#show', :as => :rails_health_check

  scope 'search', controller: :search do
    get '/', action: :new, as: :search
    post '/', action: :create, as: :perform_search
    get '/ongoing_plates', action: :ongoing_plates
    get '/ongoing_tubes', action: :ongoing_tubes
    # TODO: do we need to add ongoing_tube_racks here?
    post '/qcables', action: :qcables, as: :qcables_search
  end

  resource :sessions, only: %i[create destroy] do
    # Also map logout to destroy
    get 'logout', action: :destroy
  end

  # Robots help us batch work up by function, rather than plate
  resources :robots, controller: :robots do
    member do
      post 'start'
      post 'verify'
    end
  end

  resources :print_jobs, only: [:create]

  resources :qcables, controller: :tag_plates, only: [:show]

  resources :plates, controller: :plates do
    collection do
      get 'find_project_by_id', action: :find_project_by_id
    end
    resources :child_plate_creations, controller: :plate_creation do
      post :scan_tag_plate, on: :collection
    end
    resources :child_tube_creations, controller: :tube_creation
    resources :child_tube_rack_creations, controller: :tube_rack_creation
    resources :qc_files
    resources :exports, only: :show
    resources :work_completions, only: :create, module: :plates
    resources :tag_layouts, only: %i[new create], module: :plates
  end

  post '/fail_wells/:id', controller: :plates, action: 'fail_wells', as: :fail_wells
  post '/process_mark_under_represented_wells/:id',
       controller: :plates,
       action: 'process_mark_under_represented_wells',
       as: :process_mark_under_represented_wells

  resources :qc_files, only: :show

  resources :tubes, controller: :tubes do
    resources :child_plate_creations, controller: :plate_creation
    resources :child_tube_creations, controller: :tube_creation
    resources :child_tube_rack_creations, controller: :tube_rack_creation
    resources :qc_files, controller: :qc_files
    resources :tubes_exports, only: :show, module: :tubes
    resources :work_completions, only: :create, module: :tubes
  end

  resources :validate_paired_tubes, only: :index, module: :tubes

  resources :tube_racks, controller: :tube_racks do
    resources :child_plate_creations, controller: :plate_creation
    resources :qc_files, controller: :qc_files
    resources :tube_racks_exports, only: :show, module: :tube_racks
    # TODO: need to add work completion code for tube racks
    # resources :tube_rack_work_completions, only: :create, module: :tube_racks
  end

  # Add redirect to handle bookmarks and in-progress work.
  # These routes were changed as part of the SS API v2 migration.

  # Redirect labware page routes for any HTTP request type
  match '/limber_plates(/*all)', to: redirect(path: '/plates/%{all}'), via: :all
  match '/limber_tubes(/*all)', to: redirect(path: '/tubes/%{all}'), via: :all
  match '/limber_tube_racks(/*all)', to: redirect(path: '/tube_racks/%{all}'), via: :all
  match '/limber_qcables(/*all)', to: redirect(path: '/qcables/%{all}'), via: :all

  # Redirect labware creation routes for any HTTP request type
  # rubocop:disable Layout/LineLength
  match '/plates/:id/plates(/*all)',         to: redirect(path: '/plates/%{id}/child_plate_creations/%{all}'),          via: :all
  match '/plates/:id/tubes(/*all)',          to: redirect(path: '/plates/%{id}/child_tube_creations/%{all}'),           via: :all
  match '/plates/:id/tube_racks(/*all)',     to: redirect(path: '/plates/%{id}/child_tube_rack_creations/%{all}'),      via: :all
  match '/tubes/:id/plates(/*all)',          to: redirect(path: '/tubes/%{id}/child_plate_creations/%{all}'),           via: :all
  match '/tubes/:id/tubes(/*all)',           to: redirect(path: '/tubes/%{id}/child_tube_creations/%{all}'),            via: :all
  match '/tubes/:id/tube_racks(/*all)',      to: redirect(path: '/tubes/%{id}/child_tube_rack_creations/%{all}'),       via: :all
  match '/tube_racks/:id/plates(/*all)',     to: redirect(path: '/tube_racks/%{id}/child_plate_creations/%{all}'),      via: :all
  match '/tube_racks/:id/tubes(/*all)',      to: redirect(path: '/tube_racks/%{id}/child_tube_creations/%{all}'),       via: :all
  match '/tube_racks/:id/tube_racks(/*all)', to: redirect(path: '/tube_racks/%{id}/child_tube_rack_creations/%{all}'),  via: :all
  # rubocop:enable Layout/LineLength

  # Proxies browser requests to the Sequencescape API, adding the API key server-side
  match 'sequencescape_proxy/*path', to: 'sequencescape_proxy#forward', via: %i[get post patch], format: false,
                                     as: :sequencescape_proxy

  # Printing can do individual or multiple labels
  scope 'print', controller: :barcode_labels, via: :post do
    get 'individual', action: 'individual', as: :print_individual_label
    get 'multiple', action: 'multiple', as: :print_multiple_labels
  end

  resources :pipelines, only: :index

  resources :sequencescape_submissions

  get 'pipeline_visualiser(/:id)', to: 'pipeline_visualiser#show', as: :pipeline_visualiser

  root to: 'search#new'
end
