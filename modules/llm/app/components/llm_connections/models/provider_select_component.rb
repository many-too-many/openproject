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
  module Models
    class ProviderSelectComponent < ApplicationComponent
      options provider: nil

      def call
        render(Primer::Alpha::ActionMenu.new(select_variant: :single,
                                             test_selector: "llm-models--provider-select")) do |menu|
          menu.with_show_button do |button|
            button.with_trailing_action_icon(icon: :"triangle-down")
            button_label
          end

          items.each { |label, href, active| menu.with_item(label:, href:, active:) }
        end
      end

      private

      def items
        all = [I18n.t("admin.llm_models.index.all_providers"), helpers.llm_models_path, provider.nil?]

        [all] + InferenceProvider.by_title.map do |item|
          [item.title, helpers.llm_models_path(inference_provider_id: item.id), item == provider]
        end
      end

      def button_label
        label = I18n.t("admin.llm_models.index.provider_label")

        provider ? "#{label}: #{provider.title}" : label
      end
    end
  end
end
