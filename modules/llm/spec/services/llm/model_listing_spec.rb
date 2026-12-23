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

RSpec.describe Llm::ModelListing, :llm_server_helpers, :webmock do
  subject(:listing) { described_class.fetch(provider) }

  let(:base_url) { "https://example.com/v1" }
  let(:provider) { create(:inference_provider, base_url:) }

  it "carries the models the server lists" do
    mock_llm_models_response(base_url)

    expect(listing).to be_success
    expect(listing.model_ids).to contain_exactly("qwen3.6-27b", "bge-m3")
    expect(listing.error).to be_nil
  end

  it "carries the error of a request that failed, and no models" do
    mock_llm_models_response(base_url, response_code: 401)

    expect(listing).not_to be_success
    expect(listing.error).to be_a(Llm::Errors::AuthenticationError)
    expect(listing.model_ids).to be_empty
  end

  it "leaves out a model whose id is too long to store" do
    mock_llm_models_response(base_url, models: [{ id: "a" * (LlmModel::MAX_EXTERNAL_ID_LENGTH + 1), object: "model" },
                                                { id: "bge-m3", object: "model" }])

    expect(listing.model_ids).to eq(["bge-m3"])
  end

  it "keeps no more models than can be stored" do
    stub_const("#{described_class}::MAX_CARDS", 1)
    mock_llm_models_response(base_url)

    expect(listing.model_ids.size).to eq(1)
  end
end
