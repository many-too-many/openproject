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

require "rails_helper"
require_module_spec_helper

RSpec.describe LlmConnections::ModelsTableComponent, type: :component do
  let(:provider) { create(:inference_provider, title: "Elsewhere") }
  let!(:discovered) { create(:llm_model, inference_provider: provider, external_id: "bge-m3") }
  let!(:manual) { create(:llm_model, :manual, inference_provider: provider, external_id: "hand-typed") }
  let(:rows) { LlmModel.by_identifier.includes(:inference_provider) }

  def row_of(llm_model)
    page.find("[data-test-selector='llm-model--menu-#{llm_model.id}']", visible: :all).ancestor("[role='row']")
  end

  before do
    create(:llm_capability_verdict, inference_provider: provider, model_id: "bge-m3", capability: "embeddings",
                                    state: "supported", source: "probe")

    with_request_url "/admin/llm_models" do
      render_inline(described_class.new(rows:))
    end
  end

  it "names the provider of each model in its own column" do
    expect(page.all(".op-border-box-grid__header").map { it.text.strip }.compact_blank)
      .to eq(["Model", "Provider", "Type", "Context window", "Dimensions", "Source"])
    expect(row_of(discovered)).to have_css(".op-border-box-grid__row-item.provider", text: "Elsewhere")
  end

  it "keeps the provider on a narrow screen, where two providers may list the same model" do
    expect(row_of(discovered)).to have_css(".op-border-box-grid__row-item.provider .op-border-box-grid__row-label",
                                           text: "Provider:")
    expect(row_of(discovered)).to have_no_css(".op-border-box-grid__row-item--no-mobile.provider")
    expect(row_of(discovered)).to have_css(".op-border-box-grid__row-item--no-mobile.kind")
  end

  it "shows the type as plain text" do
    expect(row_of(discovered)).to have_css(".op-border-box-grid__row-item.kind", text: /\A\s*Embedding\s*\z/)
    expect(row_of(manual)).to have_css(".op-border-box-grid__row-item.kind", text: /\A\s*Chat\s*\z/)
    expect(page).to have_no_css(".op-border-box-grid__row-item.kind .Label")
  end

  it "keeps the source as a label" do
    expect(row_of(discovered)).to have_css(".op-border-box-grid__row-item.source .Label", exact_text: "Server")
    expect(row_of(manual)).to have_css(".op-border-box-grid__row-item.source .Label", exact_text: "Manual")
  end

  it "opens the edit page from the name of a model" do
    expect(row_of(discovered)).to have_link("bge-m3", href: "/admin/llm_models/#{discovered.id}/edit")
  end

  it "offers editing in the menu of every row, and deleting only for a model entered by hand" do
    expect(row_of(discovered)).to have_css("[data-test-selector='llm-model--edit-#{discovered.id}']", visible: :all)
    expect(row_of(discovered)).to have_no_css("[data-test-selector='llm-model--delete-#{discovered.id}']", visible: :all)
    expect(row_of(manual)).to have_css("[data-test-selector='llm-model--delete-#{manual.id}']", visible: :all)
  end
end
