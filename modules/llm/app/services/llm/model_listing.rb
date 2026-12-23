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

module Llm
  # The answer to one request for a provider's model list: the cards the server
  # listed, or the error the request ended in.
  class ModelListing
    # A catalogue no administrator could read through anyway, and an upper bound
    # on how many rows one unbounded response can write.
    MAX_CARDS = 2_000

    attr_reader :cards, :server_flavor, :error

    def self.fetch(provider)
      adapter = Llm::Adapters.for(provider)

      new(cards: adapter.models, server_flavor: adapter.server_flavor, provider:)
    rescue Llm::Errors::Error => e
      new(error: e, provider:)
    end

    def initialize(provider:, cards: [], server_flavor: nil, error: nil)
      @provider = provider
      @cards = capped(storable(cards))
      @server_flavor = server_flavor
      @error = error
    end

    def success? = error.nil?

    def model_ids = cards.map { |card| card.fetch(:id) }

    private

    attr_reader :provider

    def storable(cards)
      oversized, fitting = cards.partition { |card| card.fetch(:id).to_s.length > LlmModel::MAX_EXTERNAL_ID_LENGTH }
      return cards if oversized.empty?

      Rails.logger.warn do
        "The LLM server of provider #{provider.id} listed #{oversized.size} models with an id longer than " \
          "#{LlmModel::MAX_EXTERNAL_ID_LENGTH} characters; skipping them"
      end
      fitting
    end

    def capped(cards)
      return cards if cards.size <= MAX_CARDS

      Rails.logger.warn do
        "The LLM server of provider #{provider.id} listed #{cards.size} models; storing the first #{MAX_CARDS}"
      end
      cards.first(MAX_CARDS)
    end
  end
end
