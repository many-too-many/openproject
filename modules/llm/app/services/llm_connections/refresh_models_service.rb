# frozen_string_literal: true

#-- copyright
# OpenProject is an open source project management software.
# Copyright (C) the OpenProject GmbH
#
# This program is free software; you can redistribute it and/or
# modify it under the terms of the GNU General Public License version 3.
#
# OpenProject is a fork of ChiliProject, which is a fork of Redmine. The copyright follows:
# Copyright (C) 2006-2013 Jean-Philippe Lang
# Copyright (C) 2010-2013 the ChiliProject Team
#
# This program is free software; you can redistribute it and/or
# modify it under the terms of the GNU General Public License
# as published by the Free Software Foundation; either version 2
# of the License, or (at your option) any later version.
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
#
# You should have received a copy of the GNU General Public License
# along with this program. If not, see <https://www.gnu.org/licenses/>.
#
# See COPYRIGHT and LICENSE files for more details.
#++

module LlmConnections
  # Fetches and stores the model list of a provider and probes the models that
  # are likely to embed. Never raises for a server or database failure: the
  # outcome is left on the provider, for the health report built afterwards.
  class RefreshModelsService
    def initialize(provider)
      @provider = provider
    end

    def call
      provider.model_refresh = refresh
      fetch_store_and_probe if configured?

      refresh
    end

    private

    attr_reader :provider

    def refresh
      @refresh ||= Llm::ModelRefresh.new
    end

    def fetch_store_and_probe
      provider.model_listing = refresh.listing = Llm::ModelListing.fetch(provider)

      probe if refresh.listing.success? && store
    end

    def configured?
      Llm::Validators::ConfigurationValidator.call(provider).non_failure?
    end

    def store
      result = SyncModelsService.new(provider, listing: refresh.listing).call
      return true if result.success?

      # A rolled-back write leaves its values on the record in memory, and the
      # report is built from that record.
      provider.reload
      refresh.store_error = result.result
      false
    end

    def probe
      refresh.probed = DetectCapabilitiesService.new(provider).detect_likely_embedding_models.result
    rescue StandardError => e
      refresh.probe_error = e
      log_probe_error(e)
    end

    def log_probe_error(error)
      Rails.logger.error do
        "LLM capability detection failed for provider #{provider.id}: #{error.class}\n" \
          "#{Rails.backtrace_cleaner.clean(Array(error.backtrace)).join("\n")}"
      end
    end
  end
end
