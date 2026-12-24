source 'https://rubygems.org'

# Read by the buildpack to pick the production Ruby. Keep in sync with .tool-versions.
ruby '3.3.11'


# Bundle edge Rails instead: gem 'rails', github: 'rails/rails'
gem 'rails', '~> 8.1.4'
gem 'pg'
gem 'pg_search'
# Use Puma as the app server
gem 'puma', '~> 8.2'
# Build JSON APIs with ease. Read more: https://github.com/rails/jbuilder
# gem 'jbuilder', '~> 2.5'
# Use Redis adapter to run Action Cable in production
# gem 'redis', '~> 3.0'
# Use ActiveModel has_secure_password
gem 'bcrypt', '~> 3.1.7'

# Use Capistrano for deployment
# gem 'capistrano-rails', group: :development

# Use Rack CORS for handling Cross-Origin Resource Sharing (CORS), making cross-origin AJAX possible
gem 'rack-cors'
gem 'rack-attack'

gem 'active_model_serializers'

gem 'redcarpet'
gem 'github-markup'

gem 'short_id', '0.0.2'

gem 'words_counted'
gem 'rest-client'
gem 'whenever'
# json 3 rejects request bodies with duplicate keys and changes several parser
# defaults; Rails 8.1 predates it. Move up deliberately.
gem 'json', '~> 2.21'
gem 'chronic'
gem 'anthropic', '~> 1.59'

gem 'acts-as-taggable-on', '~> 13.0'

group :development, :test do
  # Call 'byebug' anywhere in the code to stop execution and get a debugger console
  gem 'byebug', platform: :mri
  gem 'rspec-rails', '~> 8.1'
  gem 'factory_bot_rails'
end

group :development do
  gem 'listen', '~> 3.5'
  # Spring speeds up development by keeping your application running in the background. Read more: https://github.com/rails/spring
  gem 'spring'
  gem 'spring-watcher-listen'
end

# Windows does not include zoneinfo files, so bundle the tzinfo-data gem
gem 'tzinfo-data', platforms: [:mingw, :mswin, :x64_mingw, :jruby]
