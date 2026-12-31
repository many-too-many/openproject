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

require "spec_helper"
require_module_spec_helper

RSpec.describe Llm::CheckProviderHealthJob, :llm_server_helpers, :webmock,
               with_flag: { llm_connection: true }, with_settings: { llm_features_enabled: true } do
  let(:base_url) { "https://example.com/v1" }
  let!(:provider) { create(:inference_provider, :with_models, base_url:, default_chat_model_identifier: "qwen3.6-27b") }

  before do
    mock_llm_models_response(base_url)
    mock_llm_chat_response(base_url)
  end

  it "stores a full report, with the completion an administrator asks for" do
    expect { described_class.perform_now(provider.id) }.to change(provider.health_reports, :count).by(1)

    expect(WebMock).to have_requested(:post, "#{base_url}/chat/completions").once
    expect(Llm::Validators::ConnectionValidator.report_kind(provider.latest_health_report)).to eq(:full)
  end

  it "leaves another provider alone" do
    other = create(:inference_provider, :with_models, base_url: "https://other.example/v1")

    described_class.perform_now(provider.id)

    expect(other.health_reports).to be_empty
  end

  it "does nothing once the provider is gone" do
    expect { described_class.perform_now(0) }.not_to change(HealthReport, :count)
  end

  it "lets an unexpected error fail the job" do
    allow(Llm::Validators::ConnectionValidator).to receive(:new).and_raise("unexpected")

    expect { described_class.perform_now(provider.id) }.to raise_error("unexpected")
  end

  context "without the deep check, as the schedule runs it" do
    it "does not spend a completion" do
      described_class.perform_now(provider.id, deep: false)

      expect(WebMock).not_to have_requested(:post, "#{base_url}/chat/completions")
      expect(Llm::Validators::ConnectionValidator.report_kind(provider.latest_health_report)).to eq(:without_inference)
    end

    it "still reports what the free checks found" do
      described_class.perform_now(provider.id, deep: false)

      expect(provider.latest_health_report.group("server").result_for("reachable").state).to eq(:success)
    end
  end

  context "when nobody started the check" do
    it "tries a failed check once more, half an hour later and as the same check" do
      mock_llm_models_response(base_url, timeout: true)

      expect { described_class.perform_now(provider.id, deep: false, refresh_models: true, unattended_attempt: 1) }
        .to have_enqueued_job(described_class)
        .with(provider.id, deep: false, refresh_models: true, unattended_attempt: 2)
        .at(a_value_within(1.minute).of(30.minutes.from_now))
    end

    it "does not try a failed retry again" do
      mock_llm_models_response(base_url, timeout: true)

      expect { described_class.perform_now(provider.id, deep: false, unattended_attempt: 2) }
        .not_to have_enqueued_job(described_class)
    end

    it "does not retry a check without a failure" do
      expect { described_class.perform_now(provider.id, deep: false, unattended_attempt: 1) }
        .not_to have_enqueued_job(described_class)
      expect(provider.latest_health_report).not_to be_unhealthy
    end

    it "keeps a waiting retry from dropping a check an administrator starts" do
      keys = [{}, { unattended_attempt: 1 }, { unattended_attempt: 2 }, { refresh_models: true, unattended_attempt: 2 }]
               .map { |options| described_class.new(provider.id, **options).good_job_concurrency_key }

      expect(keys).to eq(["Llm::CheckProviderHealthJob-#{provider.id}",
                          "Llm::CheckProviderHealthJob-#{provider.id}",
                          "Llm::CheckProviderHealthJob-#{provider.id}-retry",
                          "Llm::CheckProviderHealthJob-#{provider.id}-refresh-retry"])
    end
  end

  context "when an administrator started the check" do
    it "does not retry a failed check" do
      mock_llm_models_response(base_url, timeout: true)

      expect { described_class.perform_now(provider.id) }.not_to have_enqueued_job(described_class)
      expect(provider.latest_health_report).to be_unhealthy
    end
  end

  context "when it refreshes the model list" do
    let!(:provider) { create(:inference_provider, base_url:) }

    before { mock_llm_embeddings_response(base_url) }

    def result_for(group, key) = provider.latest_health_report.group(group)&.result_for(key)

    it "stores the list and reports on it alone, without an inference request" do
      list_request = mock_llm_models_response(base_url)

      described_class.perform_now(provider.id, deep: false, refresh_models: true)

      expect(list_request).to have_been_made.once
      expect(provider.available_model_ids).to contain_exactly("qwen3.6-27b", "bge-m3")
      expect(WebMock).not_to have_requested(:post, "#{base_url}/chat/completions")
      expect(provider.latest_health_report.results.map(&:key)).to eq(%w[configuration server models])
      expect(result_for("models", "catalogue_stored").state).to eq(:success)
    end

    it "says how the probing ended" do
      described_class.perform_now(provider.id, deep: false, refresh_models: true)

      expect(result_for("models", "embedding_probes"))
        .to have_attributes(state: :success, code: "models_probed",
                            context: { "probed" => 1, "embedding" => 1, "not_embedding" => 0, "inconclusive" => 0 })
      expect(provider.embedding_model_ids).to eq(["bge-m3"])
    end

    it "runs every group for a new provider, the inference request after the probes" do
      described_class.perform_now(provider.id, refresh_models: true)

      expect(provider.latest_health_report.results.map(&:key)).to eq(%w[configuration server inference models features])
      expect(WebMock).to(have_requested(:post, "#{base_url}/chat/completions")
        .with { |request| JSON.parse(request.body)["model"] == "qwen3.6-27b" })
    end

    it "stores nothing and reports the failure when the server does not answer" do
      mock_llm_models_response(base_url, timeout: true)

      described_class.perform_now(provider.id, deep: false, refresh_models: true)

      expect(provider.models).to be_empty
      expect(result_for("server", "reachable")).to have_attributes(state: :failure, code: "request_timed_out")
      expect(result_for("models", "catalogue_stored").state).to eq(:skipped)
      expect(result_for("models", "embedding_probes").state).to eq(:skipped)
    end

    it "is not retried" do
      mock_llm_models_response(base_url, timeout: true)

      expect { described_class.perform_now(provider.id, deep: false, refresh_models: true) }
        .not_to have_enqueued_job(described_class)
    end
  end

  it "keeps a refresh waiting next to a plain check of the same provider", with_good_job: described_class do
    described_class.set(wait: 1.minute).perform_later(provider.id, deep: false)
    2.times { described_class.set(wait: 1.minute).perform_later(provider.id, deep: false, refresh_models: true) }

    expect(GoodJob::Job.where(job_class: described_class.name, finished_at: nil).count).to eq(2)
  end

  it "keeps a single run waiting per provider however often it is enqueued", with_good_job: described_class do
    other = create(:inference_provider)

    2.times { described_class.set(wait: 1.minute).perform_later(provider.id) }
    described_class.set(wait: 1.minute).perform_later(other.id)

    expect(GoodJob::Job.where(job_class: described_class.name, finished_at: nil).count).to eq(2)
  end
end
