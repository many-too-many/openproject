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
  module Validators
    # What the stored catalogue says, and what a refresh did to it.
    class ModelValidator < HealthReports::ValidatorGroup
      STALE_AFTER = 30.days
      NAMES_SHOWN = 10

      def self.key = :models

      private

      def validate
        register_checks(*checks)

        checks.each do |key|
          defaults_on_this_provider.key?(key) ? check_default(key, defaults_on_this_provider[key]) : send(key)
        end
      end

      def checks
        @checks ||= [
          (:catalogue_stored if refresh),
          :catalogue_present,
          :catalogue_fresh,
          (:catalogue_unchanged if comparable?),
          *defaults_on_this_provider.keys,
          (:embedding_probes if refresh)
        ].compact
      end

      def refresh = subject.model_refresh

      # Never interrupts: the stored list is still worth reporting on.
      def catalogue_stored
        return pass_check(:catalogue_stored) if refresh.stored?
        return skip_check(:catalogue_stored) if refresh.store_error.nil?

        add_result(:catalogue_stored,
                   HealthReport::Result.failure(:catalogue_stored, :catalogue_not_stored, nil))
      end

      def embedding_probes
        return skip_check(:embedding_probes) unless refresh.stored?
        return warn_check(:embedding_probes, :probing_failed) if refresh.probe_error

        counts = refresh.probe_counts
        return warn_check(:embedding_probes, :probes_inconclusive, context: counts) if counts[:inconclusive].positive?

        # The shared component shows the message of any result that has a code.
        code = counts[:probed].zero? ? :nothing_to_probe : :models_probed
        add_result(:embedding_probes,
                   HealthReport::Result.new(key: :embedding_probes, state: :success, code:, context: counts))
      end

      # Never a failure. A gateway may expose chat and no catalogue at all, which
      # is why models can be entered by hand in the first place.
      def catalogue_present
        return pass_check(:catalogue_present) if subject.available_model_ids.any?

        warn_check(:catalogue_present, :no_models)
      end

      def catalogue_fresh
        fetched_at = subject.last_synced_at

        if fetched_at.blank?
          warn_check(:catalogue_fresh, :catalogue_never_fetched)
        elsif fetched_at < STALE_AFTER.ago
          # Context is serialized to jsonb, so a Time has to be formatted here.
          warn_check(:catalogue_fresh, :catalogue_stale, context: { fetched_at: I18n.l(fetched_at.to_date) })
        else
          pass_check(:catalogue_fresh)
        end
      end

      # A refresh has just stored the list, and a server that did not answer has
      # nothing to compare with.
      def comparable? = refresh.nil? && subject.model_listing&.success?

      # Models entered by hand were never confirmed by the server, so their
      # absence from its list is not a change.
      def catalogue_unchanged
        added = (listed_ids - subject.available_model_ids).sort
        dropped = discovered_ids - listed_ids
        return pass_check(:catalogue_unchanged) if added.empty? && dropped.empty?

        warn_check(:catalogue_unchanged, change_code(added, dropped), context: change_context(added, dropped))
      end

      def listed_ids
        @listed_ids ||= subject.model_listing.model_ids.map(&:to_s).uniq
      end

      def discovered_ids
        subject.models.active.discovered.by_identifier.pluck(:external_id)
      end

      def change_context(added, dropped)
        { new_count: added.size, new_models: names(added),
          dropped_count: dropped.size, dropped_models: names(dropped) }
      end

      def change_code(added, dropped)
        return :catalogue_changed if added.any? && dropped.any?

        added.any? ? :catalogue_grown : :catalogue_shrunk
      end

      # Context is serialized to jsonb, so the list has to be worded here.
      def names(model_ids)
        shown = model_ids.first(NAMES_SHOWN).join(", ")
        hidden = model_ids.size - NAMES_SHOWN

        hidden.positive? ? I18n.t("llm.health_checks.and_more", names: shown, count: hidden) : shown
      end

      # A default is a single model, so only the report of the provider offering
      # it can say anything about it.
      def defaults_on_this_provider
        @defaults_on_this_provider ||= begin
          connection = LlmConnection.current

          { default_chat_model: connection.default_chat_model,
            default_embedding_model: connection.default_embedding_model }
            .select { |_, llm_model| llm_model&.inference_provider_id == subject.id }
        end
      end

      def check_default(key, llm_model)
        return pass_check(key) if llm_model.active?

        warn_check(key, :default_model_missing, context: { model: llm_model.external_id })
      end
    end
  end
end
