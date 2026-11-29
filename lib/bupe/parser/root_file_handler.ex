defmodule BUPE.Parser.RootFileHandler do
  @moduledoc false
  @behaviour Saxy.Handler

  @dcterms ~w|identifier title language contributor coverage creator date description format publisher relation rights source subject type|
  @meta_dcterms ~w|modified source|
  @item_attributes ~w|id media-type href media-overlay properties fallback|
  @package_attributes ~w|dir id prefix xml:lang version unique-identifier|
  @itemref_attributes ~w|id idref linear properties|

  @ncx_media_type "application/x-dtbncx+xml"

  @publication_resources [
    images: ["image/jpeg", "image/gif", "image/png", "image/svg+xml", "image/webp"],
    scripts: ["application/javascript", "application/ecmascript", "text/javascript"],
    styles: ["text/css"],
    pages: ["application/xhtml+xml"],
    audio: ["audio/mpeg", "audio/mp4", "audio/ogg; codecs=opus"],
    fonts: [
      "font/ttf",
      "font/otf",
      "font/woff",
      "font/woff2",
      "application/font-sfnt",
      "application/font-woff",
      "application/vnd.ms-opentype"
    ]
  ]

  # State:
  #
  # * `parent` - the package section being read (`metadata`, `manifest` or `spine`)
  # * `items` and `spine` - manifest items and spine references, newest first
  # * `ncx` - manifest items holding an EPUB 2 table of contents
  # * `field` - the metadata element being read, as `{key, id, text}`
  # * `seen` - metadata keys already read from the document
  def handle_event(:start_document, _prolog, %BUPE.Config{} = config) do
    state = %{
      config: config,
      parent: nil,
      items: [],
      spine: [],
      ncx: [],
      field: nil,
      seen: MapSet.new()
    }

    {:ok, state}
  end

  def handle_event(:end_document, _data, state), do: {:ok, state.config}

  # START ELEMENT
  def handle_event(:start_element, {"package", attributes}, state) do
    attributes =
      attributes
      |> Enum.filter(&match?({k, _} when k in @package_attributes, &1))
      |> Map.new(fn
        {"xml:lang", v} -> {:language, v}
        {"unique-identifier", v} -> {:unique_identifier, v}
        {k, v} -> {String.to_atom(k), v}
      end)

    {:ok, %{state | config: struct(state.config, attributes)}}
  end

  def handle_event(:start_element, {element, _attributes}, state)
      when element in ~w(metadata manifest), do: {:ok, %{state | parent: element}}

  def handle_event(:start_element, {"spine", attributes}, state) do
    {:ok, %{state | config: legacy_toc(state, attributes), parent: "spine"}}
  end

  def handle_event(
        :start_element,
        {"dc:" <> dcterm, attributes},
        %{parent: "metadata"} = state
      )
      when dcterm in @dcterms do
    {:ok, %{state | field: {String.to_atom(dcterm), attribute(attributes, "id"), []}}}
  end

  def handle_event(:start_element, {"meta", attributes}, %{parent: "metadata"} = state) do
    case attribute(attributes, "property") do
      "dcterms:" <> dcterm when dcterm in @meta_dcterms ->
        {:ok, %{state | field: {String.to_atom(dcterm), nil, []}}}

      _ ->
        {:ok, state}
    end
  end

  def handle_event(:start_element, {"item", attributes}, %{parent: "manifest"} = state) do
    attributes =
      attributes
      |> Enum.filter(&match?({k, _} when k in @item_attributes, &1))
      |> Map.new(fn
        {"media-type", v} -> {:media_type, v}
        {"media-overlay", v} -> {:media_overlay, v}
        {k, v} -> {String.to_atom(k), v}
      end)

    properties = attributes |> Map.get(:properties, "") |> String.split()

    config =
      if epub3?(state.config) and "nav" in properties do
        struct(state.config, %{toc: [attributes]})
      else
        state.config
      end

    {:ok, %{state | items: [attributes | state.items], config: config}}
  end

  def handle_event(:start_element, {"itemref", attributes}, %{parent: "spine"} = state) do
    attributes =
      attributes
      |> Enum.filter(&match?({k, _} when k in @itemref_attributes, &1))
      |> Map.new(fn {k, v} -> {String.to_atom(k), v} end)

    {:ok, %{state | spine: [attributes | state.spine]}}
  end

  # END ELEMENT
  def handle_event(:end_element, _name, %{field: {key, id, text}} = state) do
    value = text |> IO.iodata_to_binary() |> String.trim()

    {:ok, put_metadata(%{state | field: nil}, key, id, value)}
  end

  def handle_event(:end_element, "spine", %{parent: "spine"} = state) do
    nav = Enum.reverse(state.spine)
    pages = state.config.pages |> List.wrap() |> order_by_spine(nav)

    {:ok, %{state | parent: nil, spine: [], config: struct(state.config, nav: nav, pages: pages)}}
  end

  def handle_event(:end_element, "manifest", %{parent: "manifest"} = state) do
    items = Enum.reverse(state.items)

    resources =
      Map.new(@publication_resources, fn {category, media_types} ->
        {category, Enum.filter(items, &(Map.get(&1, :media_type) in media_types))}
      end)

    ncx = Enum.filter(items, &(Map.get(&1, :media_type) == @ncx_media_type))

    {:ok, %{state | parent: nil, items: [], ncx: ncx, config: struct(state.config, resources)}}
  end

  def handle_event(:end_element, "metadata", %{parent: "metadata"} = state) do
    {:ok, %{state | parent: nil}}
  end

  # Characters
  #
  # The text of an element can arrive in several events (for example around a
  # CDATA section), so it is collected until the element ends.
  def handle_event(event, chars, %{field: {key, id, text}} = state)
      when event in [:characters, :cdata] do
    {:ok, %{state | field: {key, id, [text, chars]}}}
  end

  def handle_event(_, _, state) do
    {:ok, state}
  end

  ## Helpers
  defp attribute(attributes, name) do
    Enum.find_value(attributes, fn {k, v} -> if k == name, do: v end)
  end

  defp epub3?(%{version: "3" <> _}), do: true
  defp epub3?(_config), do: false

  # In EPUB 2 the table of contents is the NCX named by the spine `toc`
  # attribute. EPUB 3 uses the manifest item carrying the `nav` property.
  defp legacy_toc(%{config: config} = state, attributes) do
    toc_id = attribute(attributes, "toc")
    ncx = toc_id && Enum.find(state.ncx, &(Map.get(&1, :id) == toc_id))

    if ncx && not epub3?(config) do
      struct(config, %{toc: [ncx]})
    else
      config
    end
  end

  defp put_metadata(state, _key, _id, ""), do: state

  # Several `dc:identifier` elements may be present; the one referenced by the
  # package `unique-identifier` attribute identifies the publication.
  defp put_metadata(%{config: %{unique_identifier: id}} = state, :identifier, id, value)
       when is_binary(id), do: store_metadata(state, :identifier, value)

  # The first element of a kind is the primary one (the main title, the first
  # author), so later repetitions do not replace it.
  defp put_metadata(state, key, _id, value) do
    if MapSet.member?(state.seen, key) do
      state
    else
      store_metadata(state, key, value)
    end
  end

  defp store_metadata(state, key, value) do
    %{state | config: struct(state.config, %{key => value}), seen: MapSet.put(state.seen, key)}
  end

  # Pages come back in reading order: spine entries first, then any content
  # document the spine does not reference, in manifest order.
  defp order_by_spine(pages, spine) do
    positions =
      spine
      |> Enum.with_index()
      |> Enum.reduce(%{}, fn
        {%{idref: idref}, index}, acc -> Map.put_new(acc, idref, index)
        _, acc -> acc
      end)

    {in_spine, others} = Enum.split_with(pages, &Map.has_key?(positions, Map.get(&1, :id)))

    Enum.sort_by(in_spine, &Map.fetch!(positions, &1.id)) ++ others
  end
end
