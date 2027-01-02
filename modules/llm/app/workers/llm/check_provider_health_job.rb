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
  class CheckProviderHealthJob < ApplicationJob
    include GoodJob::ActiveJobExtensions::Concurrency

    RETRY_AFTER = 30.minutes

    # A refresh and a waiting retry have keys of their own, so that neither
    # drops a check an administrator starts for the same provider.
    good_job_control_concurrency_with(enqueue_limit: 1, perform_limit: 1,
                                      key: -> { "#{self.class.name}-#{arguments.first}#{key_suffix}" })

    # unattended_attempt is 1 for a check no administrator started and waits
    # for, and 2 for its only retry.
    def perform(inference_provider_id, deep: true, refresh_models: false, unattended_attempt: nil)
      provider = InferenceProvider.find_by(id: inference_provider_id)
      return if provider.nil?

      LlmConnections::RefreshModelsService.new(provider).call if refresh_models
      provider.deep_health_check = deep
      report = Llm::Validators::ConnectionValidator.new(provider).call
      report.save!

      retry_later(provider, deep:, refresh_models:) if unattended_attempt == 1 && report.unhealthy?
    end

    private

    def retry_later(provider, **)
      self.class.set(wait: RETRY_AFTER, priority:).perform_later(provider.id, **, unattended_attempt: 2)
    end

    def key_suffix
      options = arguments.last.is_a?(Hash) ? arguments.last : {}

      "#{'-refresh' if options[:refresh_models].present?}#{'-retry' if options[:unattended_attempt] == 2}"
    end
  end
end
