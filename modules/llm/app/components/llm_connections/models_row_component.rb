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
  # A row of the model list. Note +model+ is the row's record (an LlmModel),
  # not the connection -- aliased to avoid confusion with either.
  class ModelsRowComponent < OpPrimer::BorderBoxRowComponent
    alias_method :llm_model, :model

    def column_css_class(column)
      return "#{super} -no-ellipsis" if column == :source

      super
    end

    def identifier
      render(Primer::Beta::Truncate.new(font_weight: :bold)) do |truncate|
        truncate.with_item(tag: :a,
                           href: url_helpers.edit_llm_model_path(llm_model),
                           expandable: true,
                           max_width: 320,
                           title: llm_model.name,
                           test_selector: "llm-model--name-#{llm_model.id}") { llm_model.name }
      end
    end

    def provider = llm_model.inference_provider.title

    # vLLM and SGLang report the operator's real --max-model-len here, which is
    # more trustworthy than any published figure for the model. Servers that do
    # not report it simply show nothing rather than a guess.
    def context_window
      number_or_dash(llm_model.context_window)
    end

    def dimensions
      number_or_dash(llm_model.dimensions(embeddings_verdict))
    end

    # Derived from the embeddings verdict rather than stored separately: a model
    # that produces vectors is an embedding model, and everything else is a chat
    # model.
    def kind
      embeddings_verdict&.state == "supported" ? I18n.t("llm.model_kinds.embedding") : I18n.t("llm.model_kinds.chat")
    end

    def source
      scheme, key = source_label

      render(Primer::Beta::Label.new(scheme:, title: I18n.t("admin.llm_models.index.#{key}_description"))) do
        I18n.t("admin.llm_models.index.#{key}")
      end
    end

    def source_label
      return %i[attention source_withdrawn] if llm_model.withdrawn?
      return %i[accent source_manual] if llm_model.manual?

      %i[secondary source_discovered]
    end

    def button_links = [action_menu]

    def embeddings_verdict = table.embeddings_verdict(llm_model)

    def number_or_dash(value)
      return render(Primer::Beta::Text.new(color: :muted)) { "—" } if value.blank?

      number_with_delimiter(value)
    end

    def deletable?
      llm_model.manual? && !table.connection.env_named_default?(llm_model)
    end

    def action_menu
      render(Primer::Alpha::ActionMenu.new(anchor_align: :end, test_selector: "llm-model--menu-#{llm_model.id}")) do |menu|
        menu.with_show_button(icon: "kebab-horizontal", "aria-label": I18n.t(:label_more), scheme: :invisible, size: :small)

        edit_item(menu)
        delete_item(menu) if deletable?
      end
    end

    def edit_item(menu)
      menu.with_item(
        label: I18n.t(:button_edit),
        tag: :a,
        href: url_helpers.edit_llm_model_path(llm_model),
        content_arguments: { test_selector: "llm-model--edit-#{llm_model.id}" }
      ) do |item|
        item.with_leading_visual_icon(icon: :pencil)
      end
    end

    def delete_item(menu)
      menu.with_item(
        label: I18n.t(:button_delete),
        tag: :a,
        href: url_helpers.delete_dialog_llm_model_path(llm_model),
        scheme: :danger,
        content_arguments: { data: { controller: "async-dialog", test_selector: "llm-model--delete-#{llm_model.id}" } }
      ) do |item|
        item.with_leading_visual_icon(icon: :trash)
      end
    end
  end
end
