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

RSpec.describe LlmConnections::RefreshModelsService, :llm_server_helpers, :webmock,
               with_flag: { llm_connection: true }, with_settings: { llm_features_enabled: true } do
  subject(:refresh) { described_class.new(provider).call }

  let(:base_url) { "https://example.com/v1" }
  let(:provider) { create(:inference_provider, base_url:) }

  before do
    mock_llm_models_response(base_url)
    mock_llm_embeddings_response(base_url)
  end

  it "stores the list and probes the models that are likely to embed" do
    expect(refresh).to be_stored
    expect(refresh.probe_counts).to eq(probed: 1, embedding: 1, not_embedding: 0, inconclusive: 0)
    expect(provider.available_model_ids).to contain_exactly("qwen3.6-27b", "bge-m3")
    expect(provider.embedding_model_ids).to eq(["bge-m3"])
  end

  it "leaves its outcome on the provider, for the report that follows" do
    refresh

    expect(provider.model_refresh).to eq(refresh)
    expect(provider.model_listing).to eq(refresh.listing)
  end

  it "starts no job" do
    expect { refresh }.not_to have_enqueued_job
  end

  context "when the configuration is incomplete" do
    let(:provider) { create(:inference_provider, base_url:, api_format: "bedrock") }

    it "asks the server nothing" do
      expect(refresh).not_to be_stored
      expect(refresh.listing).to be_nil
      expect(WebMock).not_to have_requested(:get, "#{base_url}/models")
    end
  end

  context "when the server does not answer" do
    before { mock_llm_models_response(base_url, timeout: true) }

    it "stores nothing and probes nothing" do
      expect(refresh).not_to be_stored
      expect(refresh.listing.error).to be_a(Llm::Errors::TimeoutError)
      expect(provider.models).to be_empty
      expect(WebMock).not_to have_requested(:post, "#{base_url}/embeddings")
    end
  end

  context "when the list cannot be stored" do
    before do
      allow(LlmConnections::EnrichCapabilitiesService).to receive(:new).and_raise(ActiveRecord::RecordInvalid)
    end

    it "keeps the error and probes nothing" do
      expect(refresh).not_to be_stored
      expect(refresh.store_error).to be_a(ActiveRecord::RecordInvalid)
      expect(WebMock).not_to have_requested(:post, "#{base_url}/embeddings")
    end
  end

  context "when storing the list fails halfway" do
    before do
      allow(LlmConnections::SyncModelsService).to receive(:new).and_wrap_original do |original, *args, **options|
        original.call(*args, **options).tap do |service|
          allow(service).to receive(:withdraw_models_absent_from).and_raise(ActiveRecord::StatementInvalid)
        end
      end
    end

    it "leaves the provider as the database has it, so that the report does not call the list fresh" do
      expect(refresh).not_to be_stored
      expect(refresh.store_error).to be_a(ActiveRecord::StatementInvalid)
      expect(provider.last_synced_at).to be_nil
      expect(provider.models).to be_empty
    end
  end

  context "when the probing raises" do
    before do
      allow(LlmConnections::DetectCapabilitiesService).to receive(:new).and_raise("unexpected")
    end

    it "keeps the stored list and the error" do
      expect(refresh).to be_stored
      expect(refresh.probe_error).to have_attributes(message: "unexpected")
      expect(provider.available_model_ids).to contain_exactly("qwen3.6-27b", "bge-m3")
    end
  end
end
